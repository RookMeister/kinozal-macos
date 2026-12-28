import ComposableArchitecture
import Defaults
import Dependencies
import SwiftUI

/// A place in the sidebar, as in the Apple TV app: the sections, «Каталог» (films, series… the collections), then «Библиотека» (the lists of «Досмотреть», the
/// bookmarks, the downloads), the account at the bottom.
enum SidebarItem: Hashable {
    case tab(Tabs)
    case list(WatchingSegment)

    var title: String {
        switch self {
        case let .tab(tab): tab.title
        case let .list(segment): segment.title
        }
    }

    var symbol: String {
        switch self {
        case let .tab(tab): tab.image
        case let .list(segment):
            switch segment {
            case .watching: "play.circle"
            case .planned: "bookmark.circle"
            case .dropped: "pause.circle"
            case .watched: "checkmark.circle"
            }
        }
    }
}

extension Defaults.Keys {
    /// «Каталог» and «Библиотека» folded or not, as they were left.
    static let sidebarCatalogExpanded = Key<Bool>("sidebar_catalog_expanded", default: true)
    static let sidebarLibraryExpanded = Key<Bool>("sidebar_library_expanded", default: true)
    /// Hidden by hand (a narrow window hides it by itself, see ContentView).
    static let isSidebarHidden = Key<Bool>("sidebar_hidden", default: false)
}

extension StoreOf<AppFeature> {
    /// The open section, and in «Досмотреть» its list.
    var openItem: SidebarItem {
        guard self.selectedTab == .watchingLater else { return .tab(self.selectedTab) }
        return self.watchingLater.segment.map(SidebarItem.list) ?? .list(.watching)
    }

    /// Goes to a section, or back to its start if it's the one open.
    func open(_ item: SidebarItem) {
        let tab: Tabs
        switch item {
        case let .tab(section):
            tab = section
        case let .list(segment):
            send(.watchingLater(.segmentSet(segment)))
            tab = .watchingLater
        }

        if tab != self.selectedTab {
            self.selectedTab = tab
        } else if let first = self.path.ids.first {
            send(.path(.popFrom(id: first)))
        }
    }
}

struct KPSidebar: View {
    @Bindable var store: StoreOf<AppFeature>

    @Default(.isLoggedIn) private var isLoggedIn
    @Default(.historyAccount) private var historyAccount
    @Default(.isUserPremium) private var isUserPremium
    @Default(.siteProfile) private var siteProfile
    @Default(.sidebarCatalogExpanded) private var isCatalogExpanded
    @Default(.sidebarLibraryExpanded) private var isLibraryExpanded
    @Environment(Downloader.self) private var downloader
    @Environment(\.openSettings) private var openSettings
    @Environment(\.appearsActive) private var appearsActive
    @Dependency(\.accountRepository) private var accountRepository
    /// The sidebar has the keyboard (a click on a section gives it): ↑ and ↓ go to the section above or below.
    @FocusState private var hasKeyboard: Bool

    /// What's chosen: the open section, and in «Досмотреть» its list.
    private var selection: Binding<SidebarItem?> {
        Binding {
            store.openItem
        } set: { item in
            if let item { store.open(item) }
        }
    }

    var body: some View {
        // No selection of the list's own: the split view rebuilds the page column whenever it changes, which would
        // close a page as it opens. The rows mark the open section themselves (row(_:count:)).
        List {
            Section {
                // The logo and name, as in the first versions' top bar: not a place to go.
                KPLogo(height: 22, mark: Image(.kinoZalMark))
                    .padding(.bottom, 8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                row(.tab(.search))
                row(.tab(.home))
                if isLoggedIn {
                    row(.tab(.newEpisodes))
                    row(.tab(.upcoming))
                }
            }

            // With nobody signed in there's nothing in the rest: the site shows none of it, and what's kept here is
            // someone's own.
            if isLoggedIn {
                Section("Каталог", isExpanded: $isCatalogExpanded) {
                    ForEach(CatalogSection.allCases) { section in
                        row(.tab(.catalog(section)))
                    }
                    row(.tab(.collections))
                }

                Section("Библиотека", isExpanded: $isLibraryExpanded) {
                    ForEach(WatchingSegment.allCases) { segment in
                        row(.list(segment), count: store.watchingLater.count(segment))
                    }
                    row(.tab(.bookmarks))
                }

                Section("На этом Mac") {
                    row(.tab(.history))
                    row(.tab(.downloads), count: downloader.hasDownloads ? downloader.downloadCount : nil)
                }
            }
        }
        .listStyle(.sidebar)
        .focusable()
        .focused($hasKeyboard)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { step(-1) }
        .onKeyPress(.downArrow) { step(1) }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            account
        }
        // One width while it's shown: the sidebar can't be dragged wider or narrower, and AppKit can't lay it out
        // narrower either (SidebarWidthLock).
        .navigationSplitViewColumnWidth(SidebarWidthLock.width)
        .background(SidebarWidthLock())
        .task(id: isLoggedIn ? historyAccount ?? "" : nil) {
            // The nickname and avatar from the site's account page; gone on signing out.
            guard isLoggedIn else {
                siteProfile = nil
                return
            }
            // Two pages (the header for the account's number, then its page): at most once a day.
            if siteProfile != nil, Date.now.timeIntervalSince(Defaults[.siteProfileCheckedAt]) < 86400 { return }
            if let profile = try? await accountRepository.getProfile() {
                siteProfile = profile
                Defaults[.siteProfileCheckedAt] = .now
            }
        }
    }

    /// The sections in their order, as shown: none of a folded group.
    private var shownItems: [SidebarItem] {
        var items: [SidebarItem] = [.tab(.search), .tab(.home)]
        guard isLoggedIn else { return items }
        items += [.tab(.newEpisodes), .tab(.upcoming)]
        if isCatalogExpanded {
            items += CatalogSection.allCases.map { .tab(.catalog($0)) } + [.tab(.collections)]
        }
        if isLibraryExpanded {
            items += WatchingSegment.allCases.map(SidebarItem.list) + [.tab(.bookmarks)]
        }
        items += [.tab(.history), .tab(.downloads)]
        return items
    }

    /// The section `offset` rows away from the open one, opened; nothing past the ends.
    private func step(_ offset: Int) -> KeyPress.Result {
        let items = shownItems
        guard let current = selection.wrappedValue, let index = items.firstIndex(of: current) else {
            if let first = items.first { selection.wrappedValue = first }
            return .handled
        }
        let next = index + offset
        guard items.indices.contains(next) else { return .handled }
        selection.wrappedValue = items[next]
        return .handled
    }

    /// A section. Marked while it's what's on screen: not under a page opened over it (a title, a person, a list), and
    /// a click there goes back to its start. White on the accent in the active window, on grey in the others.
    private func row(_ item: SidebarItem, count: Int? = nil) -> some View {
        let isMarked = store.path.isEmpty && selection.wrappedValue == item
        let isOnAccent = isMarked && appearsActive
        return Button {
            selection.wrappedValue = item
            hasKeyboard = true
        } label: {
            Label {
                HStack {
                    Text(verbatim: item.title)
                        .fontWeight(isMarked ? .semibold : nil)
                        .foregroundStyle(isOnAccent ? Color.white : Color.primary)
                    Spacer(minLength: 4)
                    if let count, count > 0 {
                        Text(verbatim: "\(count)")
                            .font(.callout.monospacedDigit())
                            .fontWeight(isMarked ? .semibold : nil)
                            .foregroundStyle(isOnAccent ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                    }
                }
            } icon: {
                Image(systemName: item.symbol)
                    // The masks are wider than the other symbols.
                    .imageScale(item == .tab(.catalog(.shows)) ? .small : .medium)
                    .foregroundStyle(isOnAccent ? Color.white : Color.accentColor)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isOnAccent ? KP.selection : isMarked ? KP.selectionInactive : .clear)
            )
            .contentShape(Rectangle())
            // The mark reaches past the row's own margins, as the system's does, and takes its whole height: the text
            // and the distance between the rows stay as they were.
            .padding(.horizontal, -8)
            .padding(.vertical, -4)
        }
        .buttonStyle(.plain)
    }

    /// The account at the bottom, as in Apple's apps: who's signed in and the premium left; a click opens the
    /// account in Settings.
    @ViewBuilder
    private var account: some View {
        VStack(spacing: 0) {
            if isLoggedIn {
                Button {
                    AppUI.shared.settingsSection = .general
                    openSettings()
                } label: {
                    HStack(spacing: 10) {
                        AccountAvatar(url: siteProfile?.avatar, size: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: siteProfile.map(\.nickname).flatMap { $0.isEmpty ? nil : $0 } ?? "Аккаунт")
                                .lineLimit(1)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.primary)
                            if let isUserPremium {
                                Text(verbatim: "Premium · \(isUserPremium) дн.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(verbatim: "Без Premium")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Аккаунт и настройки")
            } else {
                Button {
                    store.send(.signInTapped)
                } label: {
                    Label("Войти", systemImage: "person.crop.circle")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 10)
        // The list goes under it when it doesn't fit: hidden there, not showing through.
        .background(.regularMaterial)
    }
}

/// The account's picture from the site, round; the system's person icon when there's none.
struct AccountAvatar: View {
    let url: String?
    let size: CGFloat

    var body: some View {
        if let url, !url.isEmpty {
            KPRemoteImage(url: url, downsample: CGSize(width: size * 2, height: size * 2))
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: size * 0.93))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
        }
    }
}
