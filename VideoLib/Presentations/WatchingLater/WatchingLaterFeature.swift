import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI

/// The library: the sidebar's lists, and Home's «Продолжить просмотр» from the same titles.
@Reducer
struct WatchingLaterFeature {
    @ObservableState
    struct State: Equatable {
        var movies: DataState<[MovieWatchLater]> = .idle
        /// The pills over the grid: everything, series or films.
        var filter: Filter = .all
        /// The list chosen in the sidebar («Смотрю», «Буду смотреть», «Перестал смотреть», «Просмотрен»); nil: any.
        var segment: WatchingSegment?
        /// Each title's list, by its path.
        var segments: [String: WatchingSegment] = [:]
        /// Titles put in a list by hand, by their number on the site.
        var overrides = Defaults[.watchingOverrides]
        /// This Mac's history, for how far a film got and when it last played.
        var history = KPWatchHistory()
        /// What this Mac watched (see `LocalWatched`): an episode out that was watched here isn't new.
        var watchedHere = LocalWatched()
        /// The site's «Новые серии»: series with an episode out past where you are go back to «Смотрю» even after a
        /// long pause.
        var updateGroups: [SeriesUpdateGroup] = []
        /// «Продолжить просмотр» on Home: what's being watched now. Kept while the list is asked for again.
        var continueWatching: [MovieWatchLater] = []
        /// «Скоро выйдет»: the next episodes of what's in «Смотрю», the nearest first.
        var releases: [SeriesReleases] = []

        /// The site's «Буду смотреть» bookmark folders (see PlannedFolder) and what's in them.
        var planned: [PlannedTitles] = []
        fileprivate var plannedFreshness = Freshness()
        fileprivate var listFreshness = Freshness()
        fileprivate var updatesCame: Date?

        @Presents var alert: AlertState<Action.Alert>?

        /// Just taken off, with «Отменить» on screen: the site hears of it only once that's gone.
        var removal: MovieWatchLater?
        /// Taken off, the site is being told: out of sight until it answers.
        fileprivate var removing: Set<String> = []

        fileprivate func isTakenOff(_ movie: MovieWatchLater) -> Bool {
            removal?.watchLaterId == movie.watchLaterId || removing.contains(movie.watchLaterId)
        }

        /// The list chosen in the sidebar.
        var listed: [MovieWatchLater] {
            (movies.data ?? []).filter { !isTakenOff($0) && (segment == nil || segments[$0.watchLaterId] == segment) }
        }

        /// The same through the chosen pills.
        var filtered: [MovieWatchLater] { listed.filter(filter.includes) }

        /// The list has come, or won't: until then «Продолжить просмотр» keeps its place with a stand-in row.
        var hasAnswer: Bool { movies.data != nil || movies.error != nil }

        /// Of the series here and those the account follows, for the notifications.
        var newEpisodes: [NewEpisode] {
            NewEpisode.all(in: updateGroups, watchList: (movies.data ?? []).filter { !$0.isFromBookmarks }, watchedHere: watchedHere)
        }

        /// How many a list holds; nil until the titles are in.
        func count(_ segment: WatchingSegment) -> Int? {
            movies.data == nil ? nil : segments.values.count { $0 == segment }
        }
    }

    struct PlannedTitles: Equatable, Sendable {
        let folder: Int
        var movies: [MovieSimple]
    }

    /// The TV's pills over «Досмотреть».
    enum Filter: CaseIterable, Equatable, Identifiable {
        case all, series, films

        var id: Self { self }

        var title: String {
            switch self {
            case .all: "Все"
            case .series: "Сериалы"
            case .films: "Фильмы"
            }
        }

        func includes(_ movie: MovieWatchLater) -> Bool {
            switch self {
            case .all: true
            case .series: movie.isSeries
            case .films: !movie.isSeries
            }
        }
    }

    enum Action {
        case onAppear
        case reload
        /// Home shows (`force`: is read anew): the list catches up quietly.
        case refresh(force: Bool)
        case moviesLoaded(Result<[MovieWatchLater], any Error>)
        /// The library as this Mac has it now, without asking the site (see `WatchLibrary`).
        case libraryChanged([MovieWatchLater])
        case updatesLoaded([SeriesUpdateGroup])
        /// A title's page was read for its schedule (the title's number on the site).
        case seasonChecked(String, SeasonAiring)
        /// The «Буду смотреть» folders, asked for again (a title's page has just changed them).
        case reloadPlanned
        case plannedLoaded([PlannedTitles])
        case filterSelected(Filter)
        /// The sidebar's list («Смотрю», …), as it is.
        case segmentSet(WatchingSegment?)
        /// «Перенести в…»: by hand into a list; nil: sorted on its own again.
        case moveTo(MovieWatchLater, WatchingSegment?)
        /// `watchingOverrides` have changed: here, or on another device.
        case overridesChanged
        case historyChanged(KPWatchHistory)
        case watchedHereLoaded(LocalWatched)
        case switchWatched(MovieWatchLater)
        case watchedSwitched(MovieWatchLater, Result<Bool, any Error>)
        /// Off the list at once; the site is told a few seconds later, unless it's undone.
        case remove(MovieWatchLater)
        case removalUndone
        case removalTimeIsUp
        case removed(MovieWatchLater, Result<Bool, any Error>)
        case alert(PresentationAction<Alert>)

        enum Alert: Equatable {}
    }

    private enum CancelID { case load, seasons, planned, removal }

    /// How long the feed of released episodes and the folders are kept (the folders may be changed elsewhere).
    private static let feedLifetime: TimeInterval = 10 * 60
    /// How long «Отменить» stays after «Убрать из списка».
    private static let undoTime: Duration = .seconds(6)

    @Dependency(\.getWatchingLaterMoviesUseCase) private var getWatchingLaterMoviesUseCase
    @Dependency(\.accountRepository) private var accountRepository
    @Dependency(\.getMovieDetailsUseCase) private var getMovieDetailsUseCase
    @Dependency(\.switchWatchedItemUseCase) private var switchWatchedItemUseCase
    @Dependency(\.removeWatchingItemUseCase) private var removeWatchingItemUseCase
    @Dependency(\.date.now) private var now
    @Dependency(\.continuousClock) private var clock
    @Dependency(\.defaultDatabase) private var database

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                return .send(.refresh(force: false))

            case .reload:
                state.movies = .loading

                return .send(.refresh(force: true))

            case let .refresh(force):
                // Signed out: a list still on its way is the previous account's.
                guard Defaults[.isLoggedIn] else { return .cancel(id: CancelID.load) }

                if force {
                    state.updatesCame = nil
                } else if state.movies == .loading || (!state.movies.needsLoad && state.listFreshness.isFresh(for: SiteList.lifetime, now: now)) {
                    return .none
                }
                if state.movies.needsLoad { state.movies = .loading }

                return load(state)

            case let .updatesLoaded(groups):
                state.updateGroups = groups
                state.updatesCame = now
                classify(&state)

                return .none

            case .seasonChecked(let id, var airing):
                airing.readAt = now
                Defaults[.seasonsAiring][id] = airing
                classify(&state)

                return .none

            case let .libraryChanged(list):
                show(MovieWatchLater.keepingIds(list, from: state.movies.data ?? []), &state)

                return .none

            case let .moviesLoaded(.success(loaded)):
                state.listFreshness.renew(now: now)
                let movies = MovieWatchLater.keepingIds(loaded, from: state.movies.data ?? [])
                show(movies, &state)

                return .merge(checkSeasons(movies), !state.plannedFreshness.isFresh(for: Self.feedLifetime, now: now) ? loadPlanned() : .none)

            case .reloadPlanned:
                return loadPlanned()

            case let .plannedLoaded(planned):
                state.planned = planned
                state.plannedFreshness.renew(now: now)
                // Before the list itself is in, they wait for it.
                guard let movies = state.movies.data else { return .none }
                show(movies.filter { !$0.isFromBookmarks }, &state)

                return .none

            case let .moviesLoaded(.failure(error)):
                // A quiet refresh that failed keeps what's on screen.
                guard state.movies.data == nil else { return .none }

                state.movies = .error(error)

                return .none

            case let .filterSelected(filter):
                state.filter = filter

                return .none

            case let .segmentSet(segment):
                state.segment = segment

                return .none

            case let .moveTo(movie, segment):
                guard let id = movie.watchLaterId.id else { return .none }
                Defaults[.watchingOverrides][id] = segment.map { WatchingOverride(segment: $0, date: now) }
                state.overrides = Defaults[.watchingOverrides]
                TitleMark.save(movie, now: now)
                classify(&state)

                return .none

            case .overridesChanged:
                let (old, new) = (state.overrides, Defaults[.watchingOverrides])
                guard new != old else { return .none }
                state.overrides = new
                for movie in state.movies.data ?? [] {
                    guard let id = movie.watchLaterId.id, new[id] != old[id] else { continue }
                    TitleMark.save(movie, now: now)
                }
                classify(&state)

                return .none

            case let .historyChanged(history):
                guard history != state.history else { return .none }

                state.history = history
                classify(&state)

                return .run { send in
                    let watched = (try? await database.read { db in try LocalWatched.read(db) }) ?? LocalWatched()
                    await send(.watchedHereLoaded(watched))
                }

            case let .watchedHereLoaded(watched):
                guard watched != state.watchedHere else { return .none }
                state.watchedHere = watched
                classify(&state)

                return .none

            case let .switchWatched(movie):
                return .run { send in
                    let result = await Result { try await switchWatchedItemUseCase(item: movie) }

                    await send(.watchedSwitched(movie, result), animation: .easeInOut)
                }

            case let .watchedSwitched(movie, .success(switched)):
                guard switched, var movies = state.movies.data, let index = movies.firstIndex(where: { $0.id == movie.id }) else { return .none }

                movies[index].watched.toggle()

                if !movie.watched {
                    movies.move(fromOffsets: IndexSet(integer: index), toOffset: movies.count)
                }

                state.movies = .data(movies)
                classify(&state)

                return .none

            case let .remove(movie):
                // One «Отменить» at a time: the title before goes for good.
                let earlier = finishRemoval(&state)
                state.removal = movie
                classify(&state)

                return .merge(earlier, .run { send in
                    try await clock.sleep(for: Self.undoTime)
                    await send(.removalTimeIsUp, animation: .easeInOut)
                }
                .cancellable(id: CancelID.removal, cancelInFlight: true))

            case .removalUndone:
                state.removal = nil
                classify(&state)

                return .cancel(id: CancelID.removal)

            case .removalTimeIsUp:
                return finishRemoval(&state)

            case let .removed(movie, .success(removed)):
                state.removing.remove(movie.watchLaterId)
                guard removed else {
                    classify(&state)
                    return .none
                }

                if movie.isFromBookmarks {
                    for index in state.planned.indices {
                        state.planned[index].movies.removeAll { $0.movieId.id == movie.watchLaterId.id }
                    }
                }

                if var movies = state.movies.data {
                    movies.removeAll(where: { $0.id == movie.id })
                    state.movies = .data(movies)
                    classify(&state)
                }

                return .none

            case let .removed(movie, .failure(error)):
                // Still on the site: back in its place.
                state.removing.remove(movie.watchLaterId)
                classify(&state)
                state.alert = .error(error)

                return .none

            case let .watchedSwitched(_, .failure(error)):
                state.alert = .error(error)

                return .none

            case .alert:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
    }

    /// Tells the site about the title taken off, if one is waiting.
    private func finishRemoval(_ state: inout State) -> Effect<Action> {
        guard let movie = state.removal else { return .none }

        state.removal = nil
        state.removing.insert(movie.watchLaterId)
        let id = movie.watchLaterId.id
        let folders = movie.isFromBookmarks ? state.planned.filter { $0.movies.contains { $0.movieId.id == id } }.map(\.folder) : []

        return .run { send in
            let result = await Result { try await removeWatchingItemUseCase(item: movie, bookmarkFolders: folders) }

            await send(.removed(movie, result), animation: .easeInOut)
        }
    }

    /// The site's continue list, then what's only in the «Буду смотреть» folders (a title in both is sorted by how
    /// far you got, as any other).
    private func show(_ continued: [MovieWatchLater], _ state: inout State) {
        var seen = Set(continued.compactMap(\.watchLaterId.id))
        let planned = state.planned.flatMap(\.movies)
            .filter { $0.movieId.id.map { seen.insert($0).inserted } ?? false }
            .map(MovieWatchLater.init(planned:))
        state.movies = .data(continued + MovieWatchLater.keepingIds(planned, from: state.movies.data ?? []))
        classify(&state)
    }

    /// Sorts the list into its lists from the site's cards, this Mac's history and what was moved by hand.
    private func classify(_ state: inout State) {
        let now = self.now
        let movies = (state.movies.data ?? []).filter { !state.isTakenOff($0) }
        let withNewEpisodes = Self.seriesWithNewEpisodes(groups: state.updateGroups, watchList: movies, watchedHere: state.watchedHere)
        let seasons = Defaults[.seasonsAiring]
        var segments: [String: WatchingSegment] = [:]
        for movie in movies {
            if movie.isFromBookmarks {
                segments[movie.watchLaterId] = .planned
                continue
            }
            let id = movie.watchLaterId.id
            let facts = WatchingFacts(
                movie,
                entry: state.history[id],
                hasNewEpisode: id.map(withNewEpisodes.contains) ?? false,
                airing: id.flatMap { seasons[$0] },
                now: now
            )
            segments[movie.watchLaterId] = WatchingSegment.resolve(facts, override: id.flatMap { state.overrides[$0] }, now: now)
        }
        state.segments = segments
        if state.movies.data != nil {
            state.continueWatching = movies.filter { movie in
                guard !movie.watched, !movie.isFromBookmarks else { return false }
                let id = movie.watchLaterId.id ?? ""
                if withNewEpisodes.contains(id) { return true }
                // Nothing to continue until a new episode comes out, unless put in «Смотрю» by hand.
                if state.overrides[id]?.segment != .watching, movie.hasNothingLeft(airing: seasons[id], entry: state.history[id], now: now) { return false }
                return movie.day(now: now).map { WatchingSegment.isRecent($0, now: now) } ?? true
            }
        }
        state.releases = movies
            .filter { segments[$0.watchLaterId] == .watching }
            .compactMap { SeriesReleases($0, airing: $0.watchLaterId.id.flatMap { seasons[$0] }, now: now) }
            .sorted { ($0.next?.day ?? .distantFuture) < ($1.next?.day ?? .distantFuture) }
    }

    /// Reads the schedules of the series being watched, one page at a time: only those still coming out and played in
    /// the last two months; again only once nothing is ahead, and then once a day at most.
    private func checkSeasons(_ movies: [MovieWatchLater]) -> Effect<Action> {
        let now = self.now
        let known = Defaults[.seasonsAiring]
        let due = movies.compactMap { movie -> (id: String, movieId: String, season: Int)? in
            guard !movie.watched, !movie.hasEnded, let id = movie.watchLaterId.id, let place = movie.place,
                  known[id]?.isOutdated(season: place.season, now: now) ?? true,
                  let date = ActivityDate.parse(movie.date, now: now),
                  WatchingSegment.isRecent(date, now: now)
            else { return nil }
            return (id, movie.watchLaterId, place.season)
        }
        guard !due.isEmpty else { return .none }

        return .run { send in
            for (index, title) in due.enumerated() {
                if index > 0 { try await BrowsePace.next() }
                let details = try? await getMovieDetailsUseCase(movieId: title.movieId)
                try Task.checkCancellation()
                // A page that didn't answer keeps what was known of the season, and isn't asked again today.
                guard let airing = details.map({ EpisodeSchedule($0.schedule).airing(season: title.season) })
                    ?? known[title.id].flatMap({ $0.season == title.season ? $0 : nil })
                else { continue }

                await send(.seasonChecked(title.id, airing), animation: .easeInOut)
            }
        }
        .cancellable(id: CancelID.seasons, cancelInFlight: true)
    }

    private func loadPlanned() -> Effect<Action> {
        guard Defaults[.isLoggedIn] else { return .none }

        return .run { send in
            // A failure keeps what was there.
            guard let folders = try? await accountRepository.getBookmarks() else { return }

            var planned: [PlannedTitles] = []
            for folder in folders where PlannedFolder.matches(folder.name) && folder.count > 0 {
                var movies: [MovieSimple] = []
                var page = 1
                while movies.count < folder.count {
                    if page > 1 { try await BrowsePace.next() }
                    guard let next = try? await accountRepository.getBookmarksByCategory(id: folder.bookmarkId, page: page) else {
                        if page == 1 { return }
                        break
                    }
                    let fresh = next.filter { movie in !movies.contains { $0.movieId == movie.movieId } }
                    guard !fresh.isEmpty else { break }
                    movies += fresh
                    page += 1
                }
                planned.append(PlannedTitles(folder: folder.bookmarkId, movies: movies))
            }

            await send(.plannedLoaded(planned), animation: .easeInOut)
        }
        .cancellable(id: CancelID.planned, cancelInFlight: true)
    }

    private func load(_ state: State) -> Effect<Action> {
        let asksUpdates = state.updatesCame.map { now.timeIntervalSince($0) > Self.feedLifetime } ?? true

        return .run { send in
            let result = await Result { try await getWatchingLaterMoviesUseCase() }

            await send(.moviesLoaded(result), animation: .easeInOut)

            // Then the new episodes (a failure there changes nothing: the lists stay sorted by date alone).
            if asksUpdates, case .success = result, let groups = try? await accountRepository.getSeriesUpdates() {
                await send(.updatesLoaded(groups), animation: .easeInOut)
            }
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }

    /// The series in the list (not marked watched on the site) with an episode out not watched yet
    /// (`LocalWatched.isWatched`, any voice-over) nor reached by the site. Matched by the series' number.
    static func seriesWithNewEpisodes(groups: [SeriesUpdateGroup], watchList: [MovieWatchLater], watchedHere: LocalWatched = .init()) -> Set<String> {
        let stops = SiteStop.all(in: watchList)
        return Set(groups.flatMap(\.releasedEpisodes).compactMap { item in
            guard let id = item.seriesId.id, stops[id] != nil, item.place != nil,
                  !watchedHere.isWatched(id, item.place), stops[id]?.reaches(item.place) != true
            else { return nil }
            return id
        })
    }
}
