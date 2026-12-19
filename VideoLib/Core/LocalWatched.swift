import Defaults
import Foundation
import SQLiteData

extension Defaults.Keys {
    /// The voice-overs' names by their number on the site (the same number on every title), as their pages showed them:
    /// «Новые серии» names a voice-over, this Mac's history numbers it.
    static let actingNames = Key<[String: String]>("acting_names", default: [:])
}

/// What this Mac has watched: the episodes the player marked as played to the end (`PlayerFeature.watchedMark`), and
/// for a series the episode last played, each in its voice-over. For a title it knows, it alone decides; the site's
/// marks are only for titles never played here.
struct LocalWatched: Equatable, Sendable {
    struct Mark: Hashable, Sendable {
        let place: EpisodePlace
        /// The voice-over's number on the site.
        let acting: String
        /// Its name instead, for what the site's list says was watched elsewhere.
        var voice = ""
    }

    /// Films watched, by title number.
    var films: Set<String> = []
    /// By title number: its episodes played to the end here.
    var episodes: [String: Set<Mark>] = [:]
    /// By title number: the episode a series was last played at here (those before it, in its voice-over, count as
    /// watched).
    var lastPlayed: [String: Mark] = [:]

    /// Something of the title was played here: then only this decides what's watched, not the site.
    func knows(_ titleId: String?) -> Bool {
        guard let titleId else { return false }
        return episodes[titleId] != nil || lastPlayed[titleId] != nil
    }

    /// THE rule for whether an episode is watched, everywhere (a title's page, the player, both «Новые серии»). A title
    /// played here: this Mac's history alone, in `voice`. Else the site's: up to where it has you (it counts the one
    /// you're on as watched), when that's in `voice`.
    func isWatched(_ titleId: String?, _ place: EpisodePlace?, voice: WatchVoice = .any, site: SiteStop?) -> Bool {
        guard let titleId, let place else { return false }
        if knows(titleId) { return isWatchedHere(titleId, place, voice: voice) }
        guard let site, site.isIn(voice) else { return false }
        return place <= site.place
    }

    /// Played to the end here, or one after it played here since, in that voice-over. Where this Mac doesn't know the
    /// names of the voice-overs it played the title in (played before they were kept), a name matches any.
    private func isWatchedHere(_ titleId: String, _ place: EpisodePlace, voice: WatchVoice) -> Bool {
        let names = Defaults[.actingNames]
        let nameKey: (Mark) -> String? = { $0.acting.isEmpty ? Self.voiceKey($0.voice) : names[$0.acting].map(Self.voiceKey) }
        let inVoice: (Mark) -> Bool
        switch voice {
        case .any:
            inVoice = { _ in true }
        case let .acting(acting):
            let key = names[acting].map(Self.voiceKey)
            inVoice = { $0.acting == acting || ($0.acting.isEmpty && nameKey($0) == key) }
        case let .name(name):
            let marks = (episodes[titleId] ?? []).union(lastPlayed[titleId].map { [$0] } ?? [])
            let key = Self.voiceKey(name)
            inVoice = marks.contains(where: { nameKey($0) != nil })
                ? { nameKey($0) == key }
                : { _ in true }
        }
        if episodes[titleId]?.contains(where: { $0.place == place && inVoice($0) }) == true { return true }
        return lastPlayed[titleId].map { inVoice($0) && place < $0.place } ?? false
    }

    /// Marked or unmarked by hand on a title's page: the ticks follow at once (the database is written meanwhile).
    mutating func set(_ watched: Bool, _ titleId: String, _ place: EpisodePlace, acting: String) {
        let mark = Mark(place: place, acting: acting)
        if watched {
            episodes[titleId, default: []].insert(mark)
        } else {
            episodes[titleId] = episodes[titleId]?.filter { $0.place != place || ($0.acting != acting && !$0.acting.isEmpty) }
            if episodes[titleId]?.isEmpty == true { episodes[titleId] = nil }
            if lastPlayed[titleId]?.place == place { lastPlayed[titleId] = nil }
        }
    }

    /// «(Дубляж)», «Дубляж » → «дубляж».
    static func voiceKey(_ name: String) -> String {
        name.trimmingCharacters(in: CharacterSet(charactersIn: "() ")).lowercased()
    }

    /// A title's voice-overs, by number: kept for «Новые серии».
    static func rememberNames(_ actings: [MovieVoiceActing]) {
        var names = Defaults[.actingNames]
        for acting in actings where !acting.translatorId.isEmpty && !acting.name.isEmpty {
            names[acting.translatorId] = acting.name
        }
        if names != Defaults[.actingNames] { Defaults[.actingNames] = names }
    }

    /// `titleIds`: only these titles (all, when nil).
    static func read(_ db: Database, titleIds: Set<String>? = nil) throws -> LocalWatched {
        var watched = LocalWatched()
        for row in try PlayerPosition.fetchAll(db) where row.position >= PlayerFeature.watchedMark {
            guard titleIds?.contains(row.id.id) ?? true,
                  let place = EpisodePlace(season: row.id.season, episode: row.id.episode)
            else { continue }
            watched.episodes[row.id.id, default: []].insert(Mark(place: place, acting: row.id.acting))
        }
        for row in try WatchHistory.fetchAll(db) {
            guard titleIds?.contains(row.id) ?? true, let place = EpisodePlace(season: row.season, episode: row.episode) else { continue }
            watched.lastPlayed[row.id] = Mark(place: place, acting: row.acting)
        }

        // The journal: everything watched here to its end, kept through a second viewing left partway and a title taken
        // off the lists.
        let viewings = try Viewing.where { !$0.isDeleted }.fetchAll(db).filter { titleIds?.contains($0.titleId) ?? true }
        watched.films = Set(viewings.filter { !$0.isSeries && $0.finished }.map(\.titleId))
        for (id, all) in Dictionary(grouping: viewings.filter(\.isSeries), by: \.titleId) {
            func mark(_ viewing: Viewing) -> Mark? {
                EpisodePlace(season: viewing.season, episode: viewing.episode).map { Mark(place: $0, acting: viewing.acting, voice: viewing.voice) }
            }
            let (own, site) = (all.filter { $0.source != .site }, all.filter { $0.source == .site })
            for mark in own.filter(\.finished).compactMap(mark) { watched.episodes[id, default: []].insert(mark) }
            let last = own.max { $0.endedAt < $1.endedAt }
            if watched.lastPlayed[id] == nil { watched.lastPlayed[id] = last.flatMap(mark) }

            // Watched elsewhere since: that counts too. A title never played here is left to the site's own marks.
            guard watched.knows(id) else { continue }
            for mark in site.compactMap(mark) { watched.episodes[id, default: []].insert(mark) }
            if let last, let newer = site.max(by: { $0.endedAt < $1.endedAt }), newer.endedAt > last.endedAt { watched.lastPlayed[id] = mark(newer) }
        }
        return watched
    }
}

/// Which voice-over a question about an episode is about.
enum WatchVoice: Equatable, Sendable {
    /// Any: a title's page and the player tick an episode whichever one it was seen in.
    case any
    /// By its number on the site.
    case acting(String)
    /// By its name, as «Новые серии» write it: «(Дубляж)».
    case name(String)
}

/// Where the site has you in a series, for the ticks of a title never played here. Only for one in your list there: for
/// any other the site's page picks an episode anyway (often the last), which isn't where you stopped.
struct SiteStop: Equatable, Sendable {
    let place: EpisodePlace
    /// Its voice-over, by number (a title's page) or by name (the site's list); nil when not known.
    var acting: String?
    var voice: String?

    /// The episode a title's page has picked, when the title is in your list on the site.
    init?(_ series: Series?, titleId: String?) {
        guard Defaults[.isLoggedIn], let series, let titleId, Defaults[.titleMarks][titleId] != nil,
              let place = EpisodePlace(season: series.season, episode: series.episode)
        else { return nil }
        self.init(place: place, acting: series.acting)
    }

    init(place: EpisodePlace, acting: String? = nil, voice: String? = nil) {
        self.place = place
        self.acting = acting
        self.voice = voice
    }

    /// Where the site's list has you in each series (not marked watched there), by number: «2 сезон 11 серия (Дубляж)».
    static func all(in list: [MovieWatchLater]) -> [String: SiteStop] {
        var stops: [String: SiteStop] = [:]
        for movie in list where !movie.watched {
            guard let id = movie.watchLaterId.id, let place = movie.place else { continue }
            let voice = movie.watchingInfo.firstMatch(of: #/\(([^)]+)\)/#).map { String($0.1) }
            stops[id] = SiteStop(place: place, voice: voice)
        }
        return stops
    }

    func isIn(_ asked: WatchVoice) -> Bool {
        switch asked {
        case .any: true
        case let .acting(number): acting.map { $0 == number } ?? true
        case let .name(name): voice.map { LocalWatched.voiceKey($0) == LocalWatched.voiceKey(name) } ?? true
        }
    }
}
