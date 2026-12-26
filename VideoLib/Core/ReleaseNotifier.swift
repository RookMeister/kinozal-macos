import Defaults
import Foundation
import UserNotifications

extension Defaults.Keys {
    /// A new episode of a series you're watching is on the site.
    static let newEpisodeNotifications = Key<Bool>("new_episode_notifications", default: true)
    /// The morning an episode comes out by the schedule, even with the app closed.
    static let airingDayNotifications = Key<Bool>("airing_day_notifications", default: true)
    /// The episodes already in the site's «Новые серии» when it was last looked at; nil before the first time.
    static let seenReleases = Key<[String]?>("seen_releases", default: nil)
}

/// КиноЗал: the notifications about new episodes and awaited titles. A click on one opens the title's page.
enum ReleaseNotifier {
    private static let airingPrefix = "airing-"
    /// Planned ahead: macOS keeps 64 at most for an app.
    private static let airingLimit = 40
    private static let airingHour = 10

    /// New episodes on the site: one notification each, or one for all when there are many (after days away).
    static func episodesOut(_ episodes: [NewEpisode]) async {
        guard Defaults[.newEpisodeNotifications], !episodes.isEmpty else { return }
        guard episodes.count > 3 else {
            for episode in episodes {
                await post("episode-\(episode.id)", title: episode.movie.name ?? "", body: "Вышла новая серия: \(episode.place)", movie: episode.movie)
            }
            return
        }
        let names = episodes.prefix(3).map { "«\($0.movie.name ?? "")»" }.joined(separator: ", ")
        await post("episodes", title: "Новые серии: \(episodes.count)", body: "\(names) и другие", movie: nil)
    }

    static func titleOut(_ reminder: ReleaseReminder) async {
        await post("title-\(reminder.id)", title: reminder.movie.name ?? "", body: "Уже можно смотреть", movie: reminder.movie)
    }

    /// The days episodes come out by the schedule, planned ahead: macOS shows them even with the app closed. Replaces
    /// the ones planned before.
    static func planAiringDays(_ series: [SeriesReleases], now: Date) async {
        let center = UNUserNotificationCenter.current()
        let planned = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(airingPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: planned)

        guard Defaults[.airingDayNotifications] else { return }
        let days = series.flatMap { item in item.upcoming.map { (item.movie, $0) } }
            .compactMap { movie, release in
                Calendar.current.date(bySettingHour: airingHour, minute: 0, second: 0, of: release.day).map { (movie: movie, release: release, at: $0) }
            }
            .filter { $0.at > now }
            .sorted { $0.at < $1.at }
            .prefix(airingLimit)
        guard !days.isEmpty, await isAllowed() else { return }

        for day in days {
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: day.at)
            let word = day.release.episodes.count == 1 ? "выходит" : "выходят"
            try? await center.add(UNNotificationRequest(
                identifier: "\(airingPrefix)\(day.movie.movieId)-\(day.release.season)-\(day.release.episodes.lowerBound)",
                content: content(title: day.movie.name ?? "", body: "Сегодня \(word) \(day.release.title)", movie: day.movie),
                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            ))
        }
    }

    /// Asks the first time there's something to tell about.
    @discardableResult
    static func isAllowed() async -> Bool {
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional: return true
        case .notDetermined: return (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        default: return false
        }
    }

    /// The title a notification is about, from what `content` put in it.
    nonisolated static func movie(in userInfo: [AnyHashable: Any]) -> MovieSimple? {
        guard let id = userInfo["movieId"] as? String else { return nil }
        return MovieSimple(movieId: id, name: userInfo["name"] as? String, poster: userInfo["poster"] as? String)
    }

    private static func post(_ id: String, title: String, body: String, movie: MovieSimple?) async {
        guard await isAllowed() else { return }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content(title: title, body: body, movie: movie), trigger: nil))
    }

    private static func content(title: String, body: String, movie: MovieSimple?) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let movie {
            var info = ["movieId": movie.movieId]
            info["name"] = movie.name
            info["poster"] = movie.poster
            content.userInfo = info
        }
        return content
    }
}
