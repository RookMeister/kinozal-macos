import Foundation
import SQLiteData

/// A viewing from a file of another service, taken once into «История»: what and on which day. It's apart from the journal
/// (`Viewing`), so nothing else goes by it: no ticks, no place to go on from, nothing for the site or MyShows.
@Table("past_viewings")
struct PastViewing: Identifiable, Hashable, Sendable, Codable {
    /// Which line stands for a film or an episode that the site's list has too.
    enum Standing: String, Codable, Sendable, QueryBindable {
        /// The site's.
        case under
        /// This one: the site only has the day it was told.
        case over
        /// Only in «Итоги»: there's no page to show it with.
        case recap
        /// It's no viewing, it tells the length of the site's one.
        case length
    }

    let id: String
    /// The title's number on the site, or a name of its own when it isn't known there.
    let titleId: String
    /// Empty when the title has no page.
    var path: String
    var name: String
    /// What the file calls it; it's found by this too.
    var fileName: String
    var poster: String
    let isSeries: Bool
    /// Empty for a film.
    let season: String
    /// Empty for a film, and for a special without a number.
    let episode: String
    /// The episode's own name.
    var caption: String
    /// Noon of the day, since 1970: the time isn't known.
    var endedAt: Double
    /// The day is that of the last episode on the site.
    var isSiteDay: Bool
    /// The length; 0 when not known.
    var minutes: Double
    var standing: Standing
}

extension PastViewing {
    var itemKey: String { isSeries && episode.isEmpty ? "\(season)|·\(id)" : Viewing.itemKey(season, episode) }
    var key: String { HistoryEdit.key(titleId, itemKey) }
    var end: Date { Date(timeIntervalSince1970: endedAt) }
    var movie: MovieSimple? { path.isEmpty ? nil : MovieSimple(movieId: path, name: name, poster: poster) }

    /// «2 сезон, 5 серия · Name».
    private var detail: String {
        guard isSeries else { return "" }
        let place = episode.isEmpty ? "\(season) сезон, спецвыпуск" : "\(season) сезон, \(episode) серия"
        return caption.isEmpty ? place : "\(place) · \(caption)"
    }

    var line: HistoryLine {
        HistoryLine(
            id: "file|\(id)", titleId: titleId, item: itemKey, season: season, episode: episode, caption: caption, name: name, detail: detail,
            facts: isSiteDay ? "Из файла, день последней серии с сайта" : "Из файла, время неизвестно", poster: poster, movie: movie, isSeries: isSeries, end: end
        )
    }

    func save(_ db: Database) throws { try PastViewing.upsert { PastViewing.Draft(self) }.execute(db) }
}
