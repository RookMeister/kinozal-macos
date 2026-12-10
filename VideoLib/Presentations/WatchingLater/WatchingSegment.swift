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
    static let droppedAfterDays = 60

    /// Which list a title falls in on its own. Without a date the benefit of the doubt goes to «Смотрю».
    static func classify(_ facts: WatchingFacts, now: Date) -> WatchingSegment {
        if facts.watched { return .watched }
        // On the site a film is in «Досмотреть» because it was played, but how far isn't known unless this Mac played
        // it: it counts as started.
        let filmOfUnknownProgress = !facts.isSeries && facts.filmFraction == nil && !facts.playedHere
        guard facts.isStarted || filmOfUnknownProgress else { return .planned }
        if facts.hasNewEpisode { return .watching }
        // A series watched up to the last episode out (the season's end, nothing more to play) isn't «Смотрю»: it's
        // watched so far, and comes back to «Смотрю» when a new episode comes out.
        if facts.caughtUp { return .watched }
        guard let last = facts.lastActivity else { return .watching }
        guard now.timeIntervalSince(last) / 86400 > Double(droppedAfterDays) else { return .watching }
        return .dropped
    }

    /// The list a title was put in by hand, unless it was played since (then it's sorted on its own again) or it's
    /// watched on the site (that always wins).
    static func resolve(_ facts: WatchingFacts, override: WatchingOverride?, now: Date) -> WatchingSegment {
        if facts.watched { return .watched }
        if let override, override.segment != .watched,
           facts.lastActivity.map({ $0 <= override.date }) ?? true
        {
            return override.segment
        }
        return classify(facts, now: now)
    }
}

/// A title put in a list by hand, and when.
struct WatchingOverride: Codable, Hashable, Sendable, Defaults.Serializable {
    let segment: WatchingSegment
    let date: Date
}

extension WatchingSegment: Codable {}

extension Defaults.Keys {
    /// «Перенести в…», by the title's number on the site.
    static let watchingOverrides = Key<[String: WatchingOverride]>("watching_overrides", default: [:])
}

/// What's known of a title in «Досмотреть»: the site's card (watched, where you are, its date) and this Mac's history.
struct WatchingFacts: Sendable, Hashable {
    var watched: Bool
    /// The latest of the site's date and this Mac's last play.
    var lastActivity: Date?
    var isSeries: Bool
    /// Where the site says you are («2 сезон 5 серия»), for a series.
    var season: Int?
    var episode: Int?
    /// How far this Mac got into a film (0…1; 1 once watched), when it played it.
    var filmFraction: Double?
    /// This Mac played it for 30 s or more (any episode).
    var playedHere: Bool
    /// More episodes came out than you've watched (the site's «Ещё N серий» with fresh activity, or the new-episodes
    /// feed).
    var hasNewEpisode: Bool = false
    /// A series watched up to its last episode out: the site offers no more to watch.
    var caughtUp: Bool = false

    /// Any progress at all: a series with a place on the site («1 сезон 1 серия» is a started first episode), or
    /// something played here.
    var isStarted: Bool {
        if playedHere { return true }
        if let fraction = filmFraction, fraction > 0 { return true }
        if isSeries { return season != nil && episode != nil }
        return false
    }

    /// At most half a film, or two episodes of a series, watched.
    var isBarelyStarted: Bool {
        if isSeries {
            guard let season, let episode else { return true }
            // On «1 сезон 3 серия» two are behind you.
            return season == 1 && episode - 1 <= 2
        }
        return (filmFraction ?? 0) <= 0.5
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

// MARK: - The taste stack
