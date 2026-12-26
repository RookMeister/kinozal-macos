import Defaults
import Foundation

extension Defaults.Keys {
    /// For «Итоги»: the genres of what was watched, by the title's number. The journal doesn't keep them. Empty: the
    /// site names none.
    static let titleGenres = Key<[String: [String]]>("title_genres", default: [:])
    /// The original names of the titles whose pages were seen, by number: «История» finds them by those too.
    static let originalNames = Key<[String: String]>("original_names", default: [:])
}

/// The genres «Итоги» goes by: of the pages opened and the cards shown over posters. The site isn't asked for the rest.
enum TitleGenres {
    static func save(_ genres: [String], of id: String) {
        if !genres.isEmpty, Defaults[.titleGenres][id] != genres { Defaults[.titleGenres][id] = genres }
    }

    static func genres(_ info: QuickInfo) -> [String] { info.rows.first { $0.label.hasPrefix("Жанр") }?.values ?? [] }

    /// What the cards kept from before tell.
    @MainActor
    static func recall(_ ids: [String]) {
        for id in ids where Defaults[.titleGenres][id] == nil {
            if let info = QuickInfoCache.shared[id] { save(genres(info), of: id) }
        }
    }
}
