import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI

@Reducer
struct HomeFeature {
    @ObservableState
    struct State: Equatable {
        var categories: DataState<[Category]> = .idle
        var paginationState: DataPaginationState = .idle

        /// The banner: the first few titles of the first row, with their pages (large poster, description), one
        /// shown at a time, the next every 10 s.
        var hero: [MovieDetailed] = []
        var heroIndex = 0
        /// None of the banner's pages came (signed out, and the site hides those pages from guests): no banner then.
        var heroFailed = false
        /// The pointer is over the banner: it holds still, so «Смотреть» isn't pulled away mid-aim.
        var heroHeld = false
        /// The banner is scrolled away or the window isn't in front: it doesn't turn (nobody sees it).
        var heroHidden = false
        /// What the banner turns through: the trends.
        var slides: [HeroSlide] = []

        /// «Продолжить просмотр», first on Home when signed in: what you're watching now (a click opens the page).
        var continueWatching: [MovieWatchLater] = []
        /// The continue list has answered once (or failed): until then «Продолжить просмотр» keeps its place with a stand-in row.
        var continueReady = false
        /// Episodes just out of the series you're watching (past where you are) or follow: they keep a series in the
        /// row, and the notifications come from them.
        var newEpisodes: [NewEpisode] = []

        @Presents var alert: AlertState<Action.Alert>?

        /// This Mac's history: a season's last episode left partway is still to be continued.
        var history = KPWatchHistory()
        /// What this Mac watched (see `LocalWatched`): a release already watched isn't new.
        var watchedHere = LocalWatched()

        /// The whole continue list, watched ones too (new episodes are matched against it).
        fileprivate var watchList: [MovieWatchLater] = []
        /// The site's feed of released episodes, and when it came (it's asked for again after 10 minutes).
        fileprivate var updateGroups: [SeriesUpdateGroup]?
        fileprivate var updatesCame: Date?
        fileprivate var listFreshness = Freshness()
        fileprivate var nextPage: Categories?
    }

    /// An episode just out of a series the user watches or follows.
    struct NewEpisode: Identifiable, Equatable, Sendable {
        /// The series' number on the site.
        let id: String
        let movieId: String
        let name: String
        let poster: String?
        /// «5 сезон, 8 серия».
        let place: String

        var simple: MovieSimple { MovieSimple(movieId: movieId, name: name, poster: poster) }
    }

    /// A banner slide: a title's page and what it is to the user («Сейчас в тренде»).
    struct HeroSlide: Equatable, Identifiable {
        let details: MovieDetailed
        let kicker: String

        var id: String { details.movieId }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case reload
        case loadMore(reset: Bool = false)
        case categoryLoaded(Categories, isInitial: Bool, Result<[MovieSimple], any Error>)
        case heroLoaded([MovieDetailed])
        case heroTick
        case heroSelected(Int)
        case heroHeld(Bool)
        case heroVisible(Bool)
        case continueLoaded(Result<[MovieWatchLater], any Error>)
        /// The library as this Mac has it now, without asking the site (see `WatchLibrary`).
        case libraryChanged([MovieWatchLater])
        /// A season's schedule was read: a series may turn out to be watched to its end.
        case seasonChecked
        case historyChanged(KPWatchHistory)
        case watchedHereLoaded(LocalWatched)
        case updatesLoaded(Result<[SeriesUpdateGroup], any Error>)
        case switchWatched(MovieWatchLater)
        case watchedSwitched(MovieWatchLater, Result<Bool, any Error>)
        case remove(MovieWatchLater)
        case removed(MovieWatchLater, Result<Bool, any Error>)
        case alert(PresentationAction<Alert>)
        case delegate(Delegate)

        enum Delegate {
            case push(Destinations)
            /// «Все» on «Продолжить просмотр»: the «Досмотреть» section.
            case showWatchingLater
        }

        enum Alert: Equatable {}
    }

    private enum CancelID { case load, hero, heroTimer, continueWatching, updates }

    /// How long the feed of released episodes is kept before it's asked for again.
    private static let updatesLifetime: TimeInterval = 10 * 60

    /// How many titles take turns in the banner.
    private static let heroCount = 5

    @Dependency(\.getHotMoviesUseCase) private var getHotMoviesUseCase
    @Dependency(\.getWatchingNowMoviesUseCase) private var getWatchingNowMoviesUseCase
    @Dependency(\.getLatestMoviesUseCase) private var getLatestMoviesUseCase
    @Dependency(\.getLatestNewestMoviesUseCase) private var getLatestNewestMoviesUseCase
    @Dependency(\.getLatestMoviesByGenreUseCase) private var getLatestMoviesByGenreUseCase
    @Dependency(\.getPopularMoviesUseCase) private var getPopularMoviesUseCase
    @Dependency(\.getSoonMoviesUseCase) private var getSoonMoviesUseCase
    @Dependency(\.getMovieDetailsUseCase) private var getMovieDetailsUseCase
    @Dependency(\.getWatchingLaterMoviesUseCase) private var getWatchingLaterMoviesUseCase
    @Dependency(\.getSeriesUpdatesUseCase) private var getSeriesUpdatesUseCase
    @Dependency(\.switchWatchedItemUseCase) private var switchWatchedItemUseCase
    @Dependency(\.removeWatchingItemUseCase) private var removeWatchingItemUseCase
    @Dependency(\.continuousClock) private var clock
    @Dependency(\.date.now) private var now
    @Dependency(\.uuid) private var uuid
    @Dependency(\.defaultDatabase) private var database

    var body: some ReducerOf<Self> {
        BindingReducer()

        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .onAppear:
                // Back on Home: «Продолжить просмотр» may have moved (something was just watched).
                guard state.categories.needsLoad else { return loadContinueWatching(state) }

                return .send(.reload)

            case .reload:
                state.categories = .loading
                state.paginationState = .idle
                state.nextPage = Categories.allCases.first
                state.hero = []
                state.slides = []
                state.heroIndex = 0
                state.heroFailed = false
                state.updateGroups = nil
                state.updatesCame = nil
                state.listFreshness = Freshness()
                if !Defaults[.isLoggedIn] {
                    state.watchList = []
                    state.continueWatching = []
                    state.newEpisodes = []
                }

                guard let page = state.nextPage else { return .cancel(id: CancelID.load) }

                return .merge(
                    load(page, isInitial: true),
                    loadContinueWatching(state),
                    .cancel(id: CancelID.updates)
                )

            case let .loadMore(reset):
                guard let page = state.nextPage, state.paginationState == .idle || reset else { return .none }

                state.paginationState = .loading

                return load(page, isInitial: false)

            case let .categoryLoaded(category, isInitial, result):
                if case .success = result {
                    state.nextPage = Categories.allCases.element(after: category)
                }

                state.paginationState = state.categories.receivePage(
                    result.map { [Category(category: category, title: category.localized, movies: $0, id: uuid())] },
                    isInitial: isInitial
                )

                if isInitial, state.hero.isEmpty, case let .success(movies) = result {
                    return loadHero(Array(movies.prefix(Self.heroCount)))
                }

                return .none

            case let .heroLoaded(hero):
                state.hero = hero
                state.heroFailed = hero.isEmpty

                return rebuildSlides(&state)

            case let .heroHeld(held):
                guard held != state.heroHeld else { return .none }

                state.heroHeld = held

                // Paused under the pointer; when it leaves, the banner gets a fresh 10 s (the dot shows them run out).
                return held || state.heroHidden || state.slides.count < 2 ? .cancel(id: CancelID.heroTimer) : heroTimer()

            case let .heroVisible(visible):
                guard visible == state.heroHidden else { return .none }

                state.heroHidden = !visible

                // Turning a banner nobody sees would rebuild Home every 10 s while scrolling the rows below.
                return !visible || state.heroHeld || state.slides.count < 2 ? .cancel(id: CancelID.heroTimer) : heroTimer()

            case .heroTick:
                guard !state.slides.isEmpty, !state.heroHeld, !state.heroHidden else { return .none }

                state.heroIndex = (state.heroIndex + 1) % state.slides.count

                return .none

            case let .heroSelected(index):
                guard state.slides.indices.contains(index) else { return .none }

                state.heroIndex = index

                return heroTimer() // a fresh 10 s for the one just picked

            case let .libraryChanged(movies):
                state.continueReady = true
                state.watchList = MovieWatchLater.keepingIds(movies, from: state.watchList)
                refreshPersonalRows(&state)

                return .none

            case let .continueLoaded(.success(movies)):
                state.continueReady = true
                state.listFreshness.renew(now: now)
                state.watchList = MovieWatchLater.keepingIds(movies, from: state.watchList)
                refreshPersonalRows(&state)

                return loadUpdates(&state)

            case let .historyChanged(history):
                guard history != state.history else { return .none }
                state.history = history
                refreshPersonalRows(&state)

                return .run { send in
                    let watched = (try? await database.read { db in try LocalWatched.read(db) }) ?? LocalWatched()
                    await send(.watchedHereLoaded(watched))
                }

            case let .watchedHereLoaded(watched):
                guard watched != state.watchedHere else { return .none }
                state.watchedHere = watched
                refreshPersonalRows(&state)

                return .none

            case .seasonChecked:
                refreshPersonalRows(&state)

                return .none

            case .continueLoaded(.failure):
                state.continueReady = true
                return .none

            case let .updatesLoaded(.success(groups)):
                state.updateGroups = groups
                state.updatesCame = now
                refreshPersonalRows(&state)

                return .none

            case .updatesLoaded(.failure):
                // A nicety: Home goes on without it.
                return .none

            case let .switchWatched(movie):
                return .run { send in
                    let result = await Result { try await switchWatchedItemUseCase(item: movie) }

                    await send(.watchedSwitched(movie, result), animation: .smooth(duration: 0.35))
                }

            case let .watchedSwitched(movie, .success(switched)):
                guard switched, let index = state.watchList.firstIndex(where: { $0.id == movie.id }) else { return .none }

                state.watchList[index].watched = !movie.watched
                refreshPersonalRows(&state)

                return .none

            case let .remove(movie):
                return .run { send in
                    let result = await Result { try await removeWatchingItemUseCase(item: movie) }

                    await send(.removed(movie, result), animation: .smooth(duration: 0.35))
                }

            case let .removed(movie, .success(removed)):
                guard removed else { return .none }

                state.watchList.removeAll { $0.id == movie.id }
                refreshPersonalRows(&state)

                return .none

            case let .watchedSwitched(_, .failure(error)), let .removed(_, .failure(error)):
                state.alert = .error(error)

                return .none

            case .alert, .delegate:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
    }

    /// The banner's slides: the trends. The slide on screen stays on screen while it's still there.
    private func rebuildSlides(_ state: inout State) -> Effect<Action> {
        var slides: [HeroSlide] = []
        for movie in state.hero where slides.count <= Self.heroCount && !slides.contains(where: { $0.id == movie.movieId }) {
            slides.append(HeroSlide(details: movie, kicker: "Сейчас в тренде"))
        }

        let current = state.slides.indices.contains(state.heroIndex) ? state.slides[state.heroIndex].id : nil
        state.slides = slides
        if let current, let index = slides.firstIndex(where: { $0.id == current }) {
            state.heroIndex = index
        } else {
            state.heroIndex = min(state.heroIndex, max(0, slides.count - 1))
        }

        return slides.count > 1 && !state.heroHeld && !state.heroHidden ? heroTimer() : .cancel(id: CancelID.heroTimer)
    }

    /// «Продолжить просмотр» and the new episodes from the continue list and the feed as they are now.
    private func refreshPersonalRows(_ state: inout State) {
        state.newEpisodes = Self.newEpisodes(groups: state.updateGroups ?? [], watchList: state.watchList, watchedHere: state.watchedHere)
        // «Продолжить просмотр»: what's being watched now (or has a new episode out), as on «Смотрю» (watched in the last two months, or no date to go by).
        let now = self.now
        let seasons = Defaults[.seasonsAiring]
        let overrides = Defaults[.watchingOverrides]
        let withNew = Set(state.newEpisodes.map(\.id))
        state.continueWatching = state.watchList.filter { movie in
            guard !movie.watched else { return false }
            let id = movie.watchLaterId.id ?? ""
            if withNew.contains(id) { return true }
            // Nothing to continue until a new episode comes out, unless put in «Смотрю» by hand.
            if overrides[id]?.segment != .watching, movie.hasNothingLeft(airing: seasons[id], entry: state.history[id], now: now) { return false }
            guard let date = movie.day(now: now) else { return true }
            return WatchingSegment.isRecent(date, now: now)
        }
    }

    /// The feed of released episodes, at most every 10 minutes (Home shows often; the list itself is matched again
    /// every time).
    private func loadUpdates(_ state: inout State) -> Effect<Action> {
        if let loadedAt = state.updatesCame, now.timeIntervalSince(loadedAt) < Self.updatesLifetime {
            return .none
        }

        return .run { send in
            let result = await Result { try await getSeriesUpdatesUseCase() }

            await send(.updatesLoaded(result), animation: .smooth(duration: 0.35))
        }
        .cancellable(id: CancelID.updates, cancelInFlight: true)
    }

    /// The TV's pick: the newest release per series, for series in the continue list or ones the account follows, not
    /// watched yet (`LocalWatched.isWatched`, in any voice-over, nor reached by the site); twenty at most.
    static func newEpisodes(groups: [SeriesUpdateGroup], watchList: [MovieWatchLater], watchedHere: LocalWatched = .init()) -> [NewEpisode] {
        let places = MovieWatchLater.places(in: watchList)
        let stops = SiteStop.all(in: watchList)
        var covers: [String: String] = [:]
        for movie in watchList {
            guard let id = movie.watchLaterId.id else { continue }
            if covers[id] == nil, !movie.cover.isEmpty { covers[id] = movie.cover }
        }

        var seen: Set<String> = []
        var picks: [NewEpisode] = []
        for group in groups {
            for item in group.releasedEpisodes {
                guard picks.count < 20, let id = item.seriesId.id, !seen.contains(id) else { continue }
                guard places[id] != nil || item.tracked else { continue }

                if watchedHere.isWatched(id, item.place) || stops[id]?.reaches(item.place) == true { continue }

                seen.insert(id)
                picks.append(NewEpisode(
                    id: id,
                    movieId: item.seriesId,
                    name: item.seriesName,
                    poster: covers[id],
                    place: NewEpisode.place(of: item)
                ))
            }
        }
        return picks
    }

    private func load(_ category: Categories, isInitial: Bool) -> Effect<Action> {
        .run { send in
            let result = await Result { try await movies(category) }

            await send(.categoryLoaded(category, isInitial: isInitial, result), animation: .easeInOut)
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }

    /// The banner's titles one by one: the first shows as soon as its page is in.
    private func loadHero(_ movies: [MovieSimple]) -> Effect<Action> {
        .run { send in
            var hero: [MovieDetailed] = []

            for (index, movie) in movies.enumerated() {
                // The first at once (it's on screen); the rest at a person's pace, the banner turns every 10 s anyway.
                if index > 0 { try await BrowsePace.next() }
                guard let details = try? await getMovieDetailsUseCase(movieId: movie.movieId) else { continue }

                hero.append(details)

                if hero.count == 1 {
                    await send(.heroLoaded(hero), animation: .easeInOut)
                }
            }

            if hero.count != 1 {
                await send(.heroLoaded(hero)) // all of them, or none (then the banner is left out)
            }
        }
        .cancellable(id: CancelID.hero, cancelInFlight: true)
    }

    private func heroTimer() -> Effect<Action> {
        .run { send in
            for await _ in clock.timer(interval: .seconds(10)) {
                await send(.heroTick, animation: .easeInOut(duration: 0.7))
            }
        }
        .cancellable(id: CancelID.heroTimer, cancelInFlight: true)
    }

    private func loadContinueWatching(_ state: State) -> Effect<Action> {
        // Signed out: a list still on its way is the previous account's.
        guard Defaults[.isLoggedIn] else { return .cancel(id: CancelID.continueWatching) }
        // Back on Home a moment later, with nothing changed on the site since: it's all here.
        guard !state.listFreshness.isFresh(for: SiteList.lifetime, now: now) else { return .none }

        return .run { send in
            let result = await Result { try await getWatchingLaterMoviesUseCase() }

            await send(.continueLoaded(result), animation: .easeInOut)
        }
        .cancellable(id: CancelID.continueWatching, cancelInFlight: true)
    }

    private func movies(_ category: Categories) async throws -> [MovieSimple] {
        switch category {
        case .hot: try await getHotMoviesUseCase(genre: 0)
        case .watchingNow: try await getWatchingNowMoviesUseCase(page: 1, genre: 0)
        case .latest: try await getLatestMoviesUseCase(page: 1, genre: 0)
        case .newest: try await getLatestNewestMoviesUseCase(page: 1, genre: 0)
        case .announced: try await getLatestMoviesByGenreUseCase(genreId: MovieGenre.announcedId, page: 1)
        case .popular: try await getPopularMoviesUseCase(page: 1, genre: 0)
        case .soon: try await getSoonMoviesUseCase(page: 1, genre: 0)
        }
    }
}
