import ComposableArchitecture
import SwiftUI

/// «Досмотреть»: the site's continue list, what's started first, narrowed by the pills (not finished, series, films)
/// and by lists beside them («Смотрю», «Буду смотреть», «Перестал смотреть», «Просмотрен»). A click opens the page;
/// right-click a poster to go on watching, move it to another list, mark it watched or take it off.
struct WatchingLaterView: View {
    @Bindable var store: StoreOf<WatchingLaterFeature>

    @Environment(\.kpMetrics) private var metrics
    @Environment(\.kpWatchHistory) private var history

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: metrics.sectionGap - 6) {
                VStack(alignment: .leading, spacing: metrics.stackGap + 6) {
                    KPScreenHeader(title: store.segment?.title ?? "Досмотреть", subtitle: subtitle)

                    if let movies = store.movies.data, !movies.isEmpty {
                        filters
                    }
                }

                if store.movies.data?.isEmpty == false {
                    let movies = store.filtered
                    if movies.isEmpty {
                        KPEmptyView(message: emptyMessage, symbol: store.segment == nil ? "line.3.horizontal.decrease.circle" : "checkmark.circle")
                            .frame(height: 220)
                    } else {
                        KPGrid(items: movies) { movie in
                            WatchingLaterCardView(movie: movie)
                                .equatable()
                                .kpWatchingMenu(
                                    movie,
                                    segment: store.segments[movie.watchLaterId],
                                    isMovedByHand: movie.watchLaterId.id.map { store.overrides[$0] != nil } ?? false,
                                    moveTo: { store.send(.moveTo(movie, $0), animation: .smooth(duration: 0.3)) }
                                ) {
                                    store.send(.switchWatched(movie))
                                } remove: {
                                    store.send(.remove(movie))
                                }
                        }
                    }
                }
            }
            .kpBelowTopBar()
            .padding(.bottom, metrics.screenBottom)
        }
        .scrollIndicators(.automatic)
        .overlay {
            if let error = store.movies.error {
                KPErrorView(message: error.kpMessage) {
                    store.send(.reload)
                }
            } else if let movies = store.movies.data, movies.isEmpty {
                KPEmptyView(message: "Здесь появится то, что вы начали смотреть", symbol: "clock.arrow.circlepath")
            } else if store.movies.isLoading {
                KPLoadingView()
            }
        }
        .background {
            Button("") { store.send(.reload) }
                .keyboardShortcut("r", modifiers: .command)
                .opacity(0)
        }
        .onAppear {
            store.send(.onAppear)
        }
        .onChange(of: history, initial: true) {
            store.send(.historyChanged(history))
        }
        .alert($store.scope(state: \.alert, action: \.alert))
        .dialogSeverity(.critical)
        .kpScreenBackground()
    }

    /// «Все · Сериалы · Фильмы» within the list chosen in the sidebar, each with how many it holds.
    private var filters: some View {
        let movies = (store.movies.data ?? []).filter { store.segment == nil || store.segments[$0.watchLaterId] == store.segment }
        return FlowLayout(spacing: 8) {
            ForEach([WatchingLaterFeature.Filter.all, .series, .films]) { filter in
                KPPill(
                    title: filter.title,
                    detail: "\(movies.filter(filter.includes).count)",
                    selected: store.filter == filter
                ) {
                    store.send(.filterSelected(filter), animation: .smooth(duration: 0.3))
                }
            }
        }
        .padding(.horizontal, KP.gutter)
    }

    private static func titles(_ n: Int) -> String {
        let (ten, hundred) = (n % 10, n % 100)
        let word = ten == 1 && hundred != 11 ? "тайтл" : (2 ... 4).contains(ten) && !(12 ... 14).contains(hundred) ? "тайтла" : "тайтлов"
        return "\(n) \(word)"
    }

    private var emptyMessage: String {
        switch store.segment {
        case .watching?: "Сейчас ничего не смотрите"
        case .planned?: "В планах пусто"
        case .dropped?: "Брошенного нет"
        case .watched?: "Просмотренного пока нет"
        case nil: "Здесь пусто"
        }
    }

    /// «12 тайтлов» in the list, with the filter if one is on.
    private var subtitle: String? {
        guard let movies = store.movies.data, !movies.isEmpty else { return nil }
        let shown = store.filtered.count
        return store.filter == .all ? Self.titles(shown) : "\(Self.titles(shown)) · \(store.filter.title.lowercased())"
    }
}
