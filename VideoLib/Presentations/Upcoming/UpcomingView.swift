import Defaults
import SwiftUI
import UserNotifications

/// «Скоро выйдет» in the sidebar: the next episode of each series in «Смотрю» by day, then the titles awaited with
/// «Напомнить о выходе».
struct UpcomingView: View {
    let releases: [SeriesReleases]
    /// The library is still on its way.
    let isLoading: Bool

    @Default(.releaseReminders) private var reminders
    @Environment(\.kpMetrics) private var metrics
    @Environment(\.openURL) private var openURL
    @State private var notificationsDenied = false

    private struct Day: Identifiable {
        let title: String
        let detail: String?
        let series: [SeriesReleases]
        var id: String { title }
    }

    var body: some View {
        // On the minute: «Сегодня» moves on while the page is open.
        TimelineView(.everyMinute) { context in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: metrics.sectionGap - 6) {
                    VStack(alignment: .leading, spacing: 12) {
                        KPScreenHeader(title: "Скоро выйдет", subtitle: "Серии того, что вы смотрите, и ожидаемые премьеры")
                        if notificationsDenied { deniedHint }
                    }

                    ForEach(days(now: context.date)) { day in
                        section(day.title, detail: day.detail) {
                            ForEach(day.series) { SeriesReleaseRow(series: $0, now: context.date) }
                        }
                    }

                    if !reminders.isEmpty {
                        section("Напоминания", detail: nil) {
                            ForEach(sortedReminders) { reminder in
                                ReminderRow(reminder: reminder, now: context.date) {
                                    withAnimation(.easeInOut) { reminders.removeAll { $0.id == reminder.id } }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .kpBelowTopBar()
                .padding(.bottom, metrics.screenBottom)
            }
            .kpReportsScrolling()
        }
        .overlay {
            if releases.isEmpty, reminders.isEmpty {
                if isLoading {
                    KPLoadingView()
                } else {
                    KPEmptyView(message: "Здесь появятся новые серии того, что вы смотрите,\nи фильмы, о выходе которых вы попросили напомнить", symbol: "calendar")
                }
            }
        }
        .task {
            notificationsDenied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        }
        .kpScreenBackground()
    }

    private func section(_ title: String, detail: String?, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                KPSectionTitle(title: title)
                if let detail {
                    Text(verbatim: detail)
                        .font(KP.font(13))
                        .foregroundStyle(KP.fg38)
                }
            }
            VStack(spacing: 8, content: rows)
        }
        .padding(.horizontal, KP.gutter)
    }

    /// The late ones together, then day by day.
    private func days(now: Date) -> [Day] {
        let late = releases.filter { $0.late != nil }
        let byDay = Dictionary(grouping: releases.filter { $0.late == nil }) { $0.next?.day ?? .distantFuture }
        let waiting = late.isEmpty ? [] : [Day(title: "Ждём на сайте", detail: "Серия уже вышла, но на сайте её ещё нет", series: late)]
        return waiting + byDay.keys.sorted().map { day in
            Day(title: ReleaseDay.title(day, now: now), detail: ReleaseDay.countdown(day, now: now), series: byDay[day] ?? [])
        }
    }

    /// What's out first, then by date, then without one.
    private var sortedReminders: [ReleaseReminder] {
        reminders.sorted {
            ($0.availableSince == nil ? 1 : 0, $0.day ?? .distantFuture) < ($1.availableSince == nil ? 1 : 0, $1.day ?? .distantFuture)
        }
    }

    private var deniedHint: some View {
        HStack(spacing: 10) {
            Image(systemName: "bell.slash").foregroundStyle(KP.fg55)
            Text(verbatim: "Уведомления для КиноЗала выключены в Системных настройках")
                .font(KP.font(13))
                .foregroundStyle(KP.fg55)
            Button("Открыть") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { openURL(url) }
            }
            .buttonStyle(KPSecondaryButtonStyle(size: 13))
        }
        .padding(.horizontal, KP.gutter)
    }
}

private struct SeriesReleaseRow: View {
    let series: SeriesReleases
    let now: Date

    var body: some View {
        ReleaseRow(movie: series.movie, detail: detail, note: note) { EmptyView() }
    }

    /// «2 сезон, 11 серия · «Пилот»».
    private var detail: String {
        guard let next = series.next else { return "" }
        return [next.title, next.name.map { "«\($0)»" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// «Вышла 10 декабря» for a late one; else what follows: «Дальше 22 декабря · всего до 19 января».
    private var note: String? {
        if let late = series.late { return "Вышла \(ReleaseDay.short(late.day))" }
        let rest = series.upcoming.dropFirst()
        guard let following = rest.first, let last = rest.last else { return nil }
        let next = "Следующая \(ReleaseDay.short(following.day))"
        return rest.count > 1 ? "\(next), последняя \(ReleaseDay.short(last.day))" : next
    }
}

private struct ReminderRow: View {
    let reminder: ReleaseReminder
    let now: Date
    let remove: () -> Void

    var body: some View {
        ReleaseRow(movie: reminder.movie, detail: detail, note: nil, isOut: reminder.availableSince != nil) {
            Button(action: remove) { Image(systemName: "xmark") }
                .buttonStyle(KPIconButtonStyle(diameter: 30))
                .help("Не напоминать")
        }
    }

    private var detail: String {
        if reminder.availableSince != nil { return "Уже можно смотреть" }
        guard let day = reminder.day else { return reminder.releaseDate.flatMap { $0.isEmpty ? nil : $0 } ?? "Дата выхода неизвестна" }
        guard ReleaseDay.daysLeft(day, now: now) >= 0 else { return "Вышел \(ReleaseDay.short(day)), на сайте ещё нет" }
        return [ReleaseDay.title(day, now: now), ReleaseDay.countdown(day, now: now)].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A title's line: a click opens its page.
private struct ReleaseRow<Trailing: View>: View {
    let movie: MovieSimple
    let detail: String
    let note: String?
    var isOut = false
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 14) {
            KPRouteLink(route: .details(movie)) {
                HStack(spacing: 14) {
                    KPRemoteImage(url: movie.poster, downsample: KP.cardPosterPixels())
                        .frame(width: 44, height: 66)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: movie.name ?? "")
                            .font(KP.font(14, .semibold))
                            .foregroundStyle(KP.fg)
                        Text(verbatim: detail)
                            .font(KP.font(12.5, isOut ? .semibold : .regular))
                            .foregroundStyle(isOut ? KP.sun : KP.fg55)
                        if let note {
                            Text(verbatim: note)
                                .font(KP.font(12))
                                .foregroundStyle(KP.fg38)
                        }
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            trailing()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KP.surface))
    }
}
