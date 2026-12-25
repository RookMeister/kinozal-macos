import ComposableArchitecture
import SwiftUI

@Reducer
struct ListFeature {
    enum Source: Equatable {
        case list(MovieList)
        case country(MovieCountry)
        case genre(MovieGenre)
        case category(Categories)
        case collection(MoviesCollection)
        case movies([MovieSimple], title: String)
    }

    @ObservableState
    struct State: Equatable {
        let source: Source

        var movies: DataState<[MovieSimple]> = .idle
        var paginationState: DataPaginationState = .idle

        var title: String

        var filterGenre = Genres.all
        var filter = Filters.latest
        var newFilter = NewFilters.latest

        fileprivate var page = 1

        /// `firstPage`: the titles already at hand, shown at once; the next page is asked for as usual.
        init(source: Source, firstPage: [MovieSimple] = []) {
            self.source = source
            if !firstPage.isEmpty {
                movies = .data(firstPage)
                page = 2
            }

            let title: String? = switch source {
            case let .list(list): list.name
            case let .country(country): country.name
            case let .genre(genre): genre.name
            case let .category(category): category.localized
            case let .collection(collection): collection.name
            case let .movies(_, title): title
            }

            self.title = if let title, !title.isEmpty { title } else { String(localized: "key.list") }
        }

        /// The site's announcements, the lists and ready-made sets of titles have nothing to filter by.
        var hasFilters: Bool {
            switch source {
            case .movies, .list: false
            case .category(.announced): false
            default: true
            }
        }

        var isCustomMovies: Bool {
            if case .movies = source { true } else { false }
        }

        var isCountry: Bool {
            if case .country = source { true } else { false }
        }

        var isGenre: Bool {
            if case .genre = source { true } else { false }
        }

        var isCategory: Bool {
            if case .category = source { true } else { false }
        }

        func isCategory(_ category: Categories) -> Bool {
            source == .category(category)
        }

        var isCollection: Bool {
            if case .collection = source { true } else { false }
        }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case reload
        case loadMore
        case moviesLoaded(isInitial: Bool, Result<(String?, [MovieSimple]), any Error>)
    }

    private enum CancelID { case load }

    @Dependency(\.movieListsRepository) private var movieListsRepository
    @Dependency(\.collectionsRepository) private var collectionsRepository

    var body: some ReducerOf<Self> {
        BindingReducer()

        Reduce { state, action in
            switch action {
            case .binding(\.filterGenre), .binding(\.filter), .binding(\.newFilter):
                return .send(.reload)

            case .binding:
                return .none

            case .onAppear:
                guard state.movies.needsLoad else { return .none }

                return .send(.reload)

            case .reload:
                state.movies = .loading
                state.paginationState = .idle
                state.page = 1

                return load(state, isInitial: true)

            case .loadMore:
                guard state.paginationState == .idle, !state.isCustomMovies, !state.isCategory(.hot) else { return .none }

                state.paginationState = .loading

                return load(state, isInitial: false)

            case let .moviesLoaded(isInitial, result):
                if case let .success((title, _)) = result {
                    state.page += 1

                    if isInitial, let title, !title.isEmpty {
                        state.title = title
                    }
                }

                state.paginationState = state.movies.receivePage(result.map(\.1), isInitial: isInitial)

                return .none
            }
        }
    }

    private func load(_ state: State, isInitial: Bool) -> Effect<Action> {
        .run { [source = state.source, page = state.page, filterGenre = state.filterGenre, filter = state.filter, newFilter = state.newFilter] send in
            let result = await Result {
                try await movies(source: source, page: page, filterGenre: filterGenre, filter: filter, newFilter: newFilter)
            }

            await send(.moviesLoaded(isInitial: isInitial, result), animation: .easeInOut)
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }

    private func movies(source: Source, page: Int, filterGenre: Genres, filter: Filters, newFilter: NewFilters) async throws -> (String?, [MovieSimple]) {
        switch source {
        case let .movies(movies, _):
            return (nil, movies)
        case let .list(list):
            return try await movieListsRepository.getMovieList(listId: list.listId, page: page)
        case let .country(country):
            return try await (nil, movies(country: country, page: page, filterGenre: filterGenre, filter: filter))
        case let .genre(genre):
            return try await (nil, movies(genre: genre, page: page, filter: filter))
        case let .category(category):
            return try await (nil, movies(category: category, page: page, filterGenre: filterGenre, newFilter: newFilter))
        case let .collection(collection):
            return try await (nil, movies(collection: collection, page: page, filter: filter))
        }
    }

    private func movies(country: MovieCountry, page: Int, filterGenre: Genres, filter: Filters) async throws -> [MovieSimple] {
        switch filter {
        case .latest:
            try await movieListsRepository.getLatestMoviesByCountry(countryId: country.countryId, genre: filterGenre.genreCode, page: page)
        case .popular:
            try await movieListsRepository.getPopularMoviesByCountry(countryId: country.countryId, genre: filterGenre.genreCode, page: page)
        case .soon:
            try await movieListsRepository.getSoonMoviesByCountry(countryId: country.countryId, genre: filterGenre.genreCode, page: page)
        case .watching:
            try await movieListsRepository.getWatchingNowMoviesByCountry(countryId: country.countryId, genre: filterGenre.genreCode, page: page)
        }
    }

    private func movies(genre: MovieGenre, page: Int, filter: Filters) async throws -> [MovieSimple] {
        switch filter {
        case .latest:
            try await movieListsRepository.getLatestMoviesByGenre(genreId: genre.genreId, page: page)
        case .popular:
            try await movieListsRepository.getPopularMoviesByGenre(genreId: genre.genreId, page: page)
        case .soon:
            try await movieListsRepository.getSoonMoviesByGenre(genreId: genre.genreId, page: page)
        case .watching:
            try await movieListsRepository.getWatchingNowMoviesByGenre(genreId: genre.genreId, page: page)
        }
    }

    private func movies(category: Categories, page: Int, filterGenre: Genres, newFilter: NewFilters) async throws -> [MovieSimple] {
        switch category {
        case .hot:
            try await movieListsRepository.getHotMovies(genre: filterGenre.genreCode)
        case .watchingNow:
            try await movieListsRepository.getWatchingNowMovies(page: page, genre: filterGenre.genreCode)
        case .newest:
            switch newFilter {
            case .latest:
                try await movieListsRepository.getLatestNewestMovies(page: page, genre: filterGenre.genreCode)
            case .popular:
                try await movieListsRepository.getPopularNewestMovies(page: page, genre: filterGenre.genreCode)
            case .watching:
                try await movieListsRepository.getWatchingNowNewestMovies(page: page, genre: filterGenre.genreCode)
            }
        case .announced:
            try await movieListsRepository.getLatestMoviesByGenre(genreId: MovieGenre.announcedId, page: page)
        case .latest:
            try await movieListsRepository.getLatestMovies(page: page, genre: filterGenre.genreCode)
        case .popular:
            try await movieListsRepository.getPopularMovies(page: page, genre: filterGenre.genreCode)
        case .soon:
            try await movieListsRepository.getSoonMovies(page: page, genre: filterGenre.genreCode)
        }
    }

    private func movies(collection: MoviesCollection, page: Int, filter: Filters) async throws -> [MovieSimple] {
        switch filter {
        case .latest:
            try await collectionsRepository.getLatestMoviesInCollection(collectionId: collection.collectionId, page: page)
        case .popular:
            try await collectionsRepository.getPopularMoviesInCollection(collectionId: collection.collectionId, page: page)
        case .soon:
            try await collectionsRepository.getSoonMoviesInCollection(collectionId: collection.collectionId, page: page)
        case .watching:
            try await collectionsRepository.getWatchingNowMoviesInCollection(collectionId: collection.collectionId, page: page)
        }
    }
}
