import Foundation

// «Досмотреть»'s segments (kept from the recommendations code when it was cut out of КиноЗал).

import Defaults

/// «Досмотреть» split like a watch list: watching, planned, dropped, done. Sorted on its own from the site's cards and
/// this Mac's history; «Перенести в…» on a card puts it in a list by hand.
enum WatchingSegment: String, CaseIterable, Sendable, Hashable, Identifiable {
    case watching
    case planned
    case dropped
    case watched

    var id: Self { self }

    var title: String {
        switch self {
        case .watching: "Смотрю"
        case .planned: "Буду смотреть"
        case .dropped: "Перестал смотреть"
        case .watched: "Просмотрен"
        }
    }

    var symbol: String {
        switch self {
        case .watching: "play.circle"
        case .planned: "bookmark"
        case .dropped: "pause.circle"
        case .watched: "checkmark.circle"
        }
    }

    /// Days of quiet after which a started title counts as dropped.
    private static let droppedAfterDays = 60

    static func isRecent(_ activity: Date, now: Date) -> Bool {
        now.timeIntervalSince(activity) / 86400 <= Double(droppedAfterDays)
    }

    /// Which list a title falls in on its own. Without a date the benefit of the doubt goes to «Смотрю».
    static func classify(_ facts: WatchingFacts, now: Date) -> WatchingSegment {
        if facts.watched { return .watched }
        // On the site a film is in «Досмотреть» because it was played, but how far isn't known unless this Mac played
        // it: it counts as started.
        let filmOfUnknownProgress = !facts.isSeries && facts.filmFraction == nil && !facts.playedHere
        guard facts.isStarted || filmOfUnknownProgress else { return .planned }
        if facts.hasNewEpisode { return .watching }
        // A series watched to its season's end isn't «Смотрю»: it's watched so far, and comes back when a new episode
        // comes out. While the season is still coming out it stays, though there's nothing to play until the next one.
        if facts.caughtUp { return facts.seasonContinues ? .watching : .watched }
        guard let last = facts.lastActivity else { return .watching }
        return isRecent(last, now: now) ? .watching : .dropped
    }

    /// The list a title was put in by hand, unless it was played since (then it's sorted on its own again) or it's
    /// watched on the site (that always wins).
    static func resolve(_ facts: WatchingFacts, override: WatchingOverride?, now: Date) -> WatchingSegment {
        if facts.watched { return .watched }
        if let override, override.holds(since: facts.lastActivity) { return override.segment }
        return classify(facts, now: now)
    }
}

/// A title put in a list by hand, and when.
struct WatchingOverride: Codable, Hashable, Sendable, Defaults.Serializable {
    let segment: WatchingSegment
    let date: Date

    /// Until it's played again; «Просмотрен» is the site's own tick, never kept here.
    func holds(since lastActivity: Date?) -> Bool {
        segment != .watched && lastActivity.map { $0 <= date } ?? true
    }
}

extension WatchingSegment: Codable {}
extension SeasonAiring: Defaults.Serializable {}

extension Defaults.Keys {
    /// «Перенести в…», by the title's number on the site.
    static let watchingOverrides = Key<[String: WatchingOverride]>("watching_overrides", default: [:])
    /// The schedules of the series being watched, by the title's number on the site.
    static let seasonsAiring = Key<[String: SeasonAiring]>("season_schedules", default: [:])
}

/// What's known of a title in «Досмотреть»: the site's card (watched, where you are, its date) and this Mac's history.
struct WatchingFacts: Sendable, Hashable {
    var watched: Bool
    /// The latest of the site's date and this Mac's last play.
    var lastActivity: Date?
    var isSeries: Bool
    /// Where the site says you are («2 сезон 5 серия»), for a series.
    var place: EpisodePlace?
    /// How far this Mac got into a film (0…1; 1 once watched), when it played it.
    var filmFraction: Double?
    /// This Mac played it for 30 s or more (any episode).
    var playedHere: Bool
    /// More episodes came out than you've watched (the site's «Ещё N серий» with fresh activity, or the new-episodes
    /// feed).
    var hasNewEpisode: Bool = false
    /// A series watched up to its last episode out: the site offers no more to watch.
    var caughtUp: Bool = false
    /// The season you're in has more episodes on the schedule.
    var seasonContinues: Bool = false

    /// Any progress at all: a series with a place on the site («1 сезон 1 серия» is a started first episode), or
    /// something played here.
    var isStarted: Bool {
        if playedHere { return true }
        if let fraction = filmFraction, fraction > 0 { return true }
        if isSeries { return place != nil }
        return false
    }
}

extension WatchingFacts {
    /// `entry`: what this Mac last played of it; `airing`: the schedule of the season it's in, once read.
    init(_ movie: MovieWatchLater, entry: WatchHistory?, hasNewEpisode: Bool, airing: SeasonAiring?, now: Date) {
        let playedAt = entry.map { Date(timeIntervalSince1970: $0.updatedAt) }
        let place = movie.place
        self.init(
            watched: movie.watched,
            lastActivity: [playedAt, movie.day(now: now)].compactMap { $0 }.max(),
            isSeries: movie.isSeries,
            place: place,
            filmFraction: movie.isSeries ? nil : entry.flatMap { entry in
                if entry.position >= PlayerFeature.watchedMark { return 1 }
                guard entry.position >= 30, entry.duration > 0 else { return nil }
                return min(1, entry.position / entry.duration)
            },
            playedHere: (entry?.position ?? 0) >= 30,
            hasNewEpisode: hasNewEpisode,
            caughtUp: movie.hasNothingLeft(airing: airing, entry: entry, now: now),
            seasonContinues: place.flatMap { airing?.continues(after: $0, now: now) } ?? false
        )
    }
}

/// The site's dates in «Досмотреть»: «12-10-2026», «12.10.2026», or «сегодня»/«вчера».
enum ActivityDate {
    static func parse(_ text: String, now: Date, calendar: Calendar = .current) -> Date? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasPrefix("сегодня") { return calendar.startOfDay(for: now) }
        if text.hasPrefix("вчера") { return calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) }
        let parts = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard parts.count >= 3 else { return nil }
        let (day, month, year) = (parts[0], parts[1], parts[2] < 100 ? 2000 + parts[2] : parts[2])
        guard (1 ... 31).contains(day), (1 ... 12).contains(month), (1990 ... 2200).contains(year) else { return nil }
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }
}
