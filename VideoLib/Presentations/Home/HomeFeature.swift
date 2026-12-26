import ComposableArchitecture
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

        fileprivate var nextPage: Categories?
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

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                guard state.categories.needsLoad else { return .none }

                return .send(.reload)

            case .reload:
                state.categories = .loading
                state.paginationState = .idle
                state.nextPage = Categories.allCases.first
                state.hero = []
                state.slides = []
                state.heroIndex = 0
                state.heroFailed = false

                guard let page = state.nextPage else { return .cancel(id: CancelID.load) }

                return load(page, isInitial: true)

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
}
