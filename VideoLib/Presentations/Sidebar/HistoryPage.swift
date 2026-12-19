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

    private struct Day: Identifiable {
        let id: Date
        let viewings: [Viewing]
    }

    @FetchAll(Viewing.where { !$0.isDeleted }.order { $0.endedAt.desc() }) private var all: [Viewing]
    @Environment(\.kpMetrics) private var metrics
    @State private var filter = Filter.all

    var body: some View {
        let viewings = Viewing.oncePerItem(all)
        let shown = viewings.filter(filter.includes)
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: metrics.sectionGap - 6) {
                KPScreenHeader(title: "История", subtitle: viewings.isEmpty ? nil : shown.count.counted("просмотр", "просмотра", "просмотров"))

                if !viewings.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(Filter.allCases) { item in
                            KPPill(title: item.title, detail: "\(viewings.count(where: item.includes))", selected: filter == item) { filter = item }
                        }
                    }
                    .padding(.horizontal, KP.gutter)
                }

                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(days(shown)) { day in
                        Section {
                            ForEach(day.viewings) { viewing in
                                ViewingRow(viewing: viewing)
                            }
                        } header: {
                            Text(verbatim: title(day.id))
                                .font(KP.font(16, .bold))
                                .foregroundStyle(KP.fg)
                                .padding(.top, 14)
                                .padding(.bottom, 2)
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
                .padding(.horizontal, KP.gutter)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kpBelowTopBar()
            .padding(.bottom, metrics.screenBottom)
        }
        .overlay {
            if viewings.isEmpty {
                KPEmptyView(message: "Здесь появится всё, что вы посмотрите", symbol: "clock")
            }
        }
        .kpScreenBackground()
    }

    /// The day a viewing ended; one the site gives without a time comes after those with one.
    private func days(_ viewings: [Viewing]) -> [Day] {
        let calendar = Calendar.current
        return Dictionary(grouping: viewings) { calendar.startOfDay(for: $0.end) }
            .map { Day(id: $0.key, viewings: $0.value) }
            .sorted { $0.id > $1.id }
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

    /// «13:36–14:00 · досмотрено», «14:20 · отмечено вручную», «остановились на 12:34 из 23:39».
    private var facts: String {
        let how = viewing.finished ? "досмотрено" : viewing.duration > 0 ? "остановились на \(clock(viewing.position)) из \(clock(viewing.duration))" : "не досмотрено"
        switch viewing.source {
        case .site: return "С сайта, время неизвестно"
        case .manual: return "\(time(viewing.end)) · отмечено вручную"
        case .mac: return "\(time(viewing.end)) · \(how)"
        case .player:
            guard let start = viewing.start else { return "\(time(viewing.end)) · \(how)" }
            let sameDay = Calendar.current.isDate(start, inSameDayAs: viewing.end)
            return "\(sameDay ? "" : "\(ReleaseDay.past(start, now: .now)), ")\(time(start))–\(time(viewing.end)) · \(how)"
        }
    }

    private func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "ru")))
    }

    private func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}
