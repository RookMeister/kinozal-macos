import Foundation
import SQLiteData

/// One viewing of a film or an episode: what, in which voice-over, from when to when and how far. The journal
/// keeps every one of them; «История» shows each film and episode once. Where each was left and what was played last
/// come from it too (see `place`, `WatchHistory`).
@Table("viewings")
struct Viewing: Identifiable, Hashable, Sendable, Codable {
    enum Source: String, Codable, Sendable, QueryBindable {
        /// Watched in the app's player.
        case player
        /// «Отметить просмотренным».
        case manual
        /// From the site's list: watched elsewhere, or before the journal. Only the day is known.
        case site
        /// From what this Mac kept before the journal: the time it was last played.
        case mac
        /// Only where it was left: from before the journal (with no name, and `endedAt` 0 when the time isn't known), or
        /// after a mere look. Not in «История» or the library.
        case place
    }

    let id: String
    /// The title's number on the site, and its page's path there.
    let titleId: String
    var path: String
    var name: String
    var poster: String
    var acting: String
    var voice: String
    /// Empty for a film.
    let season: String
    let episode: String
    /// Seconds since 1970; nil when only the end is known.
    var startedAt: Double?
    var endedAt: Double
    /// Seconds in and the length; 0 when not known.
    var position: Double
    var duration: Double
    var finished: Bool
    var source: Source
    /// Its mark was taken off: hidden, and kept so the site's list doesn't bring it back.
    var isDeleted: Bool
}

extension Viewing: HistoryItem {
    var isSeries: Bool { !episode.isEmpty }
    /// Opened only for a moment (see `ViewingRule.Step.glance`): where it was left is kept, but it isn't watched.
    var isLook: Bool { source == .place && !finished && position < ViewingRule.least }
    /// Not a viewing: it only says that this episode's tick was taken off by hand (see `ViewingLog.mark`). Deleted, so
    /// nothing shows or counts it.
    var isUntick: Bool { isDeleted && source == .manual && !finished && isSeries }
    var itemKey: String { Self.itemKey(season, episode) }

    static func itemKey(_ season: String?, _ episode: String?) -> String { "\(season ?? "")|\(episode ?? "")" }

    /// Where to go on from (see `ViewingRule.place`).
    var place: Double? { ViewingRule.place(position: position, duration: duration, finished: finished) }

    /// Says where its title was left here: not from the site, and not before the title's places were forgotten.
    func isPlayed(_ forgotten: [String: Double]) -> Bool {
        !isDeleted && source != .site && (source == .place && endedAt == 0 ? forgotten[titleId] == nil : endedAt > forgotten[titleId] ?? 0)
    }

    /// The last of each film and episode in this voice-over, by `itemKey`: each voice-over has its own places.
    static func latest(_ viewings: [Viewing], acting: String) -> [String: Viewing] {
        Dictionary(viewings.filter { $0.acting == acting }.map { ($0.itemKey, $0) }) { $0.endedAt >= $1.endedAt ? $0 : $1 }
    }

    /// Each film and episode once: when it was last watched to the end, else last left. In order, the latest first.
    static func oncePerItem(_ viewings: [Viewing]) -> [Viewing] {
        Dictionary(grouping: viewings.filter { $0.source != .place }) { [$0.titleId, $0.season, $0.episode] }
            .values
            .compactMap { same in
                (same.contains(where: \.finished) ? same.filter(\.finished) : same).max { $0.endedAt < $1.endedAt }
            }
            .sorted { ($0.endedAt, $0.id) > ($1.endedAt, $1.id) }
    }

    var end: Date { Date(timeIntervalSince1970: endedAt) }
    var movie: MovieSimple { MovieSimple(movieId: path, name: name, poster: poster) }

    /// «2 сезон, 5 серия · Дубляж».
    var detail: String {
        func numbered(_ name: String, _ word: String) -> String { name.first?.isNumber == true ? "\(name) \(word)" : name }
        let place = isSeries ? "\(numbered(season, "сезон")), \(numbered(episode, "серия"))" : nil
        return [place, voice.withoutBrackets].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
