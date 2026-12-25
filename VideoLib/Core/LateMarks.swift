import Foundation

/// Episodes ticked in MyShows long after they were watched. The site keeps only the last episode, with its day: those
/// before it had been watched by then, so a later day in the file is that of the ticking. Whether to go by the site's
/// day, the person is asked. Free of the app, so `scripts/tests` can check it.
enum LateMarks {
    struct Mark: Equatable, Sendable {
        let place: EpisodePlace
        let end: Date
    }

    /// What was decided of a series: up to which episode, and the site's day of that one. One for them all, not one an
    /// episode: there may be thousands.
    struct Rule: Codable, Equatable, Sendable {
        let season: Int
        let episode: Int
        let end: Double
        /// By the site's day; false: as in the file.
        let isAccepted: Bool

        var place: EpisodePlace { EpisodePlace(season: season, episode: episode) }
        var date: Date { Date(timeIntervalSince1970: end) }
    }

    /// Episodes of a series that one answer is for.
    struct Group: Equatable, Sendable {
        let place: EpisodePlace
        let end: Date
        /// nil: not decided.
        let isAccepted: Bool?
        var count: Int
        /// The days in the file, the first and the last.
        var first: Date
        var last: Date
    }

    /// Specials have no place among the rest.
    static func place(_ season: String, _ episode: String) -> EpisodePlace? {
        guard let season = Int(season), let episode = Int(episode), season > 0, episode > 0 else { return nil }
        return EpisodePlace(season: season, episode: episode)
    }

    /// Midnight or another time zone is no difference.
    static func isLate(_ file: Date, _ site: Date, _ calendar: Calendar = .current) -> Bool {
        // More than two days of any length is past the doubt, and there are thousands to go through.
        let gap = file.timeIntervalSince(site)
        guard gap > 0, gap < 3 * 86400 else { return gap > 0 }
        return (calendar.dateComponents([.day], from: calendar.startOfDay(for: site), to: calendar.startOfDay(for: file)).day ?? 0) > 1
    }

    private static func rule(_ place: EpisodePlace, _ rules: [Rule]) -> Rule? {
        rules.filter { place <= $0.place }.min { $0.place < $1.place }
    }

    /// `file`: what «История» would take from the file; `site`: what the site itself had of the series, and when.
    static func groups(file: [Mark], site: [Mark], rules: [Rule], calendar: Calendar = .current) -> [Group] {
        var groups: [Group] = []
        for mark in file {
            let (place, end, isAccepted): (EpisodePlace, Date, Bool?)
            if let rule = rule(mark.place, rules) {
                (place, end, isAccepted) = (rule.place, rule.date, rule.isAccepted)
            } else if let first = site.filter({ mark.place <= $0.place }).min(by: { $0.end < $1.end }) {
                (place, end, isAccepted) = (first.place, first.end, nil)
            } else { continue }
            guard isLate(mark.end, end, calendar) else { continue }
            if let number = groups.firstIndex(where: { $0.place == place && $0.isAccepted == isAccepted }) {
                groups[number].count += 1
                groups[number].first = min(groups[number].first, mark.end)
                groups[number].last = max(groups[number].last, mark.end)
            } else {
                groups.append(Group(place: place, end: end, isAccepted: isAccepted, count: 1, first: mark.end, last: mark.end))
            }
        }
        return groups.sorted { $0.place < $1.place }
    }

    /// The day an episode of the file gets instead of its own.
    static func moved(_ place: EpisodePlace?, _ end: Date, _ rules: [Rule], calendar: Calendar = .current) -> Date? {
        guard let place, let rule = rule(place, rules), rule.isAccepted, isLate(end, rule.date, calendar) else { return nil }
        return rule.date
    }

    /// nil takes the decision back.
    static func decided(_ group: Group, _ isAccepted: Bool?, _ rules: [Rule]) -> [Rule] {
        let others = rules.filter { $0.place != group.place }
        guard let isAccepted else { return others }
        return (others + [Rule(season: group.place.season, episode: group.place.episode, end: group.end.timeIntervalSince1970, isAccepted: isAccepted)]).sorted { $0.place < $1.place }
    }
}

/// A series whose episodes in the file may have been ticked long after they were watched (see `LateMarks`).
struct LateTitle: Identifiable, Equatable, Sendable {
    struct Episode: Equatable, Sendable {
        /// `HistoryEdit.key`.
        let key: String
        let mark: LateMarks.Mark
    }

    /// One question of it.
    struct Asked: Identifiable, Equatable, Sendable {
        let title: LateTitle
        let group: LateMarks.Group
        var id: String { "\(title.id)|\(group.place.season)|\(group.place.episode)" }
    }

    /// Its number on the site.
    let id: String
    let name: String
    let path: String
    let poster: String
    let file: [Episode]
    let site: [LateMarks.Mark]

    /// A date given by hand, or a line deleted, is decided already.
    func groups(_ rules: [String: [LateMarks.Rule]], _ edits: [String: HistoryEdit]) -> [LateMarks.Group] {
        let file = edits.isEmpty ? file : file.filter { edits[$0.key].map { $0.end == nil && $0.deletedAt == nil } ?? true }
        return LateMarks.groups(file: file.map(\.mark), site: site, rules: rules[id] ?? [])
    }

    /// An answer is for the ticked only: of the rest it's asked again. nil takes the decision back.
    static func decided(_ asked: [Asked], _ isAccepted: Bool?, _ rules: [String: [LateMarks.Rule]]) -> [String: [LateMarks.Rule]] {
        var rules = rules
        for asked in asked {
            let new = LateMarks.decided(asked.group, isAccepted, rules[asked.title.id] ?? [])
            rules[asked.title.id] = new.isEmpty ? nil : new
        }
        return rules
    }

    static func open(_ late: [LateTitle], _ rules: [String: [LateMarks.Rule]], _ edits: [String: HistoryEdit]) -> [Asked] {
        late.flatMap { title in title.groups(rules, edits).filter { $0.isAccepted == nil }.map { Asked(title: title, group: $0) } }
    }
}
