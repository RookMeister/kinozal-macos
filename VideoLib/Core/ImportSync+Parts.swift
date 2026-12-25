import Defaults
import Foundation
import SQLiteData

extension Defaults.Keys {
    /// By `ImportPart.id`.
    static let importParts = Key<[String: ImportPart]>("import_parts", default: [:])
    /// By the imported title's id: the cards the site has for its seasons, as the check came across them.
    static let importSeasonCards = Key<[String: [SeasonCard]]>("import_season_cards", default: [:])
}

extension ImportPart: Defaults.Serializable {}
extension SeasonCard: Defaults.Serializable {}

extension ImportedEpisode {
    /// By the site's numbers of this part, from the file's.
    fileprivate mutating func number(_ part: ImportPart) { (season, episode) = part.onSite(season, episode) }
    fileprivate mutating func unnumber(_ part: ImportPart) { (season, episode) = inFile(part) }

    /// As the file numbers it.
    func inFile(_ part: ImportPart?) -> (season: String, episode: String) {
        guard let part else { return (season, episode) }
        guard part.run != nil else { return part.inFile(season, episode) }
        return ImportPart.origin(id, part.parent) ?? (season, episode)
    }
}

extension ImportSync {
    /// Whether what's left of the series has to be asked about anew.
    private nonisolated static func isStale(_ sync: String) -> Bool {
        [State.add, .agreed, .behind, .chosen, .noEpisode].map(\.rawValue).contains(sync)
    }

    nonisolated static func last(_ lines: [ImportedEpisode]) -> EpisodePlace? { ImportSyncRule.last(lines.map { ($0.season, $0.episode) }) }

    /// «Связать по частям…»: each becomes a title of its own and is asked about. Nothing goes to the site.
    func split(_ pairs: [(part: ImportPart, link: ImportLink)], account: String?) async {
        guard !pairs.isEmpty, Defaults[.historyAccount] == account else { return }
        let parents = Set(pairs.map(\.part.parent))
        guard await writeDown(parents, account) else { return }
        // First: the check may be running, and has to know at once what these are.
        let (parts, links, added) = (Defaults[.importParts], Defaults[.importLinks], Defaults[.addedImports])
        for (part, link) in pairs {
            Defaults[.importParts][part.id] = part
            Defaults[.importLinks][part.id] = link
            // It was in «История» as a part of the whole, and stays there.
            if let until = added[part.parent] { Defaults[.addedImports][part.id] = until }
        }
        let done = await rewrite(account) { db in
            var made: Set<String> = []
            var moved: [String: String] = [:]
            for parent in try ImportedTitle.fetchAll(db) where parents.contains(parent.id) {
                var rest = try ImportedEpisode.where { $0.title.eq(parent.id) }.fetchAll(db)
                // The single ones first: they aren't their season's any longer.
                for (part, link) in pairs.filter({ $0.part.parent == parent.id }).sorted(by: { $0.part.isFilm && !$1.part.isFilm }) {
                    let own = rest.filter { part.takes($0.id, $0.season) }
                    guard let first = own.first else { continue }
                    let ids = Set(own.map(\.id))
                    rest.removeAll { ids.contains($0.id) }
                    try ImportedTitle.upsert { ImportedTitle.Draft(ImportedTitle(
                        id: part.id, isSeries: !part.isFilm, name: part.name, status: parent.status, rating: part.isFilm ? first.rating : parent.rating,
                        minutes: part.minutes ?? parent.minutes, left: nil, day: part.isFilm ? first.day : "", titleId: link.titleId, path: link.path, poster: link.poster,
                        sync: "", sitePlace: "", keptPlace: ""
                    )) }.execute(db)
                    for var line in own {
                        let old = HistoryEdit.key(parent.key, line.itemKey)
                        line.title = part.id
                        line.number(part)
                        moved[old] = HistoryEdit.key(link.titleId, part.isFilm ? Viewing.itemKey(nil, nil) : line.itemKey)
                        try ImportedEpisode.upsert { ImportedEpisode.Draft(line) }.execute(db)
                    }
                    made.insert(part.id)
                }
                var parent = parent
                if Self.isStale(parent.sync) {
                    (parent.sync, parent.sitePlace) = ("", "")
                    try ImportedTitle.upsert { ImportedTitle.Draft(parent) }.execute(db)
                }
            }
            return (made: made, moved: moved)
        }
        guard let done else {
            (Defaults[.importParts], Defaults[.importLinks], Defaults[.addedImports]) = (parts, links, added)
            return fail()
        }
        Self.moveEdits(done.moved)
        askFirst(done.made.union(parents))
    }

    /// «Убрать связь» of a part that isn't added: its episodes are the series' again.
    func join(_ id: String, account: String?) async {
        guard let part = Defaults[.importParts][id], Defaults[.addedImports][id] == nil, Defaults[.historyAccount] == account, await writeDown([part.parent], account) else { return }
        let season = part.isFilm ? Defaults[.importParts][ImportPart(parent: part.parent, season: part.season, line: nil, name: "").id] : nil
        let done = await rewrite(account) { db in
            guard var parent = try ImportedTitle.where({ $0.id.eq(part.parent) }).fetchOne(db) else { throw CancellationError() }
            // An episode goes back to its season, which may be a part itself.
            let home = try season.flatMap { season in try ImportedTitle.where { $0.id.eq(season.id) }.fetchOne(db) == nil ? nil : season }
            for var line in try ImportedEpisode.where({ $0.title.eq(id) }).fetchAll(db) {
                line.unnumber(part)
                line.title = home?.id ?? part.parent
                if let home { line.number(home) }
                try ImportedEpisode.upsert { ImportedEpisode.Draft(line) }.execute(db)
            }
            try ImportedTitle.where { $0.id.eq(id) }.delete().execute(db)
            // What was sent stays sent.
            if parent.sync != State.sent.rawValue { (parent.sync, parent.sitePlace) = ("", "") }
            try ImportedTitle.upsert { ImportedTitle.Draft(parent) }.execute(db)
            return Set([part.parent])
        }
        guard let done else { return fail() }
        Defaults[.importParts][id] = nil
        Defaults[.importLinks][id] = nil
        askFirst(done)
    }

    /// The series with all its seasons again, also those linked and added: to be linked anew. What was in «История» stays
    /// up to the same day.
    func gather(_ parent: String, account: String?) async -> Bool {
        let own = Defaults[.importParts].values.filter { $0.parent == parent && !$0.isFilm }
        guard !own.isEmpty else { return true }
        guard Defaults[.historyAccount] == account, await writeDown(Set(own.map(\.id) + [parent]), account) else { return false }
        let done = await rewrite(account) { db in
            guard var whole = try ImportedTitle.where({ $0.id.eq(parent) }).fetchOne(db) else { throw CancellationError() }
            var moved: [String: String] = [:]
            for part in own {
                guard let title = try ImportedTitle.where({ $0.id.eq(part.id) }).fetchOne(db) else { continue }
                for var line in try ImportedEpisode.where({ $0.title.eq(part.id) }).fetchAll(db) {
                    let old = HistoryEdit.key(title.key, line.itemKey)
                    line.unnumber(part)
                    line.title = parent
                    moved[old] = HistoryEdit.key(whole.key, line.itemKey)
                    try ImportedEpisode.upsert { ImportedEpisode.Draft(line) }.execute(db)
                }
                try ImportedTitle.where { $0.id.eq(part.id) }.delete().execute(db)
            }
            (whole.sync, whole.sitePlace, whole.keptPlace) = ("", "", "")
            try ImportedTitle.upsert { ImportedTitle.Draft(whole) }.execute(db)
            return moved
        }
        guard let done else { return false }
        Self.moveEdits(done)
        if let until = (own.map(\.id) + [parent]).compactMap({ Defaults[.addedImports][$0] }).max() { Defaults[.addedImports][parent] = until }
        for part in own { (Defaults[.importParts][part.id], Defaults[.importLinks][part.id], Defaults[.addedImports][part.id]) = (nil, nil, nil) }
        return true
    }

    /// The lines of a series with those of its linked seasons, as the file has them.
    nonisolated static func whole(_ parent: String, _ lines: [ImportedEpisode], _ parts: [String: ImportPart]) -> [ImportedEpisode] {
        lines.compactMap { line in
            if line.title == parent { return line }
            guard let part = parts[line.title], part.parent == parent, !part.isFilm else { return nil }
            var line = line
            line.unnumber(part)
            line.title = parent
            return line
        }
    }

    /// How far the linking of a series by its seasons is.
    struct Progress: Sendable {
        var all: Set<String> = []
        var linked: Set<String> = []
        var added: Set<String> = []

        var text: String { "Связано сезонов: \(linked.count) из \(all.count), добавлено: \(added.count)" }
    }

    /// By the series' id, of those that have seasons linked apart.
    nonisolated static func progress(_ lines: [ImportedEpisode], _ parts: [String: ImportPart], added: Set<String>) -> [String: Progress] {
        let parents = Set(parts.values.filter { !$0.isFilm }.map(\.parent))
        var progress: [String: Progress] = [:]
        for line in lines where !line.episode.isEmpty {
            let part = parts[line.title]
            let parent = part?.parent ?? line.title
            guard parents.contains(parent), part?.isFilm != true else { continue }
            let season = line.inFile(part).season
            progress[parent, default: Progress()].all.insert(season)
            guard part != nil else { continue }
            progress[parent]?.linked.insert(season)
            if added.contains(line.title) { progress[parent]?.added.insert(season) }
        }
        return progress.filter { $0.value.all.count > 1 && !$0.value.linked.isEmpty }
    }

    /// «Указать серию…» of a part: all of its episodes are numbered from there.
    func number(_ id: String, last: EpisodePlace, as place: EpisodePlace, account: String?) async {
        guard let part = Defaults[.importParts][id], Defaults[.historyAccount] == account else { return }
        guard await renumber(part, as: part.numbered(last, as: place), account: account, isAsked: true) else { return fail() }
        askFirst([id])
    }

    /// «Изменить связь…» of a part: another page, numbered anew.
    func relink(_ id: String, name: String, minutes: Double?, _ season: SeasonPick?, _ link: ImportLink, account: String?) async {
        guard let old = Defaults[.importParts][id], Defaults[.historyAccount] == account else { return }
        let new = ImportPart(parent: old.parent, season: old.season, line: old.line, name: name, minutes: minutes, toSeason: season?.toSeason, shift: season?.shift ?? 0)
        guard await renumber(old, as: new, account: account) else { return fail() }
        await self.link(id, link, account: account)
    }

    /// What was changed in «История» by hand stays so under the new page and number.
    /// `isSamePage`: only the numbers change, and an old number may be another episode's new one.
    private nonisolated static func moveEdits(_ moved: [String: String], isSamePage: Bool = false) {
        let edits = Defaults[.historyEdits]
        let own = moved.compactMap { old, new in edits[old].map { (new, $0) } }
        guard !own.isEmpty else { return }
        let rest = isSamePage ? edits.filter { moved[$0.key] == nil } : edits
        Defaults[.historyEdits] = rest.merging(own) { old, _ in old }
    }

    /// `isAsked`: to be asked about once more.
    func renumber(_ old: ImportPart, as new: ImportPart, account: String?, isAsked: Bool = false) async -> Bool {
        let done = await rewrite(account) { db in
            guard var title = try ImportedTitle.where({ $0.id.eq(old.id) }).fetchOne(db) else { throw CancellationError() }
            var moved: [String: String] = [:]
            for var line in try ImportedEpisode.where({ $0.title.eq(old.id) }).fetchAll(db) {
                let before = HistoryEdit.key(title.key, line.itemKey)
                line.unnumber(old)
                line.number(new)
                if title.isSeries { moved[before] = HistoryEdit.key(title.key, line.itemKey) }
                try ImportedEpisode.upsert { ImportedEpisode.Draft(line) }.execute(db)
            }
            (title.name, title.minutes) = (new.name, new.minutes ?? title.minutes)
            if isAsked { (title.sync, title.sitePlace) = ("", "") }
            try ImportedTitle.upsert { ImportedTitle.Draft(title) }.execute(db)
            return moved
        }
        if let done, new.toSeason != nil { Self.moveEdits(done, isSamePage: true) }
        if done != nil { Defaults[.importParts][old.id] = new }
        return done != nil
    }

    /// The seasons as the file has them, those with numbered episodes.
    nonisolated static func seasons(_ lines: [ImportedEpisode], part: ImportPart? = nil) -> [SeasonPick.Season] {
        let places = lines.compactMap { line -> (String, Int)? in
            let own = line.inFile(part)
            return Int(own.episode).map { (own.season, $0) }
        }
        return Dictionary(grouping: places, by: \.0).map { .init(season: $0.key, episodes: $0.value.map(\.1).sorted()) }.sorted { (Int($0.season) ?? 0) < (Int($1.season) ?? 0) }
    }

    /// What other titles of the file are on a page already: «Имя» and its episodes there.
    nonisolated static func taken(_ page: String, except ids: Set<String>, _ titles: [ImportedTitle], _ lines: [ImportedEpisode]) -> [(name: String, places: Set<EpisodePlace>)] {
        guard !page.isEmpty else { return [] }
        return titles.filter { $0.titleId == page && !ids.contains($0.id) && $0.isSeries }.map { title in
            (title.name, Set(lines.lazy.filter { $0.title == title.id }.compactMap { EpisodePlace(season: $0.season, episode: $0.episode) }))
        }.filter { !$0.1.isEmpty }
    }

    /// What the check found for the seasons of these.
    nonisolated static func pairs(_ title: ImportedTitle, _ lines: [ImportedEpisode], _ cards: [SeasonCard]) -> [(part: ImportPart, link: ImportLink)] {
        guard title.isSeries, !cards.isEmpty else { return [] }
        let seasons = Set(lines.filter { !$0.episode.isEmpty }.map(\.season)).sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }
        return SeasonCard.pairs(seasons, cards).map { season, card in
            (ImportPart(parent: title.id, season: season, line: nil, name: card.name), ImportLink(titleId: card.titleId, path: card.path, poster: card.poster))
        }
    }
}
