import Foundation

/// What was watched in this app: the episodes played to the end (`ViewingRule.watched`) or marked by hand, and for a
/// series the episode last played, each in its voice-over. The site only says where you are, not that it was watched to
/// the end: it never ticks an episode. Free of the database and the settings (see `LocalWatched+Journal.swift`), so
/// `scripts/tests` can check it.
struct LocalWatched: Equatable, Sendable {
    struct Mark: Hashable, Sendable {
        let place: EpisodePlace
        /// The voice-over's number on the site.
        let acting: String
        /// Its name instead, where the number isn't known.
        var voice = ""
    }

    /// Films watched, by title number.
    var films: Set<String> = []
    /// By title number: its episodes played to the end here.
    var episodes: [String: Set<Mark>] = [:]
    /// By title number: the episode a series was last played at here (those before it, in its voice-over, count as
    /// watched). Only really played: one marked by hand or opened for a moment says nothing of the others.
    var lastPlayed: [String: Mark] = [:]
    /// By title number: its episodes whose tick was taken off, in every voice-over. They stay so whatever is played after
    /// them, until played to the end or marked again.
    var unticked: [String: Set<EpisodePlace>] = [:]

    /// THE rule for whether an episode is watched, everywhere (a title's page, the player, «Новые серии»): played to the
    /// end or marked here, or one after it played here (unless its tick was taken off), in that voice-over. Where this
    /// Mac doesn't know the names of the voice-overs it played the title in (played before they were kept), a name matches
    /// any.
    /// `names`: the voice-overs' names by their number; read only when asked about one of them.
    func isWatched(_ titleId: String?, _ place: EpisodePlace?, voice: WatchVoice, names: @autoclosure () -> [String: String]) -> Bool {
        guard let titleId, let place else { return false }
        let inVoice: (Mark) -> Bool
        switch voice {
        case .any:
            inVoice = { _ in true }
        case let .name(name):
            let names = names()
            let nameKey: (Mark) -> String? = { $0.acting.isEmpty ? Self.voiceKey($0.voice) : names[$0.acting].map(Self.voiceKey) }
            let marks = (episodes[titleId] ?? []).union(lastPlayed[titleId].map { [$0] } ?? [])
            let key = Self.voiceKey(name)
            inVoice = marks.contains(where: { nameKey($0) != nil })
                ? { nameKey($0) == key }
                : { _ in true }
        }
        if episodes[titleId]?.contains(where: { $0.place == place && inVoice($0) }) == true { return true }
        if unticked[titleId]?.contains(place) == true { return false }
        return lastPlayed[titleId].map { inVoice($0) && place < $0.place } ?? false
    }

    /// Marked or unmarked by hand on a title's page: the ticks follow at once (the database is written meanwhile, see
    /// `ViewingLog.mark`). Only that episode's; taken off, it's off in every voice-over, as the page ticks it for any.
    mutating func set(_ watched: Bool, _ titleId: String, _ place: EpisodePlace, acting: String) {
        let mark = Mark(place: place, acting: acting)
        if watched {
            episodes[titleId, default: []].insert(mark)
        } else {
            episodes[titleId] = episodes[titleId]?.filter { $0.place != place }
            if episodes[titleId]?.isEmpty == true { episodes[titleId] = nil }
            unticked[titleId, default: []].insert(place)
        }
    }

    /// «(Дубляж)», «Дубляж » → «дубляж».
    static func voiceKey(_ name: String) -> String {
        name.withoutBrackets.lowercased()
    }

    /// A line of the journal of viewings, as much of it as the rule needs (see `Viewing`).
    struct Line: Sendable {
        let titleId: String
        /// Empty for a film.
        var season = ""
        var episode = ""
        var acting = ""
        var voice = ""
        /// Seconds since 1970; 0 when not known.
        var endedAt: Double
        var finished: Bool
        /// From the site's list, not watched here.
        var isFromSite = false
        /// Only where it was left (`Viewing.Source.place`).
        var isOnlyPlace = false
        /// Opened for less than `ViewingRule.least`, a mere look (`Viewing.isLook`).
        var isLook = false
        /// Marked by hand, not played.
        var isByHand = false
        /// Not a viewing: the episode's tick was taken off (`Viewing.isUntick`).
        var isUntick = false
        /// Not from before the title's places were forgotten (`Viewing.isPlayed`).
        var isPlayed = true
    }

    /// What the journal's lines (of those deleted, only the ticks taken off) say was watched.
    static func from(_ lines: [Line]) -> LocalWatched {
        var watched = LocalWatched()
        watched.films = Set(lines.filter { $0.episode.isEmpty && !$0.isUntick && $0.finished && !$0.isOnlyPlace }.map(\.titleId))
        for line in lines where line.isUntick {
            guard let place = EpisodePlace(season: line.season, episode: line.episode) else { continue }
            watched.unticked[line.titleId, default: []].insert(place)
        }
        for (id, all) in Dictionary(grouping: lines.filter { !$0.episode.isEmpty && !$0.isUntick }, by: \.titleId) {
            func mark(_ line: Line) -> Mark? {
                EpisodePlace(season: line.season, episode: line.episode).map { Mark(place: $0, acting: line.acting, voice: line.voice) }
            }
            // The journal's own stay through a title taken off the lists; what's from before it doesn't.
            let own = all.filter { $0.isOnlyPlace ? $0.isPlayed : !$0.isFromSite }
            for mark in own.filter(\.finished).compactMap(mark) { watched.episodes[id, default: []].insert(mark) }
            let last = own.filter { $0.endedAt > 0 && !$0.isByHand && !$0.isLook }.max { $0.endedAt < $1.endedAt }
            watched.lastPlayed[id] = last.flatMap(mark)
        }
        return watched
    }
}

/// Which voice-over a question about an episode is about.
enum WatchVoice: Equatable, Sendable {
    /// Any: a title's page and the player tick an episode whichever one it was seen in.
    case any
    /// By its name, as «Новые серии» write it: «(Дубляж)».
    case name(String)
}

extension String {
    /// «(Дубляж)» → «Дубляж».
    var withoutBrackets: String { trimmingCharacters(in: CharacterSet(charactersIn: "() ")) }
}
