import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI

struct ContentView: View {
    @Bindable var store: StoreOf<AppFeature>

    @State private var pageFade = KPPageFade()
    @State private var scrollState = KPScrollState()
    @FetchAll(WatchHistory.all) private var watchHistory: [WatchHistory]

    @Default(.isLoggedIn) private var isLoggedIn
    @Default(.mirror) private var mirror

    @Bindable private var ui = AppUI.shared
    @State private var isOnboardingPresented = false

    /// The sidebar on the left (sections, the library, the account), the open section or page on the right; a title,
    /// list or person opened from a section is pushed on the shared stack, with a back button over its top-left.
    private var shell: some View {
        NavigationSplitView {
            KPSidebar(store: store)
        } detail: {
            detail
        }
        .frame(minWidth: 1100, minHeight: 680)
        .kpMetricsFromWindow()
        .environment(\.kpScrollState, scrollState)
        .environment(\.kpWatchHistory, KPWatchHistory(byId: Dictionary(watchHistory.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })))
    }

    private var detail: some View {
        ZStack(alignment: .topLeading) {
            NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
                root(for: store.selectedTab)
                    .id(store.selectedTab)
                    .transition(.opacity)
                    .kpScreenChrome()
            } destination: { pathStore in
                PathView(store: pathStore)
                    .kpScreenChrome()
                    .overlay(alignment: .topLeading) { backButton }
            }
            .environment(\.kpNavigate, KPNavigateAction(id: ObjectIdentifier(pageFade)) { [store, pageFade] route in
                pageFade.run(key: route) { store.send(.pushRoute(route)) }
            })
            .onChange(of: store.pendingRoute) { _, pending in
                // A push decided by a feature (a banner's «Подробнее», a link on a title's page) goes the same way.
                guard let pending else { return }
                store.send(.pendingRouteTaken)
                pageFade.run(key: pending.route) { store.send(.pushRoute(pending.route)) }
            }

            // Pages change under this cover (see KPPageFade).
            KP.bg
                .opacity(pageFade.cover)
                .ignoresSafeArea()
                .allowsHitTesting(pageFade.blocking)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: store.path.isEmpty)
        // Under the title bar, not under the sidebar: only the top edge.
        .ignoresSafeArea(edges: .top)
        .background(KP.bg)
    }

    /// Back, on every pushed page: a round button at its top-left, beside the window's own controls (⌘[ too).
    private var backButton: some View {
        Button {
            pageFade.run {
                if let last = store.path.ids.last { store.send(.path(.popFrom(id: last))) }
            }
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(.black.opacity(0.35)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("[", modifiers: .command)
        .help("Назад")
        .accessibilityLabel("Назад")
        .padding(.leading, 20)
        .padding(.top, 10)
    }

    var body: some View {
        shell
        .kpFocusRingOnTab()
        .onChange(of: isLoggedIn) {
            store.send(.loggedInChanged(isLoggedIn))
        }
        .sheet(item: $store.scope(state: \.destination?.signIn, action: \.destination.signIn)) { store in
            SignInSheetView(store: store)
        }
        .sheet(item: $store.scope(state: \.destination?.signUp, action: \.destination.signUp)) { store in
            SignUpSheetView(store: store)
        }
        .sheet(item: $store.scope(state: \.destination?.restore, action: \.destination.restore)) { store in
            RestoreSheetView(store: store)
        }
        .confirmationDialog("key.sign_out.label", isPresented: $store.isSignOutPresented) {
            Button(role: .destructive) {
                store.send(.signOutConfirmed)
            } label: {
                Text("key.yes")
            }
        } message: {
            Text("key.sign_out.q")
        }
        .dialogSeverity(.critical)
        .alert($store.scope(state: \.alert, action: \.alert))
        .confirmationDialog("key.premium_content", isPresented: $store.isPremiumPresented) {
            Link("key.buy", destination: mirror.appending(path: "payments", directoryHint: .notDirectory))
        } message: {
            Text("key.premium.description")
        }
        .sheet(item: $store.scope(state: \.home.seriesUpdates, action: \.home.seriesUpdates)) { store in
            SeriesUpdatesSheetView(store: store)
        }
        .sheet(isPresented: $store.isCommentsRulesPresented) {
            CommentsRulesSheetView()
        }
        .sheet(isPresented: $isOnboardingPresented) {
            OnboardingView { signIn in
                isOnboardingPresented = false

                if signIn {
                    Task {
                        // After the first-run sheet has gone: one sheet at a time.
                        try? await Task.sleep(for: .milliseconds(450))
                        store.send(.signInTapped)
                    }
                }
            }
        }
        .sheet(isPresented: $ui.isDisclaimerPresented) {
            DisclaimerSheetView()
        }
        .task {
            // A fresh install, or one still without the site's address: the first-run screen, once the window is up.
            guard !SiteAddress.isConfigured(mirror) else { return }

            try? await Task.sleep(for: .milliseconds(350))
            isOnboardingPresented = true
        }
        .onChange(of: mirror) { _, newMirror in
            store.send(.siteAddressChanged)

            if !SiteAddress.isConfigured(newMirror) {
                isOnboardingPresented = true
            }
        }
    }

    @ViewBuilder
    private func root(for tab: Tabs) -> some View {
        switch tab {
        case .home:
            HomeView(store: store.scope(state: \.home, action: \.home))
        case .search:
            SearchView(store: store.scope(state: \.search, action: \.search))
        case .categories:
            CategoriesView(store: store.scope(state: \.categories, action: \.categories))
        case .collections:
            CollectionsView(store: store.scope(state: \.collections, action: \.collections))
        case .watchingLater:
            WatchingLaterView(store: store.scope(state: \.watchingLater, action: \.watchingLater))
        case .bookmarks:
            BookmarksView(store: store.scope(state: \.bookmarks, action: \.bookmarks))
        case .downloads:
            DownloadsPage()
        case .profile:
            ProfileView(store: store)
        }
    }
}

private struct PathView: View {
    let store: StoreOf<AppFeature.Path>

    var body: some View {
        Group {
            switch store.case {
            case let .details(store):
                DetailsView(store: store)
            case let .list(store):
                ListView(store: store)
            case let .person(store):
                PersonView(store: store)
            case let .comments(store):
                CommentsView(store: store)
            }
        }
    }
}
