import Charts
import Defaults
import SwiftUI

private extension Date {
    func russian(_ style: Date.FormatStyle) -> String { formatted(style.locale(Locale(identifier: "ru"))) }
}

/// «Итоги» in «История»: how much was watched over a month, a year or all the time, when, in which genres and
/// voice-overs, and what most of all.
struct RecapView: View {
    let content: HistoryContent

    @Default(.titleGenres) private var genres
    @Environment(\.kpMetrics) private var metrics
    @State private var span = Recap.Span.month
    /// A day of the period on screen.
    @State private var day = Date.now

    var body: some View {
        let now = Date.now
        let plays = content.plays
        let first = plays.first?.end ?? now
        let period = Recap.period(span, around: day, first: first, now: now)
        let shown = plays.filter { $0.end >= period.start && $0.end < period.end }
        let bar = Recap.bar(span, period)
        let recap = Recap(shown, bar: bar)
        // Only what's on the site has genres to ask for.
        let onSite = recap.titles.map(\.name).filter { content.titles[$0]?.movie != nil }

        VStack(alignment: .leading, spacing: 16) {
            if plays.isEmpty {
                KPEmptyView(message: "Здесь появятся итоги, когда вы что-нибудь посмотрите или отметите в КиноЗале на этом Mac", symbol: "chart.bar")
                    .frame(height: 320)
            } else {
                periods(first: first, now: now)
                if shown.isEmpty {
                    KPEmptyView(message: span == .year ? "В этом году вы ничего не смотрели" : "В этом месяце вы ничего не смотрели", symbol: "chart.bar")
                        .frame(height: 220)
                } else {
                    tiles(recap, days: Set(shown.map { Calendar.current.startOfDay(for: $0.end) }).count)
                    RecapChart(span: span, unit: bar, period: period, bars: recap.bars)
                    if span != .month {
                        RecapCalendar(period: calendarPeriod(period), bars: Recap(shown, bar: .day).bars) { picked in
                            span = .month
                            day = Recap.step(.month, from: picked, by: 0, first: first, now: now)
                        }
                    }
                    details(recap)
                }
            }
        }
        .padding(.horizontal, KP.gutter)
        .task(id: onSite) {
            await TitleGenres.load(onSite)
        }
    }

    // MARK: The period

    private func periods(first: Date, now: Date) -> some View {
        HStack(spacing: 16) {
            HStack(spacing: 8) {
                KPPill(title: "Месяц", selected: span == .month) { span = .month }
                KPPill(title: "Год", selected: span == .year) { span = .year }
                KPPill(title: "Всё время", selected: span == .all) { span = .all }
            }
            if span != .all {
                let calendar = Calendar.current
                HStack(spacing: 8) {
                    arrow("chevron.left", "Раньше", isOn: calendar.compare(day, to: first, toGranularity: span.unit) == .orderedDescending) {
                        day = Recap.step(span, from: day, by: -1, first: first, now: now)
                    }
                    Text(verbatim: periodTitle)
                        .font(KP.font(15, .semibold))
                        .foregroundStyle(KP.fg)
                        .frame(minWidth: 130)
                    arrow("chevron.right", "Позже", isOn: calendar.compare(day, to: now, toGranularity: span.unit) == .orderedAscending) {
                        day = Recap.step(span, from: day, by: 1, first: first, now: now)
                    }
                }
            }
        }
    }

    private func arrow(_ symbol: String, _ help: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(KPIconButtonStyle(diameter: 28))
            .disabled(!isOn)
            .opacity(isOn ? 1 : 0.35)
            .help(help)
            .accessibilityLabel(help)
    }

    /// «Декабрь 2026», «2026».
    private var periodTitle: String {
        let year = "\(Calendar.current.component(.year, from: day))"
        guard span == .month else { return year }
        let month = day.russian(.dateTime.month(.wide))
        // On its own the month comes in the nominative: «декабрь».
        return month.prefix(1).uppercased() + month.dropFirst() + " " + year
    }

    /// The last year of all the time: more doesn't fit in a row.
    private func calendarPeriod(_ period: DateInterval) -> DateInterval {
        guard let yearBefore = Calendar.current.date(byAdding: .year, value: -1, to: period.end) else { return period }
        return DateInterval(start: max(period.start, yearBefore), end: period.end)
    }

    // MARK: What it adds up to

    private func tiles(_ recap: Recap, days: Int) -> some View {
        HStack(spacing: 14) {
            tile("clock", "Посмотрено", Recap.time(recap.seconds))
            tile("film", "Фильмов", recap.films.grouped)
            tile("tv", "Сериалов", recap.series.grouped, detail: recap.episodes > 0 ? recap.episodes.counted("серия", "серии", "серий") : nil)
            tile("calendar", "Дней с просмотром", "\(days)")
        }
    }

    private func tile(_ symbol: String, _ title: String, _ value: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(verbatim: title).foregroundStyle(KP.fg55)
            } icon: {
                Image(systemName: symbol).foregroundStyle(KP.accent)
            }
            .font(KP.font(13, .medium))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: value)
                    .font(KP.font(metrics.compact ? 24 : 28, .bold).monospacedDigit())
                    .foregroundStyle(KP.fg)
                    .minimumScaleFactor(0.6)
                if let detail {
                    Text(verbatim: detail)
                        .font(KP.font(13))
                        .foregroundStyle(KP.fg55)
                }
            }
        }
        .lineLimit(1)
        .recapPanel()
        .accessibilityElement(children: .combine)
    }

    private func details(_ recap: Recap) -> some View {
        let genres = Recap.genres(recap.titles, of: genres)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) { columns(recap, genres: genres) }
            VStack(spacing: 14) { columns(recap, genres: genres) }
        }
    }

    @ViewBuilder
    private func columns(_ recap: Recap, genres: [Recap.Share]) -> some View {
        Group {
            if !genres.isEmpty { RecapShares(title: "Любимые жанры", shares: genres) }
            if !recap.voices.isEmpty { RecapShares(title: "Любимые озвучки", shares: recap.voices) }
            mostWatched(recap)
        }
        .frame(minWidth: 250, idealWidth: 250, maxWidth: .infinity)
    }

    private func mostWatched(_ recap: Recap) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            RecapHeading("Больше всего смотрели")
            ForEach(recap.titles.prefix(5)) { title in
                if let known = content.titles[title.name] {
                    if let movie = known.movie {
                        KPRouteLink(route: .details(movie)) { titleRow(known, title.seconds) }
                            .buttonStyle(.plain)
                    } else {
                        titleRow(known, title.seconds)
                    }
                }
            }
        }
        .recapPanel()
    }

    private func titleRow(_ title: HistoryContent.Title, _ seconds: Double) -> some View {
        HStack(spacing: 12) {
            HistoryPoster(url: title.poster, isSeries: title.isSeries)
                .frame(width: 36, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title.name)
                    .font(KP.font(13.5, .semibold))
                    .foregroundStyle(KP.fg)
                Text(verbatim: "\(title.isSeries ? "Сериал" : "Фильм") · \(Recap.time(seconds))")
                    .font(KP.font(12))
                    .foregroundStyle(KP.fg55)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Panels

private struct RecapHeading: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(verbatim: title)
            .font(KP.font(15, .bold))
            .foregroundStyle(KP.fg)
            .accessibilityAddTraits(.isHeader)
    }
}

private extension View {
    func recapPanel() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KP.surface))
    }
}

/// Genres or voice-overs: each one's part, the biggest first.
private struct RecapShares: View {
    let title: String
    let shares: [Recap.Share]

    var body: some View {
        let total = shares.reduce(0) { $0 + $1.seconds }
        let most = shares.first?.seconds ?? 0
        VStack(alignment: .leading, spacing: 12) {
            RecapHeading(title)
            ForEach(shares.prefix(6)) { share in
                VStack(spacing: 6) {
                    HStack {
                        Text(verbatim: share.name)
                            .foregroundStyle(KP.fg)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(verbatim: total > 0 ? "\(Int((share.seconds / total * 100).rounded())) %" : "")
                            .foregroundStyle(KP.fg55)
                            .monospacedDigit()
                    }
                    .font(KP.font(13))
                    RecapBar(part: most > 0 ? share.seconds / most : 0)
                        .frame(height: 5)
                }
                .help(Recap.time(share.seconds))
                .accessibilityElement(children: .combine)
            }
        }
        .recapPanel()
    }
}

private struct RecapBar: View {
    /// From 0 to 1.
    let part: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(KP.chip)
                Capsule()
                    .fill(KP.accent)
                    .frame(width: part > 0 ? max(proxy.size.height, proxy.size.width * min(part, 1)) : 0)
            }
        }
    }
}

/// The time by day of a month, or by month.
private struct RecapChart: View {
    let span: Recap.Span
    let unit: Calendar.Component
    let period: DateInterval
    let bars: [Recap.Bar]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            RecapHeading(unit == .day ? "По дням" : unit == .month ? "По месяцам" : "По годам")
            Chart(bars) { bar in
                BarMark(x: .value("Дата", bar.date, unit: unit), y: .value("Часы", bar.seconds / 3600), width: width)
                    .foregroundStyle(KP.accent)
                    .cornerRadius(3)
                    .accessibilityLabel(Text(verbatim: bar.date.russian(unit == .day ? .dateTime.day().month(.wide) : unit == .month ? .dateTime.month(.wide).year() : .dateTime.year())))
                    .accessibilityValue(Text(verbatim: Recap.time(bar.seconds)))
            }
            // Whole, so the days without a viewing show as gaps.
            .chartXScale(domain: whole)
            .chartXAxis {
                AxisMarks(values: labelled) { value in
                    if let date = value.as(Date.self) {
                        AxisValueLabel(anchor: .top) {
                            Text(verbatim: label(date))
                                .font(KP.font(11))
                                .foregroundStyle(KP.fg55)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(KP.line)
                    AxisValueLabel {
                        if let hours = value.as(Double.self) {
                            Text(verbatim: Recap.time(hours * 3600))
                                .font(KP.font(11))
                                .foregroundStyle(KP.fg55)
                        }
                    }
                }
            }
            .frame(height: 190)
        }
        .recapPanel()
    }

    /// The period with its first and last bar whole: all the time starts on the day of the first viewing, and the bar of that
    /// year would stick out of the panel.
    private var whole: ClosedRange<Date> {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: unit, for: period.start)?.start ?? period.start
        let end = calendar.dateInterval(of: unit, for: period.end.addingTimeInterval(-1))?.end ?? period.end
        return min(start, period.start) ... max(end, period.end)
    }

    /// How many bars there's room for.
    private var count: Int { Calendar.current.dateComponents([unit], from: period.start, to: period.end).value(for: unit) ?? 1 }

    /// The first months of all the time: a few bars don't spread over the whole panel.
    private var width: MarkDimension { span == .all && count < 8 ? .fixed(56) : .automatic }

    /// The middles of the bars with a name under them: every other day; all the months of a year or all the years, and
    /// fewer the more there are.
    private var labelled: [Date] {
        let calendar = Calendar.current
        let step = unit == .day ? 2 : max(1, Int((Double(count) / (unit == .year ? 20 : 12)).rounded(.up)))
        let first = calendar.dateInterval(of: unit, for: period.start)?.start ?? period.start
        return stride(from: 0, through: count, by: step).compactMap { offset in
            guard let day = calendar.date(byAdding: unit, value: offset, to: first), day < period.end,
                  let bar = calendar.dateInterval(of: unit, for: day) else { return nil }
            return bar.start.addingTimeInterval(bar.duration / 2)
        }
    }

    private func label(_ date: Date) -> String {
        switch span {
        case .month: "\(Calendar.current.component(.day, from: date))"
        case .year: date.russian(.dateTime.month(.abbreviated))
        case .all where unit == .year: "\(Calendar.current.component(.year, from: date))"
        case .all: date.russian(.dateTime.month(.abbreviated).year(.twoDigits))
        }
    }
}

/// A square a day, a column a week: the brighter, the longer was watched. A click opens that month.
private struct RecapCalendar: View {
    let period: DateInterval
    let bars: [Recap.Bar]
    let open: (Date) -> Void

    private static let gap: CGFloat = 3
    private static let square: CGFloat = 14

    var body: some View {
        let seconds = Dictionary(bars.map { ($0.date, $0.seconds) }) { $0 + $1 }.filter { $0.key >= period.start && $0.key < period.end }
        let weeks = Recap.weeks(period)
        VStack(alignment: .leading, spacing: 14) {
            RecapHeading("Календарь просмотров")
            GeometryReader { proxy in
                // A whole year fits the narrowest window: the squares shrink.
                let size = min(Self.square, max(6, (proxy.size.width - 26) / CGFloat(max(weeks.count, 1)) - Self.gap))
                HStack(alignment: .top, spacing: Self.gap) {
                    weekdays(size)
                    ForEach(weeks.indices, id: \.self) { index in
                        VStack(spacing: Self.gap) {
                            month(weeks[index], isFirst: index == 0, size)
                            ForEach(0 ..< 7, id: \.self) { row in
                                cell(weeks[index][row], seconds, size)
                            }
                        }
                    }
                }
            }
            .frame(height: 7 * (Self.square + Self.gap) + 15)
            facts(seconds)
        }
        .recapPanel()
    }

    private func weekdays(_ size: CGFloat) -> some View {
        let names = ["Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"]
        return VStack(alignment: .leading, spacing: Self.gap) {
            Color.clear.frame(height: 15)
            ForEach(0 ..< 7, id: \.self) { row in
                // Every other one, or they crowd.
                Text(verbatim: row.isMultiple(of: 2) ? names[(Calendar.current.firstWeekday - 1 + row) % 7] : "")
                    .frame(height: size)
            }
        }
        .font(KP.font(10))
        .foregroundStyle(KP.fg55)
        .frame(width: 20, alignment: .leading)
    }

    /// Over the week with the month's first day, and over the first one unless the next month starts right after.
    private func month(_ week: [Date?], isFirst: Bool, _ size: CGFloat) -> some View {
        let days = week.compactMap { $0 }
        let calendar = Calendar.current
        let start = days.first { calendar.component(.day, from: $0) == 1 }
            ?? (isFirst ? days.first.flatMap { calendar.component(.day, from: $0) <= 15 ? $0 : nil } : nil)
        return Text(verbatim: start?.russian(.dateTime.month(.abbreviated)) ?? "")
            .font(KP.font(10))
            .foregroundStyle(KP.fg55)
            .fixedSize()
            .frame(width: size, height: 15, alignment: .leading)
    }

    @ViewBuilder
    private func cell(_ day: Date?, _ seconds: [Date: Double], _ size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
        if let day, day <= .now {
            let watched = seconds[day]
            let text = "\(day.russian(.dateTime.day().month(.wide))): \(watched.map(Recap.time) ?? "не смотрели")"
            Button { open(day) } label: {
                shape
                    .fill(Self.colour(watched ?? 0))
                    .overlay { if Calendar.current.isDateInToday(day) { shape.strokeBorder(KP.fg55, lineWidth: 1) } }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .frame(width: size, height: size)
            .help(text)
            .accessibilityLabel(text)
            // Hundreds of empty days are nothing to listen through.
            .accessibilityHidden(watched == nil)
        } else {
            // Still to come: only an outline.
            shape
                .strokeBorder(day == nil ? .clear : KP.line, lineWidth: 1)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }

    /// Up to half an hour, an hour and a half, three hours, more.
    private static func colour(_ seconds: Double) -> Color {
        switch seconds {
        case ...0: KP.chip
        case ..<1800: KP.accent.opacity(0.35)
        case ..<5400: KP.accent.opacity(0.55)
        case ..<10800: KP.accent.opacity(0.78)
        default: KP.accent
        }
    }

    private func facts(_ seconds: [Date: Double]) -> some View {
        HStack(spacing: 18) {
            Text(verbatim: "Больше всего дней подряд: \(Recap.longestRun(Set(seconds.keys)))")
            if let longest = Recap.longestDay(seconds) {
                Text(verbatim: "Самый долгий день: \(longest.day.russian(.dateTime.day().month(.wide))), \(Recap.time(longest.seconds))")
            }
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                Text(verbatim: "Меньше")
                ForEach([0, 1200, 3600, 7200, 14400], id: \.self) { seconds in
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(Self.colour(seconds))
                        .frame(width: 11, height: 11)
                }
                Text(verbatim: "Больше")
            }
            .accessibilityHidden(true)
        }
        .font(KP.font(12))
        .foregroundStyle(KP.fg55)
        .lineLimit(1)
    }
}
