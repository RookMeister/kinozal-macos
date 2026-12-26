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

        var isCategory: Bool {
            if case .category = source { true } else { false }
        }

        /// The orders the site has for this source; none: the source is an order itself.
        var filters: [Filters] {
            switch source {
            case .genre, .country, .collection: Filters.allCases
            case .category(.newest): Filters.allCases.filter { $0 != .soon }
            default: []
            }
        }

        func isCategory(_ category: Categories) -> Bool {
            source == .category(category)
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
            case .binding(\.filterGenre), .binding(\.filter):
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
        .run { [source = state.source, page = state.page, filterGenre = state.filterGenre, filter = state.filter] send in
            let result = await Result {
                try await movies(source: source, page: page, filterGenre: filterGenre, filter: filter)
            }

            await send(.moviesLoaded(isInitial: isInitial, result), animation: .easeInOut)
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }

    private func movies(source: Source, page: Int, filterGenre: Genres, filter: Filters) async throws -> (String?, [MovieSimple]) {
        let genre = filterGenre.genreCode
        return switch source {
        case let .movies(movies, _):
            (nil, movies)
        case let .list(list):
            try await movieListsRepository.getMovieList(listId: list.listId, page: page)
        case let .country(country):
            try await (nil, movieListsRepository.getMoviesByCountry(filter, countryId: country.countryId, genre: genre, page: page))
        case let .genre(movieGenre):
            try await (nil, movieListsRepository.getMoviesByGenre(filter, genreId: movieGenre.genreId, page: page))
        case .category(.newest):
            try await (nil, movieListsRepository.getNewestMovies(filter, genre: genre, page: page))
        case let .category(category):
            try await (nil, movieListsRepository.getMovies(in: category, genre: genre, page: page))
        case let .collection(collection):
            try await (nil, collectionsRepository.getMoviesInCollection(filter, collectionId: collection.collectionId, page: page))
        }
    }
}
