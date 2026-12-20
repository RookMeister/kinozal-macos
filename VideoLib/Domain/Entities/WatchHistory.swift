import Foundation

/// What this Mac last played of a title: the voice-over, season and episode, how far in and how long it runs. The title's
/// last viewing in the journal; posters show it as a thin bar and «Продолжить просмотр» as «Осталось 42 мин».
struct WatchHistory: Identifiable, Hashable, Sendable {
    /// The title's number on the site (the one in its page's path).
    let id: String
    let acting: String
    let season: String
    let episode: String
    /// Seconds in; `ViewingRule.watched` once watched (the credits reached or played to the end).
    let position: Double
    /// The stream's real length, in seconds.
    let duration: Double
    /// When it was last played (seconds since 1970).
    let updatedAt: Double
}

extension WatchHistory {
    /// How far in (0…1): from 30 s until it's watched, at least a sliver so the bar shows.
    var fraction: Double? {
        guard position >= 30, position < ViewingRule.watched, duration > 0 else { return nil }
        let fraction = position / duration
        return fraction < 0.985 ? Swift.max(0.04, fraction) : nil
    }

    /// Left partway here in the very episode the site has you on, and not watched elsewhere on a later day.
    func isPartway(at place: EpisodePlace?, siteDay: Date?, calendar: Calendar = .current) -> Bool {
        guard fraction != nil, let place, EpisodePlace(season: season, episode: episode) == place else { return false }
        return siteDay.map { calendar.startOfDay(for: Date(timeIntervalSince1970: updatedAt)) >= $0 } ?? true
    }

    /// «Осталось 42 мин», «Осталось 1 ч 5 мин».
    var remainingText: String? {
        guard fraction != nil else { return nil }
        let minutes = Swift.max(1, Int(((duration - position) / 60).rounded()))
        let hours = minutes / 60
        return hours > 0
            ? "Осталось \(hours) ч" + (minutes % 60 > 0 ? " \(minutes % 60) мин" : "")
            : "Осталось \(minutes) мин"
    }
}

extension WatchHistory {
    init(_ viewing: Viewing) {
        self.init(
            id: viewing.titleId, acting: viewing.acting, season: viewing.season, episode: viewing.episode,
            position: viewing.place ?? 0, duration: viewing.duration, updatedAt: viewing.endedAt
        )
    }

    /// By title number. `forgotten`: see `ViewingLog.forgetPlaces`.
    static func byTitle(_ viewings: [Viewing], forgotten: [String: Double]) -> [String: WatchHistory] {
        Dictionary(viewings.filter { $0.endedAt > 0 && $0.isPlayed(forgotten) }.map { ($0.titleId, $0) }) { $0.endedAt >= $1.endedAt ? $0 : $1 }
            .mapValues(WatchHistory.init)
    }
}
