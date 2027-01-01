import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI

struct ContentView: View {
    @Bindable var store: StoreOf<AppFeature>

    @State private var pageFade = KPPageFade()
    @State private var scrollState = KPScrollState()
    @State private var hoverCard = KPHoverCard()
    @FetchAll(Viewing.all) private var viewings: [Viewing]
    @Default(.placesForgottenAt) private var placesForgottenAt
    /// What was last played of each title, read from the journal as it changes.
    @State private var history = KPWatchHistory()

    @Default(.isLoggedIn) private var isLoggedIn
    @Default(.historyAccount) private var historyAccount
    @Default(.isUserPremium) private var isUserPremium
    @Default(.premiumGate) private var premiumGate
    @Default(.mirror) private var mirror
    @Default(.siteBan) private var siteBan
    @Default(.airingDayNotifications) private var airingDayNotifications

    @Bindable private var ui = AppUI.shared
    @State private var isOnboardingPresented = false
    /// The window's width: less what the sidebar covers, the page's (see kpPageWidth).
    @State private var windowWidth: CGFloat = 0
    @State private var columns: NavigationSplitViewVisibility = Defaults[.isSidebarHidden] ? .detailOnly : .all
    @Default(.isSidebarHidden) private var isSidebarHiddenByHand
    /// The narrowest page the screens are laid out for: the window goes down to it with the sidebar hidden.
    private static let narrowestPage: CGFloat = 880
    private static let narrowestWithSidebar = narrowestPage + SidebarWidthLock.width
    /// How far the sidebar covers the page (macOS 26's sidebar floats over it). Kept here rather than read from the
    /// system each time: a page's first frame gets none, so it would start under the sidebar and slide out.
    @State private var sidebarCover: CGFloat = 0

    private var isSidebarHidden: Bool { columns == .detailOnly }
    /// No room for the sidebar beside the page.
    private var isNarrow: Bool { windowWidth > 0 && windowWidth < Self.narrowestWithSidebar }
    /// What the sidebar covers now.
    private var cover: CGFloat { isSidebarHidden ? 0 : sidebarCover }
    /// What's left for the page (see kpPageWidth).
    private var pageWidth: CGFloat { windowWidth > 0 && (isSidebarHidden || cover > 0) ? windowWidth - cover : 0 }

    private func toggleSidebar() {
        withAnimation { columns = isSidebarHidden ? .all : .detailOnly }
    }

    /// Hidden or shown other than the window's width and the last choice say: that's a new choice. Shown in a narrow
    /// window, it gets the room it needs.
    private func sidebarToggled() {
        guard isSidebarHidden != (isNarrow || isSidebarHiddenByHand) else { return }
        isSidebarHiddenByHand = isSidebarHidden
        if !isSidebarHidden, isNarrow { widenWindow() }
    }

    private func widenWindow() {
        guard let window = Windows.videolib.window, !window.styleMask.contains(.fullScreen), let screen = window.screen?.visibleFrame else { return }
        var frame = window.frame
        frame.size.width = min(Self.narrowestWithSidebar, screen.width)
        frame.origin.x = max(screen.minX, min(frame.minX, screen.maxX - frame.width))
        window.setFrame(frame, display: true, animate: true)
    }

    /// The sidebar on the left (sections, the library, the account), the open section or page on the right; a title,
    /// list or person opened from a section is pushed on the shared stack, with a back button over its top-left.
    private var shell: some View {
        NavigationSplitView(columnVisibility: $columns) {
            KPSidebar(store: store)
        } detail: {
            detail
                .environment(\.kpPageWidth, pageWidth)
                // The page takes whatever width is left: it never pushes the sidebar out.
                .frame(minWidth: 0, maxWidth: .infinity)
                .overlay(alignment: .bottom) {
                    VStack(spacing: 0) {
                        if let removal = store.watchingLater.removal {
                            RemovalBar(name: removal.name) {
                                store.send(.watchingLater(.removalUndone), animation: .smooth(duration: 0.3))
                            }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        if let siteBan { SiteClosedBar(ban: siteBan) }
                    }
                    .padding(.leading, cover)
                }
        }
        .onChange(of: columns) { sidebarToggled() }
        .onChange(of: isNarrow) { _, isNarrow in
            withAnimation { columns = isNarrow || isSidebarHiddenByHand ? .detailOnly : .all }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
        .frame(minWidth: Self.narrowestPage, minHeight: 680)
        .kpMetricsFromWindow()
        .environment(\.kpScrollState, scrollState)
        .environment(\.kpHoverCard, hoverCard)
        .kpHoverCardLayer(hoverCard)
        // It's about the poster under the pointer: gone once that moves or the page changes.
        .onChange(of: scrollState.isScrolling) { _, isScrolling in
            if isScrolling { hoverCard.hide() }
        }
        .onChange(of: pageFade.blocking) { _, changing in
            if changing { hoverCard.hide() }
        }
        .onChange(of: store.selectedTab) { hoverCard.hide() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in hoverCard.hide() }
        .environment(\.kpWatchHistory, history)
        // Here rather than on the library's page: the sidebar's counts need it from the start.
        .onChange(of: history, initial: true) {
            store.send(.watchingLater(.historyChanged(history)))
        }
        .onChange(of: viewings, initial: true) {
            readHistory()
            store.send(.journalChanged)
        }
        .onChange(of: placesForgottenAt) { readHistory() }
    }

    private func readHistory() {
        history = KPWatchHistory(byId: WatchHistory.byTitle(viewings, forgotten: placesForgottenAt))
    }

    private var detail: some View {
        ZStack(alignment: .topLeading) {
            NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
                root(for: store.selectedTab)
                    .id(store.selectedTab)
                    .transition(.opacity)
                    .kpScreenChrome()
                    .toolbar {
                        // The window's bar is there on every page (as Apple TV's), so the traffic lights and the
                        // sidebar don't move when a page with a back button opens: an empty, invisible item holds it.
                        ToolbarItem(placement: .navigation) {
                            Color.clear.frame(width: 1, height: 1)
                                .accessibilityHidden(true)
                        }
                        .kpHiddenToolbarBackground()
                    }
            } destination: { pathStore in
                Group {
                    if isPremiumGateShown {
                        premiumGateView
                    } else {
                        PathView(store: pathStore)
                    }
                }
                    // The stack doesn't hand its environment down to the pages pushed on it: without this, links on a
                    // title's page (the franchise, the cast) open nothing.
                    .environment(\.kpNavigate, navigate)
                    .environment(\.kpWatchHistory, history)
                    .environment(\.kpPageWidth, pageWidth)
                    .kpScreenChrome()
                    .modifier(PushedPageBar(back: backButton))
            }
            .environment(\.kpNavigate, navigate)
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
        // Under the title bar; clear of the sidebar by the last width it covered (see sidebarCover).
        .padding(.leading, cover)
        .animation(.easeInOut(duration: 0.25), value: isSidebarHidden)
        .ignoresSafeArea(edges: [.top, .leading])
        // Not shown before the sidebar's width is known: no first frame under it.
        .opacity(isSidebarHidden || sidebarCover > 0 ? 1 : 0)
        .background {
            Color.clear.onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.leading } action: { cover in
                // Not the widths it goes through while sliding out or in.
                guard cover > 1, cover != sidebarCover, cover > min(sidebarCover, SidebarWidthLock.width * 0.9) else { return }
                // Straight there: never slid, whatever animation is running around it.
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { sidebarCover = cover }
            }
        }
        // The window bar is see-through: the banner runs up under the back button, as on Apple TV.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .background(KP.bg)
    }

    /// Opening a title, list or person: pushed under the page fade.
    private var navigate: KPNavigateAction {
        KPNavigateAction(id: ObjectIdentifier(pageFade)) { [store, pageFade] route in
            pageFade.run(key: route) { store.send(.pushRoute(route)) }
        }
    }

    private func goBack() {
        pageFade.run {
            if let last = store.path.ids.last { store.send(.path(.popFrom(id: last))) }
        }
    }

    /// Back, on every pushed page: the window bar's round button at the page's top-left (⌘[ too).
    private var backButton: some View {
        Button(action: goBack) {
            Image(systemName: "chevron.left")
        }
        .keyboardShortcut("[", modifiers: .command)
        .help("Назад")
        .accessibilityLabel("Назад")
    }

    /// The window with what watches the account. Apart from `body`: all in one, the compiler may give up on it.
    private var window: some View {
        shell
        // The window opens at the size and place it was left at.
        .background(WindowFrameMemory(name: WindowFrameMemory.mainWindow))
        .kpFocusRingOnTab()
        // Signed in or out, or straight in to another account.
        .onChange(of: isLoggedIn ? historyAccount ?? "" : nil) {
            store.send(.loggedInChanged(isLoggedIn))
        }
        // The same while the window was closed: there was nothing to notice it.
        .onAppear {
            if store.isSignedIn != isLoggedIn || (isLoggedIn && store.account != historyAccount) { store.send(.loggedInChanged(isLoggedIn)) }
        }
        // Any page of the site says how much premium is left: when that no longer fits, it's checked. The player has its
        // own window, so what's playing goes on.
        .onChange(of: isUserPremium) { _, days in
            if isLoggedIn, (days != nil) != (premiumGate == .open) { store.send(.checkPremium) }
        }
        // Back from the site, where it may have been bought.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if isPremiumGateShown { store.send(.checkPremium) }
        }
    }

    var body: some View {
        window
        .focusedSceneValue(\.mainWindow, MainWindowActions(store: store, goBack: goBack, isSidebarHidden: isSidebarHidden, toggleSidebar: toggleSidebar))
        .sheet(item: $store.scope(state: \.destination?.signIn, action: \.destination.signIn)) { store in
            SignInSheetView(store: store)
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
        .modifier(HistoryTroubleAlert())
        .modifier(WhatsNewSheet())
        .sheet(isPresented: $ui.isDisclaimerPresented) {
            DisclaimerSheetView()
        }
        .task {
            // A fresh install, or one still without the site's address: the first-run screen, once the window is up.
            guard !SiteAddress.isConfigured(mirror) else { return }

            try? await Task.sleep(for: .milliseconds(350))
            isOnboardingPresented = true
        }
        .onChange(of: airingDayNotifications) {
            store.send(.upcoming(.planAiringDays(store.watchingLater.releases)))
        }
        .onChange(of: siteBan == nil) { _, isOpen in
            if isOpen { store.send(.siteOpened) }
        }
        .onChange(of: mirror) { _, newMirror in
            store.send(.siteAddressChanged)

            if !SiteAddress.isConfigured(newMirror) {
                isOnboardingPresented = true
            }
        }
    }

    private var isPremiumGateShown: Bool {
        isLoggedIn && SiteAddress.isConfigured(mirror) && premiumGate != .open
    }

    private var premiumGateView: some View {
        PremiumGateView(gate: premiumGate, isChecking: store.isCheckingPremium, error: store.premiumError) {
            store.send(.checkPremium)
        }
    }

    @ViewBuilder
    private func root(for tab: Tabs) -> some View {
        // Signed out (as the settings say, the site isn't asked): the site's sections and one's own only ask to sign in.
        if !isLoggedIn, tab.needAccount || (SiteAddress.isConfigured(mirror) && tab.needsSite) {
            KPErrorView(message: "Войдите в аккаунт", signIn: true) {}
        } else if isPremiumGateShown, tab.needsSite {
            premiumGateView
        } else {
            page(for: tab)
        }
    }

    @ViewBuilder
    private func page(for tab: Tabs) -> some View {
        switch tab {
        case .home:
            HomeView(store: store.scope(state: \.home, action: \.home), library: store.scope(state: \.watchingLater, action: \.watchingLater))
        case .search:
            SearchView(store: store.scope(state: \.search, action: \.search))
        case let .catalog(section):
            CatalogView(store: store.scope(state: \.catalog, action: \.catalog), section: section)
        case .collections:
            CollectionsView(store: store.scope(state: \.collections, action: \.collections))
        case .watchingLater:
            WatchingLaterView(store: store.scope(state: \.watchingLater, action: \.watchingLater))
        case .bookmarks:
            BookmarksView(store: store.scope(state: \.bookmarks, action: \.bookmarks))
        case .downloads:
            DownloadsPage()
        case .history:
            HistoryPage()
        case .upcoming:
            UpcomingView(releases: store.watchingLater.releases, isLoading: isLoggedIn && store.watchingLater.movies.data == nil && store.watchingLater.movies.error == nil)
                .onAppear {
                    if isLoggedIn { store.send(.watchingLater(.onAppear)) }
                }
        case .newEpisodes:
            NewEpisodesView(store: store.scope(state: \.seriesUpdates, action: \.seriesUpdates))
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
            }
        }
    }
}

@MainActor
private extension ToolbarItem {
    /// No glass behind the item (macOS 26): for the bar's invisible placeholder.
    @ToolbarContentBuilder
    func kpHiddenToolbarBackground() -> some ToolbarContent {
        if #available(macOS 26.0, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}

/// A pushed page's part of the window's bar, as Apple TV's: the back button on the traffic lights' line (the system's
/// glass circle) and, once the page's own title has scrolled away, that title over a plain strip.
private struct PushedPageBar<Back: View>: ViewModifier {
    let back: Back

    @State private var title: String?

    func body(content: Content) -> some View {
        content
            .environment(\.kpBarTitle, $title)
            .overlay(alignment: .top) {
                if title != nil {
                    KP.bg.opacity(0.97)
                        .overlay(alignment: .bottom) { KP.line.frame(height: 1) }
                        .frame(height: KP.topBarHeight)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .ignoresSafeArea(edges: .top)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigation) { back }
                if let title {
                    ToolbarItem(placement: .navigation) {
                        Text(verbatim: title)
                            .font(KP.font(15, .semibold))
                            .foregroundStyle(KP.fg)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: 480, alignment: .leading)
                    }
                    .kpHiddenToolbarBackground()
                }
            }
    }
}
