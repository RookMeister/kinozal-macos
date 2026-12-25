import Defaults
import SQLiteData
import SwiftUI

/// «История» in the sidebar: what was watched and when, by day, the latest first; each film and episode once.
struct HistoryPage: View {
    private enum Filter: CaseIterable, Identifiable {
        case all, series, films

        var id: Self { self }

        var title: String {
            switch self {
            case .all: "Все"
            case .series: "Сериалы"
            case .films: "Фильмы"
            }
        }

        func includes(_ viewing: Viewing) -> Bool {
            switch self {
            case .all: true
            case .series: viewing.isSeries
            case .films: !viewing.isSeries
            }
        }
    }

    @FetchAll(Viewing.where { !$0.isDeleted }.order { $0.endedAt.desc() }) private var all: [Viewing]
    @Environment(\.kpMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Default(.historyAccount) private var account
    @State private var filter = Filter.all
    /// Put together when something changes, not each time a day is folded.
    @State private var viewings: [Viewing] = []
    @State private var days: [HistoryDay<Viewing>] = []
    private var list = HistoryListState.shared

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: metrics.sectionGap - 6) {
                KPScreenHeader(title: "История", subtitle: viewings.isEmpty ? nil : days.reduce(0) { $0 + $1.items.count }.counted("просмотр", "просмотра", "просмотров"))

                if !viewings.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(Filter.allCases) { item in
                            KPPill(title: item.title, detail: "\(viewings.count(where: item.includes))", selected: filter == item) {
                                filter = item
                                list.folds.narrow(item != .all)
                            }
                        }
                    }
                    .padding(.horizontal, KP.gutter)
                }

                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(days) { section($0) }
                }
                .padding(.horizontal, KP.gutter)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kpBelowTopBar()
            .padding(.bottom, metrics.screenBottom)
        }
        .overlay {
            if viewings.isEmpty, all.isEmpty {
                KPEmptyView(message: "Здесь появится всё, что вы посмотрите", symbol: "clock")
            }
        }
        .kpScreenBackground()
        .onChange(of: account, initial: true) {
            list.use(account)
            list.folds.narrow(filter != .all)
        }
        .onChange(of: all, initial: true) {
            viewings = Viewing.oncePerItem(all)
            show()
        }
        .onChange(of: filter) { show() }
    }

    private func show() { days = HistoryDay.all(viewings.filter(filter.includes)) }

    @ViewBuilder
    private func section(_ day: HistoryDay<Viewing>) -> some View {
        let isLong = day.items.count > KPFolding.mostMoving
        VStack(alignment: .leading, spacing: 0) {
            KPDayHeader(title: title(day.id), count: day.items.count, isOpen: list.folds.isOpen(day.id)) {
                KPFolding.toggle(isStill: isStill || isLong) { list.folds.toggle(day.id) }
            }
            .padding(.top, 14)
            KPFold(isOpen: list.folds.isOpen(day.id)) {
                Group {
                    // A long day isn't laid out all at once.
                    if isLong { LazyVStack(spacing: 8) { rows(day) } } else { VStack(spacing: 8) { rows(day) } }
                }
                .padding(.top, 10)
            }
            .padding(.bottom, 8)
        }
    }

    private func rows(_ day: HistoryDay<Viewing>) -> some View {
        ForEach(day.items) { ViewingRow(viewing: $0) }
    }

    private func title(_ day: Date) -> String {
        let text = ReleaseDay.past(day, now: .now)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// A viewing: the title (a click opens its page), what of it, when and how far.
private struct ViewingRow: View {
    let viewing: Viewing

    var body: some View {
        KPRouteLink(route: .details(viewing.movie)) {
            HStack(spacing: 14) {
                KPRemoteImage(url: viewing.poster, downsample: KP.cardPosterPixels())
                    .frame(width: 40, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: viewing.name)
                        .font(KP.font(14, .semibold))
                        .foregroundStyle(KP.fg)
                    if !viewing.detail.isEmpty {
                        Text(verbatim: viewing.detail)
                            .font(KP.font(12.5))
                            .foregroundStyle(KP.fg55)
                    }
                    Text(verbatim: facts)
                        .font(KP.font(12))
                        .foregroundStyle(KP.fg38)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KP.surface))
    }

    /// «14:00 · досмотрено», «14:20 · отмечено вручную», «остановились на 12:34 из 23:39».
    private var facts: String {
        let how = viewing.finished ? "досмотрено" : viewing.duration > 0 ? "остановились на \(clock(viewing.position)) из \(clock(viewing.duration))" : "не досмотрено"
        switch viewing.source {
        case .site: return "С сайта, время неизвестно"
        case .manual: return "\(time(viewing.end)) · отмечено вручную"
        case .mac, .player, .place: return "\(time(viewing.end)) · \(how)"
        }
    }

    private func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "ru")))
    }

    private func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}
