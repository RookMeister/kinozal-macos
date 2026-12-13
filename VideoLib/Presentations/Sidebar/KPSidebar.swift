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
}

struct KPSidebar: View {
    @Bindable var store: StoreOf<AppFeature>

    @Default(.isLoggedIn) private var isLoggedIn
    @Default(.isUserPremium) private var isUserPremium
    @Default(.siteProfile) private var siteProfile
    @Default(.sidebarCatalogExpanded) private var isCatalogExpanded
    @Default(.sidebarLibraryExpanded) private var isLibraryExpanded
    @Environment(Downloader.self) private var downloader
    @Dependency(\.getProfileUseCase) private var getProfileUseCase

    /// What's chosen: the open section, and in «Досмотреть» its list.
    private var selection: Binding<SidebarItem?> {
        Binding {
            if store.selectedTab == .watchingLater {
                return store.watchingLater.segment.map(SidebarItem.list) ?? .list(.watching)
            }
            return .tab(store.selectedTab)
        } set: { item in
            guard let item else { return }
            switch item {
            case let .tab(tab):
                select(tab)
            case let .list(segment):
                store.send(.watchingLater(.segmentSet(segment)))
                select(.watchingLater)
            }
        }
    }

    /// A section: switch to it, or back to its start if it's the one open.
    private func select(_ tab: Tabs) {
        if tab != store.selectedTab {
            store.selectedTab = tab
        } else if let first = store.path.ids.first {
            store.send(.path(.popFrom(id: first)))
        }
    }

    var body: some View {
        List(selection: selection) {
            Section {
                // The logo and name, as in the first versions' top bar: not a place to go.
                KPLogo(height: 22, mark: Image(.kinoZalMark))
                    .padding(.bottom, 8)
                    .selectionDisabled()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                row(.tab(.search))
                row(.tab(.home))
                if isLoggedIn {
                    row(.tab(.newEpisodes))
                }
                row(.tab(.upcoming))
            }

            Section("Каталог", isExpanded: $isCatalogExpanded) {
                ForEach(CatalogSection.allCases) { section in
                    row(.tab(.catalog(section)))
                }
                row(.tab(.collections))
            }

            if isLoggedIn {
                Section("Библиотека", isExpanded: $isLibraryExpanded) {
                    ForEach(WatchingSegment.allCases) { segment in
                        row(.list(segment), count: store.watchingLater.count(segment))
                    }
                    row(.tab(.bookmarks))
                }
            }

            Section("На этом Mac") {
                row(.tab(.downloads), count: downloader.hasDownloads ? downloader.downloadCount : nil)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            account
        }
        // One width, always: the sidebar can't be dragged wider or narrower, nor hidden (no button, no menu item), and
        // AppKit can't lay it out narrower either (SidebarWidthLock).
        .navigationSplitViewColumnWidth(SidebarWidthLock.width)
        .background(SidebarWidthLock())
        .task(id: isLoggedIn) {
            // The nickname and avatar from the site's account page; gone on signing out.
            guard isLoggedIn else {
                siteProfile = nil
                return
            }
            // Two pages (the header for the account's number, then its page): at most once a day.
            if siteProfile != nil, Date.now.timeIntervalSince(Defaults[.siteProfileCheckedAt]) < 86400 { return }
            if let profile = try? await getProfileUseCase() {
                siteProfile = profile
                Defaults[.siteProfileCheckedAt] = .now
            }
        }
    }

    private func row(_ item: SidebarItem, count: Int? = nil) -> some View {
        Label {
            HStack {
                Text(verbatim: item.title)
                Spacer(minLength: 4)
                if let count, count > 0 {
                    Text(verbatim: "\(count)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: item.symbol)
                // The masks are wider than the other symbols.
                .imageScale(item == .tab(.catalog(.shows)) ? .small : .medium)
        }
        .tag(item)
    }

    /// The account at the bottom, as in Apple's apps: who's signed in and the premium left; a click opens the profile.
    @ViewBuilder
    private var account: some View {
        VStack(spacing: 0) {
            if isLoggedIn {
                Button {
                    selection.wrappedValue = .tab(.profile)
                } label: {
                    HStack(spacing: 10) {
                        AccountAvatar(url: siteProfile?.avatar, size: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: siteProfile.map(\.nickname).flatMap { $0.isEmpty ? nil : $0 } ?? "Аккаунт")
                                .lineLimit(1)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.primary)
                            if let isUserPremium, !KPDemo.isOn {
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
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(store.selectedTab == .profile ? Color.primary.opacity(0.1) : .clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
        .overlay(alignment: .top) { Divider() }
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
