import ComposableArchitecture
import Defaults
import SwiftUI

@Reducer
struct AppFeature {
    @Reducer
    enum Path {
        case details(DetailsFeature)
        case list(ListFeature)
        case person(PersonFeature)
    }

    @Reducer
    enum Destination {
        case signIn(SignInFeature)
        case signUp(SignUpFeature)
        case restore(RestoreFeature)
    }

    @ObservableState
    struct State: Equatable {
        var selectedTab: Tabs = .home
        /// A push a feature asked for; the shell takes it and opens it through the page fade.
        var pendingRoute: PendingRoute?

        var path = StackState<Path.State>()

        var home = HomeFeature.State()
        var search = SearchFeature.State()
        var catalog = CatalogFeature.State()
        var collections = CollectionsFeature.State()
        var watchingLater = WatchingLaterFeature.State()
        var bookmarks = BookmarksFeature.State()
        var upcoming = UpcomingFeature.State()
        var seriesUpdates = SeriesUpdatesFeature.State()

        /// Whose history was here last (see `SiteAccount`).
        var account = Defaults[.historyAccount]
        /// Whether what's shown is for someone signed in: it can change while the window is closed.
        var isSignedIn = Defaults[.isLoggedIn]
        var isSignOutPresented = false
        var isPremiumPresented = false
        var isCheckingPremium = false
        /// Why the last check of the premium didn't work out.
        var premiumError: String?

        @Presents var destination: Destination.State?
        @Presents var alert: AlertState<Action.Alert>?
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case path(StackActionOf<Path>)
        case home(HomeFeature.Action)
        case search(SearchFeature.Action)
        case catalog(CatalogFeature.Action)
        case collections(CollectionsFeature.Action)
        case watchingLater(WatchingLaterFeature.Action)
        case bookmarks(BookmarksFeature.Action)
        case upcoming(UpcomingFeature.Action)
        case seriesUpdates(SeriesUpdatesFeature.Action)
        case appLaunched
        /// The journal of viewings changed (or was first read): the library follows.
        case journalChanged
        /// The site's address was saved (the first one, or a new one).
        case siteAddressChanged
        /// It refused this Mac and doesn't any more.
        case siteOpened
        case routeReceived(AppRoute)
        case signInTapped
        /// Opens a title, list or person on the stack (the shell sends it under the page fade).
        case pushRoute(Destinations)
        case pendingRouteTaken
        case signOutConfirmed
        case loggedOut(Result<Bool, any Error>)
        case loggedInChanged(Bool)
        case checkPremium
        case premiumChecked(Result<PremiumMark, any Error>)
        case destination(PresentationAction<Destination.Action>)
        case alert(PresentationAction<Alert>)

        enum Alert: Equatable {}
    }

    private enum CancelID { case journal, premium }

    @Dependency(\.appRouter) private var appRouter
    @Dependency(\.getVersionUseCase) private var getVersionUseCase
    @Dependency(\.logoutUseCase) private var logoutUseCase
    @Dependency(\.getPremiumUseCase) private var getPremiumUseCase
    @Dependency(\.date.now) private var now

    var body: some ReducerOf<Self> {
        BindingReducer()
            .onChange(of: \.selectedTab) { _, _ in
                Reduce { state, _ in
                    state.path = StackState()

                    return .none
                }
            }

        Scope(state: \.home, action: \.home) { HomeFeature() }
        Scope(state: \.search, action: \.search) { SearchFeature() }
        Scope(state: \.catalog, action: \.catalog) { CatalogFeature() }
        Scope(state: \.collections, action: \.collections) { CollectionsFeature() }
        Scope(state: \.watchingLater, action: \.watchingLater) { WatchingLaterFeature() }
            .onChange(of: \.watchingLater.releases) { _, releases in
                Reduce { _, _ in .send(.upcoming(.planAiringDays(releases))) }
            }
        Scope(state: \.upcoming, action: \.upcoming) { UpcomingFeature() }
        Scope(state: \.seriesUpdates, action: \.seriesUpdates) { SeriesUpdatesFeature() }
        Scope(state: \.bookmarks, action: \.bookmarks) { BookmarksFeature() }

        Reduce { state, action in
            switch action {
            case .home(.delegate(.showWatchingLater)):
                state.watchingLater.segment = .watching
                state.selectedTab = .watchingLater

                return .none

            // Home asks for the continue list at launch and on every visit: the library (its counts in the sidebar) is
            // sorted from the same answer, without waiting for its page to open.
            case let .home(.continueLoaded(.success(movies))):
                return .send(.watchingLater(.moviesLoaded(.success(movies))))

            case let .home(.updatesLoaded(.success(groups))):
                state.seriesUpdates.seriesUpdates = .data(groups)
                // Not the ones put in «Перестал смотреть» by hand.
                let episodes = state.home.newEpisodes.filter { state.watchingLater.overrides[$0.id]?.segment != .dropped }

                return .merge(
                    .send(.watchingLater(.updatesLoaded(groups))),
                    .send(.upcoming(.episodesMatched(episodes, groups: groups)))
                )

            case let .upcoming(.feedLoaded(groups)):
                return .send(.home(.updatesLoaded(.success(groups))))

            // A title's page came in: its schedule is taken from it, without another request.
            case let .path(.element(id, .details(.detailsLoaded(.success(details))))):
                guard let movieId = state.path[id: id]?.details?.id else { return .none }
                let opened = Effect<Action>.send(.upcoming(.pageOpened(movieId, details)))
                guard let number = movieId.id,
                      let place = state.watchingLater.movies.data?.first(where: { $0.watchLaterId.id == number })?.place
                else { return opened }

                return .merge(opened, .send(.watchingLater(.seasonChecked(number, EpisodeSchedule(details.schedule).airing(season: place.season)))))

            case let .home(.delegate(.push(route))):
                state.pendingRoute = PendingRoute(route: route)

                return .none

            // Planned afresh at launch even when nothing is coming: what the last launch planned may be out of date.
            case let .watchingLater(.moviesLoaded(.success(movies))), let .watchingLater(.libraryChanged(movies)):
                state.seriesUpdates.watchingIds = Set(movies.compactMap(\.watchLaterId.id))

                return .send(.upcoming(.planAiringDays(state.watchingLater.releases)))

            case let .watchingLater(.historyChanged(history)):
                return .send(.home(.historyChanged(history)))

            // A series' last episode (see TitleMark) unmarked on its page puts it back in «Смотрю»; marked, it's sorted on
            // its own again.
            case let .path(.element(id, .details(.selection(.setWatched(watched, season?, episode?))))):
                guard let place = EpisodePlace(season: season.seasonId, episode: episode.episodeId),
                      let number = state.path[id: id]?.details?.id.id,
                      let movie = state.watchingLater.movies.data?.first(where: { $0.watchLaterId.id == number }),
                      movie.place == place, movie.isCaughtUp(airing: Defaults[.seasonsAiring][number])
                else { return .none }

                return .send(.watchingLater(.moveTo(movie, watched ? nil : .watching)))

            case .watchingLater(.moveTo), .watchingLater(.seasonChecked):
                return .run { send in await send(.home(.seasonChecked), animation: .easeInOut) }

            // «В закладки» on a title's page: its folder may be the «Буду смотреть» one (see PlannedFolder).
            case .path(.element(_, .details(.bookmarkSaved(_, _, .success(true))))):
                return .send(.watchingLater(.reloadPlanned))

            case let .path(.element(_, action)):
                guard let route = action.route else { return .none }

                state.pendingRoute = PendingRoute(route: route)

                return .none

            case let .pushRoute(route):
                state.path.append(Path.State(route))

                return .none

            case .pendingRouteTaken:
                state.pendingRoute = nil

                return .none

            case .appLaunched:
                #if DEBUG
                    // Test hooks (debug builds only): KP_OPEN=<title path> opens a title's page, KP_AUTOPLAY plays it.
                    if let id = ProcessInfo.processInfo.environment["KP_OPEN"] {
                        let movie = MovieSimple(movieId: id)
                        state.path.append(Path.State(ProcessInfo.processInfo.environment["KP_AUTOPLAY"] != nil ? .watch(movie) : .details(movie)))
                    }
                    // KP_SIGNIN shows the sign-in sheet even when signed in (to look at it; nothing is sent until submitted).
                    if ProcessInfo.processInfo.environment["KP_SIGNIN"] != nil {
                        state.destination = .signIn(SignInFeature.State())
                    }
                #endif

                return .merge(
                    .send(.upcoming(.start)),
                    .send(.checkPremium),
                    .run { send in
                        for await route in appRouter.routes() {
                            await send(.routeReceived(route))
                        }
                    },
                    .run { _ in
                        // Only once the user has entered the site's address: the placeholder is never asked anything.
                        guard SiteAddress.isConfigured else { return }

                        let version = try await getVersionUseCase()

                        Defaults[.siteAppVersion] = version
                    }
                )

            case .journalChanged:
                return .run { send in
                    let list = await WatchLibrary.current()
                    // Before the site has ever answered there's nothing to show for it yet.
                    guard Defaults[.isLoggedIn], !list.isEmpty else { return }
                    await send(.watchingLater(.libraryChanged(list)), animation: .easeInOut)
                    await send(.home(.libraryChanged(list)), animation: .easeInOut)
                }
                .cancellable(id: CancelID.journal, cancelInFlight: true)

            case .siteAddressChanged:
                // Home asks the new address afresh (with none it showed «Укажите адрес сайта»), and the site's app
                // version for the headers is read from it.
                return .merge(
                    .send(.home(.reload)),
                    .run { _ in
                        guard SiteAddress.isConfigured else { return }

                        let version = try await getVersionUseCase()

                        Defaults[.siteAppVersion] = version
                    }
                )

            case .siteOpened:
                return .merge(
                    // On screen, a page that couldn't load tries again itself (see `KPErrorView`).
                    state.selectedTab == .home ? .none : .send(.home(.reload)),
                    .send(.checkPremium),
                    .run { _ in await Connectivity.sendWaitingMarks() }
                )

            case .routeReceived(.signOut):
                guard Defaults[.isLoggedIn] else { return .none }

                state.isSignOutPresented = true

                return .none

            case .routeReceived(.signIn), .signInTapped:
                if case .signIn = state.destination {
                    return .none
                }

                state.destination = .signIn(SignInFeature.State())

                return .none

            case let .routeReceived(.title(movie)):
                return .send(.pushRoute(.details(movie)))

            case .routeReceived(.history):
                state.path.removeAll()
                state.selectedTab = .history

                return .none

            case .routeReceived(.premium):
                state.isPremiumPresented = true

                return .none

            case .signOutConfirmed:
                return .run { send in
                    let result = await Result { try await logoutUseCase() }

                    await send(.loggedOut(result))
                }

            // What the site hasn't heard yet waits for this account to be back (see `SiteAccount`).
            case .loggedOut(.success(true)):
                return .none

            case .loggedOut(.success(false)):
                state.alert = .error()

                return .none

            case let .loggedOut(.failure(error)):
                state.alert = .error(error)

                return .none

            case let .loggedInChanged(isLoggedIn):
                if !isLoggedIn, state.selectedTab.needAccount {
                    state.selectedTab = .home
                }

                // A page left open has the last account's ticks.
                let account = Defaults[.historyAccount]
                if !isLoggedIn || (state.account != nil && state.account != account) { state.path = StackState() }
                state.account = account
                state.isSignedIn = isLoggedIn
                state.search = SearchFeature.State()
                state.bookmarks = BookmarksFeature.State()

                // Another account's library: nothing is left of the last one's.
                let history = state.watchingLater.history
                state.watchingLater = WatchingLaterFeature.State()
                state.watchingLater.history = history
                state.seriesUpdates = SeriesUpdatesFeature.State()
                Defaults[.seenReleases] = nil
                Defaults[.titleMarks] = [:]
                SiteList.forget()

                // Signed in or out: Home's banner, rows and «Продолжить просмотр» are different now (the site may
                // show some title pages to signed-in viewers only).
                // Signed out, the site isn't asked: its sections only ask to sign in.
                state.isCheckingPremium = false
                state.premiumError = nil
                guard isLoggedIn else { return .merge(.cancel(id: CancelID.premium), .send(.upcoming(.planAiringDays([])))) }

                return .merge(
                    .concatenate(.cancel(id: CancelID.premium), .send(.checkPremium)),
                    .send(.home(.reload)),
                    .send(.upcoming(.planAiringDays([]))),
                    // What this account agreed to and didn't see through.
                    .run { _ in await ImportSync.shared.resume() }
                )

            // Signed in again over an account already signed in: it may be another one.
            case .destination(.presented(.signIn(.signedIn(.success)))):
                guard Defaults[.isLoggedIn] else { return .none }

                Defaults[.premiumPaidUntil] = nil
                Defaults[.premiumGate] = .unchecked
                state.isCheckingPremium = false

                return .concatenate(.cancel(id: CancelID.premium), .send(.checkPremium))

            case .checkPremium:
                guard Defaults[.isLoggedIn], SiteAddress.isConfigured, !state.isCheckingPremium else { return .none }

                state.isCheckingPremium = true
                state.premiumError = nil

                return .run { send in
                    let result = await Result { try await getPremiumUseCase() }

                    await send(.premiumChecked(result), animation: .easeInOut)
                }
                .cancellable(id: CancelID.premium, cancelInFlight: true)

            case let .premiumChecked(.success(mark)):
                state.isCheckingPremium = false
                Defaults[.premiumGate] = PremiumRule.gate(Defaults[.premiumGate], mark, paidUntil: Defaults[.premiumPaidUntil], now: now)
                if case let .days(days) = mark {
                    Defaults[.premiumPaidUntil] = PremiumRule.paidUntil(days: days, now: now)
                }

                return .none

            // No answer isn't «no premium»: whoever was let in stays in.
            case let .premiumChecked(.failure(error)):
                state.isCheckingPremium = false
                state.premiumError = error.kpMessage

                return .none

            case .destination(.presented(.signIn(.delegate(.showRestore)))):
                state.destination = .restore(RestoreFeature.State())

                return .none

            case .destination(.presented(.signIn(.delegate(.showSignUp)))):
                state.destination = .signUp(SignUpFeature.State())

                return .none

            case .destination(.presented(.signUp(.delegate(.showSignIn)))),
                 .destination(.presented(.restore(.delegate(.showSignIn)))):
                state.destination = .signIn(SignInFeature.State())

                return .none

            case .binding, .path, .home, .search, .catalog, .collections, .watchingLater, .bookmarks, .upcoming, .seriesUpdates, .destination, .alert:
                return .none
            }
        }
        .forEach(\.path, action: \.path)
        .ifLet(\.$destination, action: \.destination)
        .ifLet(\.$alert, action: \.alert)
    }
}

extension AppFeature.Path.State: Equatable {}
extension AppFeature.Destination.State: Equatable {}

extension AppFeature.Path.State {
    init(_ route: Destinations) {
        self = switch route {
        case let .details(movie): .details(DetailsFeature.State(movie: movie))
        case let .watch(movie): .details(DetailsFeature.State(movie: movie, autoWatch: true))
        case let .country(country): .list(ListFeature.State(source: .country(country)))
        case let .category(category, movies): .list(ListFeature.State(source: .category(category), firstPage: movies))
        case let .genre(genre): .list(ListFeature.State(source: .genre(genre)))
        case let .collection(collection): .list(ListFeature.State(source: .collection(collection)))
        case let .customList(movies, title): .list(ListFeature.State(source: .movies(movies, title: title)))
        case let .list(list): .list(ListFeature.State(source: .list(list)))
        case let .person(person): .person(PersonFeature.State(person: person))
        }
    }
}

extension AppFeature.Path.Action {
    var route: Destinations? {
        switch self {
        case let .details(.delegate(.push(route))):
            route
        default:
            nil
        }
    }
}

/// A push waiting for the shell (each one distinct, even to the same place).
struct PendingRoute: Equatable {
    let id = UUID()
    let route: Destinations

    static func == (lhs: PendingRoute, rhs: PendingRoute) -> Bool { lhs.id == rhs.id }
}
