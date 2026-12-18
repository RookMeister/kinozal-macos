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
    }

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

    /// Watched here in any voice-over: a title's page and the player tick an episode whichever one it was seen in.
    func isWatched(_ titleId: String?, _ place: EpisodePlace?) -> Bool {
        guard let titleId, let place else { return false }
        if episodes[titleId]?.contains(where: { $0.place == place }) == true { return true }
        return lastPlayed[titleId].map { place < $0.place } ?? false
    }

    /// Watched here in this voice-over (its name, as «Новые серии» write it: «(Дубляж)»). Where this Mac doesn't know
    /// the names of the voice-overs it played the title in (played before they were kept), in any.
    func isWatched(_ titleId: String?, _ place: EpisodePlace?, voice: String, names: [String: String]) -> Bool {
        guard let titleId, let place else { return false }
        let marks = (episodes[titleId] ?? []).union(lastPlayed[titleId].map { [$0] } ?? [])
        guard marks.contains(where: { names[$0.acting] != nil }) else { return isWatched(titleId, place) }
        let voice = Self.voiceKey(voice)
        let inVoice = { (mark: Mark) in names[mark.acting].map(Self.voiceKey) == voice }
        if episodes[titleId]?.contains(where: { $0.place == place && inVoice($0) }) == true { return true }
        return lastPlayed[titleId].map { inVoice($0) && place < $0.place } ?? false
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
        return watched
    }
}
