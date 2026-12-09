import ComposableArchitecture
import SwiftUI

/// «Досмотреть»: the site's continue list, what's started first, narrowed by the pills (not finished, series, films)
/// and by segments beside them («Продолжить», «Можно начать», «Похоже, бросили?», «Досмотрено»). A click goes on
/// watching; right-click a poster for its page, to mark it watched or take it off the list.
struct WatchingLaterView: View {
    @Bindable var store: StoreOf<WatchingLaterFeature>

    @Environment(\.kpMetrics) private var metrics
    @Environment(\.kpWatchHistory) private var history

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: metrics.sectionGap - 6) {
                VStack(alignment: .leading, spacing: metrics.stackGap + 6) {
                    KPScreenHeader(title: "Досмотреть", subtitle: subtitle)

                    if let movies = store.movies.data, !movies.isEmpty {
                        filters
                    }

                    if store.segment == .abandoned, store.state.count(.abandoned) > 0 {
                        abandonedNote
                            .transition(.opacity)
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
                                .kpWatchingMenu(movie) {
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

    /// «Все · Не досмотрено · Сериалы · Фильмы», each with how many it holds; then the segments, a pressed one white
    /// (pressed again, off). They wrap onto a second line in a narrow window.
    private var filters: some View {
        let movies = store.movies.data ?? []
        return FlowLayout(spacing: 8) {
            ForEach(WatchingLaterFeature.Filter.allCases) { filter in
                KPPill(
                    title: filter.title,
                    detail: "\(movies.filter(filter.includes).count)",
                    selected: store.filter == filter
                ) {
                    store.send(.filterSelected(filter), animation: .smooth(duration: 0.3))
                }
            }

            Rectangle()
                .fill(KP.chipStrong)
                .frame(width: 1, height: 20)
                .padding(.horizontal, 4)
                .padding(.vertical, 6)

            ForEach(WatchingSegment.allCases) { segment in
                let count = store.state.count(segment)
                KPPill(
                    title: segment.title,
                    detail: "\(count)",
                    selected: store.segment == segment,
                    dimmed: count == 0 && store.segment != segment
                ) {
                    store.send(.segmentSelected(segment), animation: .smooth(duration: 0.3))
                }
                .help(Self.segmentHelp(segment))
            }
        }
        .padding(.horizontal, KP.gutter)
    }

    private static func segmentHelp(_ segment: WatchingSegment) -> String {
        switch segment {
        case .continueWatching: "Смотрели за последний месяц или есть что досмотреть"
        case .canStart: "В списке, но ещё не начато"
        case .abandoned: "Больше двух месяцев без прогресса, досмотрено не больше половины фильма или двух серий"
        case .watched: "Отмечено как просмотренное"
        }
    }

    /// Under the pills in «Похоже, бросили?»: what it means and what to do.
    private var abandonedNote: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "hourglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(KP.sun)
            Text(verbatim: "Больше двух месяцев без прогресса и почти не начато. Нажмите на постер, чтобы вернуться, или уберите его из списка правым кликом.")
                .font(KP.font(13, .medium))
                .foregroundStyle(KP.fg55)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 760, alignment: .leading)
        .padding(.horizontal, KP.gutter)
    }

    private var emptyMessage: String {
        switch store.segment {
        case .continueWatching?: "Ничего начатого за последний месяц"
        case .canStart?: "Всё из списка уже начато"
        case .abandoned?: "Брошенного нет — всё под контролем"
        case .watched?: "Досмотренного пока нет"
        case nil: "Здесь пусто"
        }
    }

    /// «12 в процессе · 30 досмотрено»; under a pill, how many it shows of all.
    private var subtitle: String? {
        guard let movies = store.movies.data, !movies.isEmpty else { return nil }
        guard store.filter == .all, store.segment == nil else { return "\(store.filtered.count) из \(movies.count)" }
        let unwatched = movies.filter { !$0.watched }.count
        return "\(unwatched) в процессе · \(movies.count - unwatched) досмотрено"
    }
}
