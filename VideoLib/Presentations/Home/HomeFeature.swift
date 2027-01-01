import ComposableArchitecture
import Defaults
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

        /// The first row as it was last time, under the same `id` as the fresh one that takes its place.
        fileprivate var saved: Category?
        /// When the site gave the first row.
        fileprivate var shelfCame: Date?
        fileprivate var nextPage: Categories?

        /// What Home shows: the saved row until the site answers.
        var rows: [Category]? {
            if let saved, categories.isLoading { return [saved] }
            return categories.data
        }
    }

    /// A banner slide: a title's page and what it is to the user («Сейчас в тренде»).
    struct HeroSlide: Equatable, Identifiable {
        let details: MovieDetailed
        let kicker: String

        var id: String { details.movieId }
    }

    enum Action {
        case onAppear
        case reload
        case loadMore(reset: Bool = false)
        case categoryLoaded(Categories, isInitial: Bool, Result<[MovieSimple], any Error>)
        case heroLoaded([MovieDetailed])
        case heroTick
        case heroSelected(Int)
        case heroHeld(Bool)
        case heroVisible(Bool)
        case delegate(Delegate)

        enum Delegate {
            case push(Destinations)
            /// «Все» on «Продолжить просмотр»: the «Досмотреть» section.
            case showWatchingLater
        }
    }

    private enum CancelID { case load, hero, heroTimer }

    /// How many titles take turns in the banner.
    private static let heroCount = 5

    @Dependency(\.movieListsRepository) private var movieListsRepository
    @Dependency(\.getMovieDetailsUseCase) private var getMovieDetailsUseCase
    @Dependency(\.continuousClock) private var clock
    @Dependency(\.uuid) private var uuid
    @Dependency(\.date.now) private var now

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                guard state.categories.needsLoad else { return .none }

                return .send(.reload)

            case .reload:
                // At launch only: later the page is asked for anew for a reason, and an old one would hide it.
                let snapshot = state.categories == .idle ? HomeSnapshot.read() : nil
                state.categories = .loading
                state.paginationState = .idle
                state.nextPage = Categories.allCases.first
                state.saved = snapshot.flatMap { snapshot in
                    Categories.allCases.first.map { Category(category: $0, title: $0.localized, movies: snapshot.movies, id: uuid()) }
                }
                state.hero = snapshot?.hero ?? []
                state.slides = []
                state.heroIndex = 0
                state.heroFailed = false

                guard let page = state.nextPage else { return .cancel(id: CancelID.load) }

                // Closed and opened again a moment later: the site has nothing new to say.
                if let snapshot, Relaunch.isRecent(snapshot.came, for: Relaunch.shelf, now: now) {
                    state.shelfCame = snapshot.came
                    return .merge(.cancel(id: CancelID.load), .send(.categoryLoaded(page, isInitial: true, .success(snapshot.movies))), rebuildSlides(&state))
                }
                state.shelfCame = nil

                return .merge(load(page, isInitial: true), rebuildSlides(&state))

            case let .loadMore(reset):
                // Not from the saved row: the first page is still on its way.
                guard let page = state.nextPage, state.categories.data != nil, state.paginationState == .idle || reset else { return .none }

                state.paginationState = .loading

                return load(page, isInitial: false)

            case let .categoryLoaded(category, isInitial, result):
                if case .success = result {
                    state.nextPage = Categories.allCases.element(after: category)
                }

                let saved = isInitial ? state.saved : nil
                state.saved = nil
                state.paginationState = state.categories.receivePage(
                    result.map { movies in
                        let movies = saved.map { HomeSnapshot.keepingIds(movies, from: $0.movies) } ?? movies
                        return [Category(category: category, title: category.localized, movies: movies, id: saved?.id ?? uuid())]
                    },
                    isInitial: isInitial
                )

                guard isInitial else { return .none }
                guard case let .success(movies) = result else {
                    // The page says what went wrong: last time's banner would be under it.
                    state.hero = []
                    return rebuildSlides(&state)
                }

                if state.shelfCame == nil { state.shelfCame = now }
                let trends = Array(movies.prefix(Self.heroCount))
                return .merge(
                    save(state),
                    // The same titles as last time: their pages needn't be read again.
                    state.hero.map(\.movieId.id) == trends.map(\.movieId.id) ? .none : loadHero(trends, isQuiet: !state.hero.isEmpty)
                )

            case let .heroLoaded(hero):
                state.hero = hero
                state.heroFailed = hero.isEmpty

                return .merge(rebuildSlides(&state), save(state))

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

            case .delegate:
                return .none
            }
        }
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

    private func load(_ category: Categories, isInitial: Bool) -> Effect<Action> {
        .run { send in
            let result = await Result { try await movieListsRepository.getMovies(in: category) }

            await send(.categoryLoaded(category, isInitial: isInitial, result), animation: .easeInOut)
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }

    private func save(_ state: State) -> Effect<Action> {
        guard let movies = state.categories.data?.first?.movies, !movies.isEmpty else { return .none }
        let snapshot = HomeSnapshot(site: Defaults[.mirror], movies: movies, hero: state.hero, came: state.shelfCame)

        return .run { _ in snapshot.save() }
    }

    /// The banner's titles one by one: the first shows as soon as its page is in.
    /// - Parameter isQuiet: last time's banner is on screen, and gives way only to a whole new one.
    private func loadHero(_ movies: [MovieSimple], isQuiet: Bool) -> Effect<Action> {
        .run { send in
            var hero: [MovieDetailed] = []

            for (index, movie) in movies.enumerated() {
                // The first at once (it's on screen); the rest at a person's pace, the banner turns every 10 s anyway.
                if index > 0 { try await BrowsePace.next() }
                guard let details = try? await getMovieDetailsUseCase(movieId: movie.movieId) else { continue }

                hero.append(details)

                if hero.count == 1, !isQuiet {
                    await send(.heroLoaded(hero), animation: .easeInOut)
                }
            }

            if isQuiet ? !hero.isEmpty : hero.count != 1 {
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
}
