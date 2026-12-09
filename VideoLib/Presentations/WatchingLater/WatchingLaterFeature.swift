import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI

@Reducer
struct WatchingLaterFeature {
    @ObservableState
    struct State: Equatable {
        var movies: DataState<[MovieWatchLater]> = .idle
        /// The pills over the grid: everything, what's not finished, series or films.
        var filter: Filter = .all
        /// The list pill beside them («Смотрю», «Буду смотреть», «Перестал смотреть», «Просмотрен»); nil: any.
        var segment: WatchingSegment?
        /// Each title's list, by its path.
        var segments: [String: WatchingSegment] = [:]
        /// Titles put in a list by hand, by their number on the site.
        var overrides = Defaults[.watchingOverrides]
        /// This Mac's history, for how far a film got and when it last played.
        var history = KPWatchHistory()
        /// Series with an episode out past where you are (from the site's «Новые серии»), by their number on the site:
        /// those go back to «Смотрю» even after a long pause.
        var withNewEpisodes: Set<String> = []

        @Presents var alert: AlertState<Action.Alert>?

        /// The list through the chosen pills.
        var filtered: [MovieWatchLater] {
            (movies.data ?? []).filter { filter.includes($0) && (segment == nil || segments[$0.watchLaterId] == segment) }
        }

        /// How many the segment holds (within the chosen filter, as the grid would show).
        func count(_ segment: WatchingSegment) -> Int {
            (movies.data ?? []).count { filter.includes($0) && segments[$0.watchLaterId] == segment }
        }
    }

    /// The TV's pills over «Досмотреть».
    enum Filter: CaseIterable, Equatable, Identifiable {
        case all, unfinished, series, films

        var id: Self { self }

        var title: String {
            switch self {
            case .all: "Все"
            case .unfinished: "Не досмотрено"
            case .series: "Сериалы"
            case .films: "Фильмы"
            }
        }

        func includes(_ movie: MovieWatchLater) -> Bool {
            switch self {
            case .all: true
            case .unfinished: !movie.watched
            case .series: movie.isSeries
            case .films: !movie.isSeries
            }
        }
    }

    enum Action {
        case onAppear
        case reload
        case moviesLoaded(Result<[MovieWatchLater], any Error>)
        case updatesLoaded([SeriesUpdateGroup])
        case filterSelected(Filter)
        /// A segment pill; the chosen one again clears it.
        case segmentSelected(WatchingSegment)
        /// The sidebar's list («Смотрю», …), as it is.
        case segmentSet(WatchingSegment?)
        /// «Перенести в…»: by hand into a list; nil: sorted on its own again.
        case moveTo(MovieWatchLater, WatchingSegment?)
        case historyChanged(KPWatchHistory)
        case switchWatched(MovieWatchLater)
        case watchedSwitched(MovieWatchLater, Result<Bool, any Error>)
        case remove(MovieWatchLater)
        case removed(MovieWatchLater, Result<Bool, any Error>)
        case alert(PresentationAction<Alert>)

        enum Alert: Equatable {}
    }

    private enum CancelID { case load }

    @Dependency(\.getWatchingLaterMoviesUseCase) private var getWatchingLaterMoviesUseCase
    @Dependency(\.getSeriesUpdatesUseCase) private var getSeriesUpdatesUseCase
    @Dependency(\.switchWatchedItemUseCase) private var switchWatchedItemUseCase
    @Dependency(\.removeWatchingItemUseCase) private var removeWatchingItemUseCase
    @Dependency(\.defaultDatabase) private var database
    @Dependency(\.date.now) private var now

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                guard state.movies.needsLoad else {
                    // Back on «Досмотреть» (something was just watched, or marked on Home): the list catches up
                    // quietly, without the spinner.
                    guard state.movies.data != nil else { return .none }

                    return load()
                }

                return .send(.reload)

            case .reload:
                state.movies = .loading

                return load()

            case let .updatesLoaded(groups):
                state.withNewEpisodes = Self.seriesWithNewEpisodes(groups: groups, watchList: state.movies.data ?? [])
                classify(&state)

                return .none

            case let .moviesLoaded(.success(loaded)):
                let movies = MovieWatchLater.keepingIds(loaded, from: state.movies.data ?? [])
                state.movies = .data(movies)
                classify(&state)

                #if DEBUG
                    // Test hook: KP_FORGET=<part of a title's path>,… takes those titles off the list, as «Убрать из списка» does.
                    if let keys = ProcessInfo.processInfo.environment["KP_FORGET"]?.split(separator: ",").map(String.init), !keys.isEmpty {
                        let doomed = movies.filter { movie in keys.contains { movie.watchLaterId.contains($0) } }
                        print("KP_FORGET", doomed.map(\.name))
                        return .merge(doomed.map { .send(.remove($0)) })
                    }
                #endif

                return .none

            case let .moviesLoaded(.failure(error)):
                // A quiet refresh that failed keeps what's on screen.
                guard state.movies.data == nil else { return .none }

                state.movies = .error(error)

                return .none

            case let .filterSelected(filter):
                state.filter = filter

                return .none

            case let .segmentSelected(segment):
                state.segment = state.segment == segment ? nil : segment

                return .none

            case let .segmentSet(segment):
                state.segment = segment

                return .none

            case let .moveTo(movie, segment):
                guard let id = movie.watchLaterId.id else { return .none }
                if let segment {
                    state.overrides[id] = WatchingOverride(segment: segment, date: now)
                } else {
                    state.overrides[id] = nil
                }
                Defaults[.watchingOverrides] = state.overrides
                classify(&state)

                return .none

            case let .historyChanged(history):
                guard history != state.history else { return .none }

                state.history = history
                classify(&state)

                return .none

            case let .switchWatched(movie):
                return .run { send in
                    let result = await Result { try await switchWatchedItemUseCase(item: movie) }

                    await send(.watchedSwitched(movie, result), animation: .easeInOut)
                }

            case let .watchedSwitched(movie, .success(switched)):
                guard switched, var movies = state.movies.data, let index = movies.firstIndex(of: movie) else { return .none }

                movies[index].watched.toggle()

                if !movie.watched {
                    movies.move(fromOffsets: IndexSet(integer: index), toOffset: movies.count)
                }

                state.movies = .data(movies)
                classify(&state)

                return .none

            case let .remove(movie):
                return .run { send in
                    let result = await Result { try await removeWatchingItemUseCase(item: movie) }

                    await send(.removed(movie, result), animation: .easeInOut)
                }

            case let .removed(movie, .success(removed)):
                #if DEBUG
                    if ProcessInfo.processInfo.environment["KP_FORGET"] != nil { print("KP_FORGET removed", movie.name, removed) }
                #endif
                guard removed else { return .none }

                if var movies = state.movies.data {
                    movies.removeAll(where: { $0.id == movie.id })
                    state.movies = .data(movies)
                    classify(&state)
                }

                guard let watchLaterId = movie.watchLaterId.id else { return .none }

                return .run { _ in
                    try? await database.write { db in
                        try PlayerPosition
                            .where { $0.id.id.eq(watchLaterId) }
                            .delete()
                            .execute(db)
                        try WatchHistory
                            .where { $0.id.eq(watchLaterId) }
                            .delete()
                            .execute(db)
                    }
                }

            case let .watchedSwitched(_, .failure(error)), let .removed(_, .failure(error)):
                state.alert = .error(error)

                return .none

            case .alert:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
    }

    /// Sorts the list into its lists from the site's cards, this Mac's history and what was moved by hand.
    private func classify(_ state: inout State) {
        let now = self.now
        var segments: [String: WatchingSegment] = [:]
        for movie in state.movies.data ?? [] {
            let id = movie.watchLaterId.id
            let entry = state.history[id]
            let playedAt = entry.map { Date(timeIntervalSince1970: $0.updatedAt) }
            let siteDate = ActivityDate.parse(movie.date, now: now)
            let place = movie.watchingEpisode
            let filmFraction: Double? = movie.isSeries ? nil : entry.flatMap { entry in
                if entry.position >= PlayerFeature.watchedMark { return 1 }
                guard entry.position >= 30, entry.duration > 0 else { return nil }
                return min(1, entry.position / entry.duration)
            }
            let facts = WatchingFacts(
                watched: movie.watched,
                lastActivity: [playedAt, siteDate].compactMap { $0 }.max(),
                isSeries: movie.isSeries,
                season: place?.season,
                episode: place?.episode,
                filmFraction: filmFraction,
                playedHere: (entry?.position ?? 0) >= 30,
                hasNewEpisode: id.map(state.withNewEpisodes.contains) ?? false,
                // The site offers nothing more («смотреть ещё N серий», «следующий сезон», «доступен N сезон»): every
                // episode out is watched.
                caughtUp: movie.isSeries && (movie.buttonText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            )
            segments[movie.watchLaterId] = WatchingSegment.resolve(facts, override: id.flatMap { state.overrides[$0] }, now: now)
        }
        state.segments = segments
    }

    private func load() -> Effect<Action> {
        .run { send in
            let result = await Result { try await getWatchingLaterMoviesUseCase() }

            await send(.moviesLoaded(result), animation: .easeInOut)

            // Then the new episodes (a failure there changes nothing: the lists stay sorted by date alone).
            if case .success = result, let groups = try? await getSeriesUpdatesUseCase() {
                await send(.updatesLoaded(groups), animation: .easeInOut)
            }
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }

    /// The series in the list with an episode out past where the site says you are. Matched by the series' number.
    static func seriesWithNewEpisodes(groups: [SeriesUpdateGroup], watchList: [MovieWatchLater]) -> Set<String> {
        var places: [String: (season: Int, episode: Int)] = [:]
        for movie in watchList where !movie.watched {
            guard let id = movie.watchLaterId.id, let place = movie.watchingEpisode else { continue }
            places[id] = place
        }
        func number(_ text: String) -> Int? {
            text.range(of: "\\d+", options: .regularExpression).flatMap { Int(text[$0]) }
        }

        var ids: Set<String> = []
        for item in groups.flatMap(\.releasedEpisodes) {
            guard let id = item.seriesId.id, let place = places[id],
                  let season = number(item.season), let episode = number(item.releasedEpisode) else { continue }
            if season > place.season || (season == place.season && episode > place.episode) {
                ids.insert(id)
            }
        }
        return ids
    }
}
