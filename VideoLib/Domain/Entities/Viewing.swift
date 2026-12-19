import Foundation
import SQLiteData

/// One viewing of a film or an episode: what, in which voice-over, from when to when and how far. The journal
/// keeps every one of them; «История» shows each film and episode once.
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

extension Viewing {
    var isSeries: Bool { !episode.isEmpty }

    /// Each film and episode once: when it was last watched to the end, else last left. In order, the latest first.
    static func oncePerItem(_ viewings: [Viewing]) -> [Viewing] {
        Dictionary(grouping: viewings) { [$0.titleId, $0.season, $0.episode] }
            .values
            .compactMap { same in
                (same.contains(where: \.finished) ? same.filter(\.finished) : same).max { $0.endedAt < $1.endedAt }
            }
            .sorted { ($0.endedAt, $0.id) > ($1.endedAt, $1.id) }
    }

    var end: Date { Date(timeIntervalSince1970: endedAt) }
    var start: Date? { startedAt.map { Date(timeIntervalSince1970: $0) } }
    var movie: MovieSimple { MovieSimple(movieId: path, name: name, poster: poster) }

    /// «2 сезон, 5 серия · Дубляж».
    var detail: String {
        func numbered(_ name: String, _ word: String) -> String { name.first?.isNumber == true ? "\(name) \(word)" : name }
        let place = isSeries ? "\(numbered(season, "сезон")), \(numbered(episode, "серия"))" : nil
        return [place, voice.trimmingCharacters(in: CharacterSet(charactersIn: "() "))].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
