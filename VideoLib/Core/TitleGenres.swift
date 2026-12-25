import Defaults
import Dependencies
import Foundation

extension Defaults.Keys {
    /// For «Итоги»: the genres of what was watched, by the title's number. The journal doesn't keep them. Empty: the
    /// site names none.
    static let titleGenres = Key<[String: [String]]>("title_genres", default: [:])
    /// The original names of the titles whose pages were seen, by number: MyShows knows them by those (see `SameViewing`).
    static let originalNames = Key<[String: String]>("original_names", default: [:])
}

/// Asks the site for the genres «Итоги» lacks: the card it shows over a poster, which leaves no trace in the account's
/// history. Each title once, a page at a time.
@MainActor
enum TitleGenres {
    /// In one go; the rest when the section is opened again.
    private static let most = 10

    static func load(_ ids: [String]) async {
        @Dependency(\.movieDetailsRepository) var movieDetailsRepository
        var asked = 0
        for id in ids where Defaults[.titleGenres][id] == nil {
            if let known = QuickInfoCache.shared[id] {
                Defaults[.titleGenres][id] = genres(known)
                continue
            }
            guard asked < most, Defaults[.isLoggedIn], SiteAddress.isConfigured, !Connectivity.shared.isOffline else { return }
            // The import asks at a pace of its own, and nothing else quietly beside it.
            guard !Task.isCancelled, !ImportSync.shared.isRunning else { return }
            asked += 1
            // The site doesn't answer: another time.
            guard let info = try? await ImportPacer.$current.withValue(ImportPacer(.quiet), operation: { try await movieDetailsRepository.getQuickInfo(id: id) }) else { return }
            QuickInfoCache.shared.save(info, for: id)
            Defaults[.titleGenres][id] = genres(info)
        }
    }

    private static func genres(_ info: QuickInfo) -> [String] {
        info.rows.first { $0.label.hasPrefix("Жанр") }?.values ?? []
    }
}
