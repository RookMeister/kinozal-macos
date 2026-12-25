import Defaults
import Dependencies
import Foundation
import SQLiteData

/// A series or a film from a file of MyShows. Apart from the journal: where things were left, the ticks and the library
/// know nothing of it.
@Table("imported_titles")
struct ImportedTitle: Identifiable, Hashable, Sendable {
    /// `MyShowsFile.Title.key`.
    let id: String
    var isSeries: Bool
    var name: String
    var status: String
    var rating: Double?
    var minutes: Double
    var left: Int?
    /// When the film was watched, «2026-12-25»; empty when it wasn't, and for a series.
    var day: String
    /// The title on the site, once it's found there: its number, page and poster.
    var titleId: String
    var path: String
    var poster: String
    /// How it went with the site (see `ImportSync.State`).
    var sync: String
    /// Where the site has you in a series it's behind in, and the place «Оставить как есть» was said of: «3|1» or empty.
    var sitePlace: String
    var keptPlace: String
}

@Table("imported_episodes")
struct ImportedEpisode: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var season: String
    /// Empty for a special without a number.
    var episode: String
    var name: String
    var day: String
    var rating: Double?
}

extension ImportedTitle {
    /// What «Итоги» and «История» know it by: with its number on the site, the journal's viewings are of the same title.
    var key: String { titleId.isEmpty ? "import|\(id)" : titleId }
    var movie: MovieSimple? { path.isEmpty ? nil : MovieSimple(movieId: path, name: name, poster: poster) }
}

extension ImportedEpisode {
    var itemKey: String { episode.isEmpty ? "\(season)|·\(id)" : Viewing.itemKey(season, episode) }
}

enum ImportedHistory {
    private static var database: any DatabaseWriter {
        @Dependency(\.defaultDatabase) var database
        return database
    }

    /// Adds what isn't there and brings the rest up to date. How many viewings were added.
    static func add(_ file: MyShowsFile, to account: String?) async throws -> Int {
        // What was said by hand of an earlier file goes for this one too.
        let (links, parts) = (Defaults[.importLinks], Defaults[.importParts])
        let file = {
            var file = file
            file.split(Array(parts.values))
            return file
        }()
        let (added, sent) = try await database.write { db in
            // Signed in to another account while the file was being read.
            guard try SiteAccount.active(db) == account else { throw CancellationError() }
            let titles = Dictionary(uniqueKeysWithValues: try ImportedTitle.fetchAll(db).map { ($0.id, $0) })
            let episodes = Dictionary(uniqueKeysWithValues: try ImportedEpisode.fetchAll(db).map { ($0.id, $0) })
            let sent = sentBefore(Array(titles.values), Array(episodes.values))
            var added = 0
            // Watched further than before: they're for the site again.
            let furthest = Dictionary(grouping: episodes.values, by: \.title).compactMapValues { ImportSyncRule.last($0.map { ($0.season, $0.episode) }) }
            var renewed: Set<String> = []
            for (title, lines) in Dictionary(grouping: file.episodes, by: \.titleKey) {
                guard let last = ImportSyncRule.last(lines.map { ($0.season, $0.episode) }) else { continue }
                if furthest[title].map({ $0 < last }) ?? true { renewed.insert(title) }
            }
            for line in file.episodes {
                let new = ImportedEpisode(id: line.key, title: line.titleKey, season: line.season, episode: line.episode, name: line.name, day: line.day, rating: line.rating)
                let old = episodes[line.key]
                if old == nil { added += 1 }
                if old != new { try ImportedEpisode.upsert { ImportedEpisode.Draft(new) }.execute(db) }
            }
            for title in file.titles {
                let old = titles[title.key]
                if !title.day.isEmpty, old?.day.isEmpty ?? true {
                    // An episode that's a film on the site is counted among the episodes above.
                    if parts[title.key] == nil { added += 1 }
                    renewed.insert(title.key)
                }
                let link = old == nil ? links[title.key] : nil
                let new = ImportedTitle(
                    id: title.key, isSeries: title.isSeries, name: title.name, status: title.status, rating: title.rating, minutes: title.minutes,
                    left: title.left, day: title.day, titleId: old?.titleId ?? link?.titleId ?? "", path: old?.path ?? link?.path ?? "", poster: old?.poster ?? link?.poster ?? "",
                    sync: renewed.contains(title.key) ? "" : old?.sync ?? "", sitePlace: old?.sitePlace ?? "", keptPlace: old?.keptPlace ?? ""
                )
                if old != new { try ImportedTitle.upsert { ImportedTitle.Draft(new) }.execute(db) }
            }
            return (added, sent)
        }
        if SiteAccount.isCurrent(account) { Defaults[.addedImports].merge(sent) { old, _ in old } }
        return added
    }

    /// The last day of each, «2026-12-25».
    static func lastDays(_ titles: [ImportedTitle], _ episodes: [ImportedEpisode]) -> [String: String] {
        let own = Dictionary(episodes.map { ($0.title, $0.day) }, uniquingKeysWith: max)
        return Dictionary(uniqueKeysWithValues: titles.map { ($0.id, $0.isSeries ? own[$0.id] ?? "" : $0.day) })
    }

    /// Sent by an earlier build, which kept no list of the added: that has to be written down before their state changes.
    static func sentBefore(_ titles: [ImportedTitle], _ episodes: [ImportedEpisode]) -> [String: String] {
        lastDays(titles.filter { $0.sync == ImportSync.State.sent.rawValue }, episodes)
    }

    static func addedCount(_ titles: [ImportedTitle]) -> Int {
        let added = Defaults[.addedImports]
        return titles.count { added[$0.id] != nil || $0.sync == ImportSync.State.sent.rawValue }
    }

    static func removeAll(of account: String?) async throws {
        try await database.write { db in
            guard try SiteAccount.active(db) == account else { throw CancellationError() }
            try clear(db)
        }
    }

    /// Not what's only planned.
    static func isWatched(_ title: ImportedTitle) -> Bool { title.status != MyShowsFile.planned && (title.isSeries || !title.day.isEmpty) }

    /// What the site can be asked about and told of: a series needs an episode with a number.
    static func forSite(_ titles: [ImportedTitle], _ episodes: [ImportedEpisode]) -> [ImportedTitle] {
        let withEpisodes = Set(episodes.lazy.filter { !$0.episode.isEmpty }.map(\.title))
        return titles.filter { isWatched($0) && (!$0.isSeries || withEpisodes.contains($0.id)) }
    }

    static func hasWaiting() async throws -> Bool {
        let (titles, episodes) = try await database.read { db in (try ImportedTitle.fetchAll(db), try ImportedEpisode.fetchAll(db)) }
        return forSite(titles, episodes).contains { $0.sync.isEmpty }
    }

    /// How the sending of these ended, by the title's id.
    static func outcomes(_ titles: [ImportedTitle], added: Set<String> = []) -> [String: (outcome: SentImport.Outcome, reason: String?)] {
        let records = Defaults[.sentImports]
        let queued = Set(Defaults[.waitingSiteMarks].map(\.acting.voiceId))
        let ticks = Defaults[.waitingTicks]
        var outcomes: [String: (outcome: SentImport.Outcome, reason: String?)] = [:]
        for title in titles {
            guard let state = ImportSync.State(rawValue: title.sync) else { continue }
            let isTickQueued = !title.isSeries && ticks[title.titleId] == true
            outcomes[title.id] = SentImport.outcome(state, record: records[title.id], isQueued: queued.contains(title.titleId), isTickQueued: isTickQueued, isAdded: added.contains(title.id))
        }
        return outcomes
    }

    static func sentCount(_ titles: [ImportedTitle]) -> Int { outcomes(titles).values.count { $0.outcome == .sent } }

    /// What the site answered about, to choose from. `viewings`: what the journal shows, by its keys.
    static func choice(_ titles: [ImportedTitle], _ episodes: [ImportedEpisode], here: Set<String>) -> ImportChoice {
        let own = Dictionary(grouping: episodes, by: \.title)
        func text(_ place: EpisodePlace?) -> String? { place.map { "\($0.season) сезон, \($0.episode) серия" } }
        let (untils, days) = (Defaults[.addedImports], lastDays(titles, episodes))
        let added = Set(titles.filter { SentImport.isAdded(day: days[$0.id] ?? "", until: untils[$0.id], state: ImportSync.State(rawValue: $0.sync)) }.map(\.id))
        let (outcomes, records) = (outcomes(titles, added: added), Defaults[.sentImports])
        let onSite = Set(Defaults[.siteList].compactMap(\.watchLaterId.id))
        // The card of one season.
        let marked = Set(Defaults[.siteList].filter { SeasonCard.read($0.name).isMarked }.compactMap(\.watchLaterId.id))
        let (parts, cards) = (Defaults[.importParts], Defaults[.importSeasonCards])
        let names = Dictionary(titles.map { ($0.id, $0.name) }) { first, _ in first }
        let (links, onPages, lookalikes) = (Defaults[.importLinks], Defaults[.siteSeasons], Defaults[.importLookalikes])
        let voices = Defaults[.siteVoices]
        func sentence(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }
        var picked: Set<String> = []
        let progress = ImportSync.progress(episodes, parts, added: added)
        // A series of the file that the site may have as a season of another.
        let found = titles.filter { $0.isSeries && !$0.path.isEmpty && ImportSync.State(rawValue: $0.sync) != .noEpisode }.map { (id: $0.id, name: names[parts[$0.id]?.parent ?? ""] ?? $0.name) }
        let items = forSite(titles, episodes).compactMap { title -> ImportChoice.Item? in
            guard let state = ImportSync.State(rawValue: title.sync), let answer = ImportChoice.Section(state, lacks: 1) else { return nil }
            let lines = own[title.id] ?? []
            // What «История» lacks of it.
            let total = title.isSeries ? lines.count : 1
            func isHere(_ item: String, _ day: String) -> Bool {
                here.contains("\(title.titleId)|\(item)") || SentImport.isAdded(day: day, until: untils[title.id], state: state)
            }
            let lacks = title.isSeries ? lines.count { !isHere($0.itemKey, $0.day) } : isHere(Viewing.itemKey(nil, nil), title.day) ? 0 : 1
            // The site's list has come since, with it.
            let isThere = answer == .add && !title.isSeries && onSite.contains(title.titleId)
            guard let section = ImportChoice.Section(isThere ? .left : state, lacks: lacks, isAdded: added.contains(title.id), isKept: !title.keptPlace.isEmpty) else { return nil }
            if section.isOffered, state.isPicked { picked.insert(title.id) }
            let last = title.isSeries ? ImportSyncRule.last(lines.map { ($0.season, $0.episode) }) : nil
            let day = days[title.id] ?? ""
            let site = text(ImportSync.place(title.sitePlace))
            let detail: String = switch section {
            case .add: [text(last), MyShowsFile.date(day).map { ReleaseDay.full($0) }, lacks == 0 ? "в КиноЗале уже есть" : nil].compactMap { $0 }.joined(separator: " · ")
            case .behind: "На сайте: \(site ?? "неизвестно") · в MyShows: \(text(last) ?? "неизвестно")" + (lacks == 0 ? " · в КиноЗале уже есть" : "")
            // By name, which it is that the site lacks.
            case .skipped where state == .noEpisode:
                {
                    let (page, wanted) = (onPages[title.titleId], text(links[title.id]?.last(last) ?? last) ?? "неизвестная")
                    if page?.isWhole == true || title.path.isEmpty { return "Не совпали серии: нужна \(wanted)" + (page.map { ", на сайте только \($0.summary)" } ?? ", на сайте её нет") }
                    return sentence(ImportSyncRule.lacking(seen: voices[title.titleId]?.seen ?? 1, isWhole: false)) + ": нужна \(wanted)" + (page.map { ", там \($0.summary)" } ?? "")
                }()
            case .skipped where state == .unsure && lookalikes[title.id]?.isEmpty == false: "На сайте похожие: \((lookalikes[title.id] ?? []).joined(separator: ", "))"
            case .skipped where state == .refused: "Сайт не принял отметку" + (title.isSeries ? records[title.id].flatMap { EpisodePlace(season: $0.season, episode: $0.episode) }.flatMap(text).map { ": \($0)" } ?? "" : "")
            case .missing, .skipped: sentence(state.reason)
            case .already: [ImportText.adds(lacks, of: total, isSeries: title.isSeries), site.map { "на сайте: \($0)" }].compactMap { $0 }.joined(separator: " · ")
            case .settled: state == .declined ? "Оставлено как есть · на сайте: \(site ?? "неизвестно") · в MyShows: \(text(last) ?? "неизвестно")" : "Есть и в КиноЗале, и на сайте"
            case .dates: ""
            case .sent: sentDetail(title, records[title.id], outcomes[title.id], last: text(last))
            }
            // One by one, with their types: all in one, the compiler may give up on the item.
            let part: ImportPart? = parts[title.id]
            let isWhole: Bool = title.isSeries && part == nil
            let isUnmatched: Bool = section == .missing || section == .skipped
            let seasons: [(part: ImportPart, link: ImportLink)] = part == nil ? ImportSync.pairs(title, lines, cards[title.id] ?? []) : []
            // Where all is well with the only season, there's nothing to put right.
            let pairs: [String] = isUnmatched || seasons.count > 1 ? seasons.map { "\($0.part.season) сезон → \($0.part.name)" } : []
            let partOf: String? = part.map { origin($0, names[$0.parent] ?? "", lines.first) }
            let isFilmPart: Bool = part?.isFilm == true
            let series: String? = isFilmPart ? nil : part?.parent
            let linked: String? = isFilmPart ? nil : progress[series ?? title.id]?.text
            let fileHas: InFile? = isUnmatched ? inFile(title, lines) : nil
            let beginning: String? = isWhole && isUnmatched ? SeasonPick.beginning(title.name, among: found) : nil
            let isApart: Bool = isWhole && marked.contains(title.titleId) && Set(lines.map(\.season)).count > 1
            let siteHas: SiteSeasons? = title.isSeries && isUnmatched ? onPages[title.titleId] : nil
            let outcome: SentImport.Outcome? = outcomes[title.id]?.outcome
            let sentAt: Double = records[title.id]?.at ?? 0
            let isKept: Bool = section == .settled && state == .declined
            let isLinked: Bool = links[title.id] != nil
            let lacksEpisode: Bool = title.isSeries && state == .noEpisode && !title.path.isEmpty
            return ImportChoice.Item(
                id: title.id, isSeries: title.isSeries, name: title.name, detail: detail, status: title.status, day: day, section: section,
                outcome: outcome, at: sentAt, path: title.path, poster: title.poster, isKept: isKept, isLinked: isLinked, lacksEpisode: lacksEpisode,
                inFile: fileHas, part: partOf, pairs: pairs, series: series, progress: linked, beginning: beginning, isWhole: isWhole, isApart: isApart, onSite: siteHas
            )
        }
        return ImportChoice(items, chosen: picked, sending: picked)
    }

    /// What of the file a part is.
    private static func origin(_ part: ImportPart, _ parent: String, _ line: ImportedEpisode?) -> String {
        if part.run != nil { return "Из «\(parent)»: все сезоны, серии подряд" }
        var text = "Из «\(parent)»: \(part.season) сезон"
        if let season = part.toSeason, "\(season)" != part.season { text += ", на сайте \(season) сезон" }
        if part.isFilm, let line { text += line.episode.isEmpty ? ", спецвыпуск" : ", \(line.episode) серия" }
        return text
    }

    /// Without those that are films on the site.
    static func ofSeries(_ episodes: [ImportedEpisode], _ titles: [ImportedTitle]) -> [ImportedEpisode] {
        let films = Set(titles.lazy.filter { !$0.isSeries }.map(\.id))
        return films.isEmpty ? episodes : episodes.filter { !films.contains($0.title) }
    }

    /// `episodes`: the title's own.
    static func inFile(_ title: ImportedTitle, _ episodes: [ImportedEpisode]) -> InFile {
        guard title.isSeries else { return .film(minutes: title.minutes, day: MyShowsFile.date(title.day)) }
        return .series(episodes.map { .init(season: $0.season, episode: $0.episode, name: $0.name, day: MyShowsFile.date($0.day)) }, minutes: title.minutes)
    }

    private static func sentDetail(_ title: ImportedTitle, _ record: SentImport?, _ ended: (outcome: SentImport.Outcome, reason: String?)?, last: String?) -> String {
        let place = record.flatMap { EpisodePlace(season: $0.season, episode: $0.episode) }.map { "\($0.season) сезон, \($0.episode) серия" }
        let at = record.map { Date(timeIntervalSince1970: $0.at) }
        return SentImport.detail(
            place: title.isSeries ? place ?? last ?? "Серия неизвестна" : nil, outcome: ended?.outcome ?? .sent, reason: ended?.reason,
            day: at.map { ReleaseDay.full($0) }, time: at?.formatted(date: .omitted, time: .shortened)
        )
    }

    /// A line with two days to choose from.
    struct TwoDays: Sendable {
        let choice: DateChoice
        let line: HistoryLine
    }

    /// What there's to ask about the days.
    struct Days: Sendable {
        var two: [TwoDays] = []
        var late: [LateTitle] = []
    }

    /// As the site had it, its own days: not of what was sent there from here.
    static func siteMarks(_ list: [MovieWatchLater], at: Date, synced: Set<String>) -> [String: [LateMarks.Mark]] {
        var marks: [String: [LateMarks.Mark]] = [:]
        for movie in list where !movie.isFromBookmarks {
            guard let id = movie.watchLaterId.id, let place = movie.place, let day = movie.day(now: at), !synced.contains(ImportSync.key(id, "\(place.season)", "\(place.episode)")) else { continue }
            marks[id, default: []].append(.init(place: place, end: day))
        }
        return marks
    }

    /// All of them, chosen to be added or not, the site asked or not: as far as it's known which title is which.
    static func days(
        _ viewings: [Viewing], _ titles: [ImportedTitle], _ episodes: [ImportedEpisode], originals: [String: String], answers: [String: [String]], synced: Set<String>,
        site: [String: [LateMarks.Mark]]
    ) -> Days {
        // Thousands of episodes, far fewer days.
        var known: [String: Date?] = [:]
        func date(_ day: String) -> Date? {
            if let known = known[day] { return known }
            let date = MyShowsFile.date(day)
            known[day] = date
            return date
        }
        let episodes = ofSeries(episodes, titles)
        let same = same(viewings, titles, episodes, originals: originals, answers: answers).same
        let watched = viewings.filter { !$0.isDeleted && $0.source != .place }
        var entries = watched.map { SameViewing.Entry($0, synced) }
        let ids = same.isEmpty ? [:] : Dictionary(uniqueKeysWithValues: titles.filter(isWatched).compactMap { title in same[title.id].map { (title.id, $0) } })
        for title in titles where !title.isSeries {
            if let id = ids[title.id], let end = date(title.day) { entries.append(.init(key: HistoryEdit.key(id, Viewing.itemKey(nil, nil)), source: .file, end: end)) }
        }
        for episode in episodes {
            if let id = ids[episode.title], let end = date(episode.day) { entries.append(.init(key: HistoryEdit.key(id, episode.itemKey), source: .file, end: end)) }
        }
        let lines = Dictionary(watched.map { ($0.line.key, $0) }) { $0.endedAt >= $1.endedAt ? $0 : $1 }
        let two = DateChoice.all(entries).compactMap { choice in lines[choice.key].map { TwoDays(choice: choice, line: $0.line) } }

        var marks = site
        for (viewing, entry) in zip(watched, entries) where viewing.source == .site && !entry.isSent {
            if let place = LateMarks.place(viewing.season, viewing.episode) { marks[viewing.titleId, default: []].append(.init(place: place, end: viewing.end)) }
        }
        // «История» has these by itself: the file's day isn't what it goes by.
        let own = Set(entries.lazy.filter { $0.source != .file && !$0.isSent }.map(\.key))
        var files: [String: [LateTitle.Episode]] = [:]
        // Numbered otherwise on the site: its episodes can't be compared with these.
        let renumbered = Set(Defaults[.importLinks].filter { $0.value.place != nil }.keys)
        for episode in episodes {
            guard !renumbered.contains(episode.title), let id = ids[episode.title], marks[id] != nil, let place = LateMarks.place(episode.season, episode.episode), let end = date(episode.day) else { continue }
            let key = HistoryEdit.key(id, episode.itemKey)
            if !own.contains(key) { files[id, default: []].append(.init(key: key, mark: .init(place: place, end: end))) }
        }
        let names = Dictionary(watched.map { ($0.titleId, $0) }) { $0.endedAt >= $1.endedAt ? $0 : $1 }
        let late = titles.compactMap { title -> LateTitle? in
            guard let id = ids[title.id], let file = files.removeValue(forKey: id), let site = marks[id] else { return nil }
            return LateTitle(id: id, name: names[id]?.name ?? title.name, path: names[id]?.path ?? title.path, poster: names[id]?.poster ?? title.poster, file: file, site: site)
        }
        return Days(two: two, late: late.sorted { ($0.name, $0.id) < ($1.name, $1.id) })
    }

    static func items(_ days: Days, _ edits: [String: HistoryEdit], _ rules: [String: [LateMarks.Rule]]) -> [ImportChoice.Item] {
        let late = days.late.flatMap { title in title.groups(rules, edits).map { LateTitle.Asked(title: title, group: $0) } }
        let asked = Dictionary(grouping: late, by: \.title.id)
        // The last episode itself is part of the same question.
        func isAsked(_ days: TwoDays) -> Bool {
            let item = days.line.item.split(separator: "|").map(String.init)
            guard !days.choice.isHere, item.count == 2, let place = LateMarks.place(item[0], item[1]) else { return false }
            return asked[days.line.titleId]?.contains { $0.group.isAccepted != false && place <= $0.group.place && LateMarks.isLate(days.choice.file, $0.group.end) } ?? false
        }
        return late.map { asked in
            .init(id: "late|\(asked.id)", isSeries: true, name: asked.title.name, detail: ImportText.late(asked.group), status: "", day: MyShowsFile.day(asked.group.last), section: .dates,
                  path: asked.title.path, poster: asked.title.poster, dateState: asked.group.isAccepted.map { .decided($0 ? .mine : .file) } ?? .open, late: asked)
        } + days.two.compactMap { days in
            let (line, choice) = (days.line, days.choice)
            if choice.state(edits[choice.key]) == .open, isAsked(days) { return nil }
            return choice.state(edits[choice.key]).map { state in
                .init(id: "dates|\(choice.key)", isSeries: line.isSeries, name: line.name, detail: line.isSeries ? line.detail : "Фильм", status: "", day: MyShowsFile.day(choice.file),
                      section: .dates, path: line.movie?.movieId ?? "", poster: line.poster, dates: choice, dateState: state)
            }
        }
    }

    /// Which films and episodes «История» has by itself, for `choice`.
    static func here(_ viewings: [Viewing]) -> Set<String> {
        Set(viewings.lazy.filter { !$0.isDeleted && $0.source != .place }.map { "\($0.titleId)|\($0.itemKey)" })
    }

    static func clear(_ db: Database) throws {
        (Defaults[.importCheckRuns], Defaults[.importSyncRuns]) = (false, false)
        (Defaults[.importAnswers], Defaults[.sentImports], Defaults[.addedImports]) = ([:], [:], [:])
        try ImportedEpisode.delete().execute(db)
        try ImportedTitle.delete().execute(db)
    }

    /// Which of the journal's titles each imported one is.
    static func same(
        _ viewings: [Viewing], _ titles: [ImportedTitle], _ episodes: [ImportedEpisode], originals: [String: String], answers: [String: [String]]
    ) -> SameViewing.Outcome {
        var days: [String: Int?] = [:]
        func number(_ day: String) -> Int? {
            if let known = days[day] { return known }
            let number = MyShowsFile.number(day)
            days[day] = number
            return number
        }
        let own = Dictionary(grouping: episodes, by: \.title)
        return SameViewing.compare(
            journal: Dictionary(grouping: viewings.filter { !$0.isDeleted && $0.source != .place && !$0.name.isEmpty }, by: \.titleId).map { id, lines in
                let lengths = lines.map(\.duration).filter { $0 > 0 }
                return .init(
                    id: id, isSeries: lines[0].isSeries, name: lines[0].name, original: originals[id],
                    minutes: lengths.isEmpty ? 0 : lengths.reduce(0, +) / Double(lengths.count) / 60,
                    lines: Set(lines.compactMap { line in number(MyShowsFile.day(line.end)).map { .init(item: line.itemKey, day: $0) } })
                )
            },
            imported: titles.map { title in
                let lines = title.isSeries ? (own[title.id] ?? []).map { ($0.itemKey, $0.day) } : [(Viewing.itemKey(nil, nil), title.day)]
                return .init(
                    id: title.id, isSeries: title.isSeries, name: title.name, siteId: title.titleId, minutes: title.minutes,
                    lines: Set(lines.compactMap { item, day in number(day).map { .init(item: item, day: $0) } })
                )
            },
            answers: answers
        )
    }
}

// MARK: - Episodes ticked late

extension LateTitle {
    /// Nothing goes to the site.
    static func decide(_ asked: [Asked], _ isAccepted: Bool?) { Defaults[.lateMarks] = decided(asked, isAccepted, Defaults[.lateMarks]) }
}

// MARK: - «История» and «Итоги»

/// A line of «История»: a viewing of the journal, or an imported one.
struct HistoryLine: HistoryItem, Identifiable, Hashable, Sendable {
    let id: String
    let titleId: String
    /// Which episode of the title it is.
    let item: String
    var season = ""
    var episode = ""
    /// The episode's own name.
    var caption = ""
    var voiceName = ""
    let name: String
    let detail: String
    var facts: String
    let poster: String
    /// nil: not found on the site, there's no page to open.
    let movie: MovieSimple?
    let isSeries: Bool
    var end: Date
    /// The time of day is known, not only the day.
    var hasTime = false
    /// Its date was changed by hand.
    var isMoved = false
    /// When it was before that.
    var original: Date?

    /// What an edit of it is kept under.
    var key: String { HistoryEdit.key(titleId, item) }
    var fullName: String { [name, detail].filter { !$0.isEmpty }.joined(separator: " · ") }
}

/// Everything the page shows, put together once: the imported may be thousands of lines.
struct HistoryContent: Sendable {
    /// A title in «Итоги».
    struct Title: Sendable {
        let name: String
        let poster: String
        let isSeries: Bool
        let movie: MovieSimple?
    }

    private(set) var series: [HistoryLine] = []
    private(set) var films: [HistoryLine] = []
    private(set) var all: [HistoryLine] = []
    private(set) var counts = HistoryCounts()
    /// In order, the earliest first.
    private(set) var plays: [Recap.Play] = []
    private(set) var titles: [String: Title] = [:]
    /// What the titles are found by, all their names, and the lines whose episodes have names of their own.
    private(set) var names: [String: HistorySearch.Words] = [:]
    private(set) var captions: [String: HistorySearch.Words] = [:]
    let hasImported: Bool
    /// What to ask the site about, so nothing is shown twice (see `ImportedNames`).
    let questions: [SameViewing.Question]

    init(viewings: [Viewing], titles imported: [ImportedTitle], episodes: [ImportedEpisode], originals: [String: String], answers: [String: [String]], synced: Set<String>, added: [String: String], edits: [String: HistoryEdit], late: [String: [LateMarks.Rule]]) {
        // Only what was chosen to be added.
        let states = Dictionary(uniqueKeysWithValues: imported.map { ($0.id, ImportSync.State(rawValue: $0.sync)) })
        func isAdded(_ title: String, _ day: String) -> Bool { SentImport.isAdded(day: day, until: added[title], state: states[title] ?? nil) }
        // The site's lines have no length: the file tells it, chosen or not. That adds no viewing.
        var lengths: [String: Double] = [:]
        let known = Dictionary(uniqueKeysWithValues: imported.lazy.filter { !$0.titleId.isEmpty }.map { ($0.id, $0) })
        for title in known.values where !title.isSeries && !title.day.isEmpty { lengths["\(title.titleId)|\(Viewing.itemKey(nil, nil))"] = title.minutes }
        for episode in episodes { if let title = known[episode.title] { lengths["\(title.titleId)|\(episode.itemKey)"] = title.minutes } }
        let episodes = ImportedHistory.ofSeries(episodes, imported).filter { isAdded($0.title, $0.day) }
        let withEpisodes = Set(episodes.map(\.title))
        let imported = imported.filter { $0.isSeries ? withEpisodes.contains($0.id) : isAdded($0.id, $0.day) }
        hasImported = !imported.isEmpty
        func isHidden(_ viewing: Viewing) -> Bool { edits[HistoryEdit.key(viewing.titleId, viewing.itemKey)]?.hides(viewing.source == .site ? .site : .here, viewing.end) ?? false }
        let watched = viewings.filter { $0.source != .place && !isHidden($0) }
        let outcome = ImportedHistory.same(viewings, imported, episodes, originals: originals, answers: answers)
        let same = outcome.same
        questions = outcome.questions
        // How the journal calls it, with its page and poster.
        let latest = Dictionary(watched.map { ($0.titleId, $0) }) { $0.endedAt >= $1.endedAt ? $0 : $1 }

        var entries = watched.map { SameViewing.Entry($0, synced) }
        var lines = watched.map(\.line)
        var minutes: [String: Double] = [:]
        let byId = Dictionary(uniqueKeysWithValues: imported.map { ($0.id, $0) })
        var days: [String: Date?] = [:]
        func date(_ day: String) -> Date? {
            if let known = days[day] { return known }
            let date = MyShowsFile.date(day)
            days[day] = date
            return date
        }
        func add(_ title: ImportedTitle, id: String, item: String, episode: ImportedEpisode? = nil, detail: String, day: String) {
            let place = episode.flatMap { LateMarks.place($0.season, $0.episode) }
            guard var end = date(day) else { return }
            let titleId = same[title.id] ?? title.key
            // Ticked long after it was watched.
            let moved = late[titleId].flatMap { LateMarks.moved(place, end, $0) }
            if let moved { end = moved }
            let known = latest[titleId]
            let entry = SameViewing.Entry(key: HistoryEdit.key(titleId, item), source: .file, end: end, hasPage: (known?.movie ?? title.movie) != nil)
            if edits[entry.key]?.hides(.file, end) == true { return }
            entries.append(entry)
            minutes[entry.key] = max(minutes[entry.key] ?? 0, title.minutes)
            lines.append(HistoryLine(
                id: "import|\(id)", titleId: titleId, item: item, season: episode?.season ?? "", episode: episode?.episode ?? "", caption: episode?.name ?? "", name: known?.name ?? title.name, detail: detail, facts: moved == nil ? "Из файла, время неизвестно" : "Из файла, день последней серии с сайта", poster: known?.poster ?? title.poster,
                movie: known?.movie ?? title.movie, isSeries: title.isSeries, end: end
            ))
        }
        for title in imported where !title.isSeries { add(title, id: title.id, item: Viewing.itemKey(nil, nil), detail: "", day: title.day) }
        for episode in episodes {
            guard let title = byId[episode.title] else { continue }
            let place = episode.episode.isEmpty ? "\(episode.season) сезон, спецвыпуск" : "\(episode.season) сезон, \(episode.episode) серия"
            add(title, id: episode.id, item: episode.itemKey, episode: episode, detail: episode.name.isEmpty ? place : "\(place) · \(episode.name)", day: episode.day)
        }

        // A film or an episode is one line, and one viewing of the file in «Итоги»; those of this app count each.
        var plays: [String: [(finished: Bool, seconds: Double)]] = [:]
        for viewing in watched where !viewing.isDeleted {
            guard let play = viewing.play else { continue }
            plays["\(viewing.titleId)|\(viewing.itemKey)", default: []].append((viewing.finished, play.seconds))
        }
        var counted: [Recap.Play] = []
        let standing = SameViewing.once(entries)
        // The line that stands has the date given by hand; so has its viewing in «Итоги».
        var movedPlays: [String: Date] = [:]
        for number in standing {
            guard let end = edits[entries[number].key]?.moved(entries[number].source, entries[number].end) else { continue }
            let pick = edits[entries[number].key]?.pick
            let original = lines[number].end
            if number < watched.count {
                movedPlays[watched[number].id] = end
                var moved = watched[number]
                moved.endedAt = end.timeIntervalSince1970
                lines[number] = moved.line
            }
            (entries[number].end, lines[number].end, lines[number].isMoved, lines[number].original) = (end, end, true, original)
            switch pick {
            case .mine: break
            case .file: (lines[number].facts, lines[number].hasTime) = ("Дата из файла, время неизвестно", false)
            case nil: lines[number].facts += " · дата изменена"
            }
        }
        for number in standing {
            let (entry, line) = (entries[number], lines[number])
            guard let length = minutes[entry.key] ?? (entry.source == .site ? lengths[entry.key] : nil), let play = SameViewing.counted(minutes: length, stands: entry, plays: plays[entry.key] ?? []) else { continue }
            counted.append(.init(titleId: line.titleId, isSeries: line.isSeries, item: line.item, voice: "", end: play.end, seconds: play.seconds))
        }
        lines = SameViewing.shown(standing, entries).map { lines[$0] }

        // Within a day of the file the later episodes come first, as in the journal.
        all = lines.sorted { a, b in a.end != b.end ? a.end > b.end : a.id.compare(b.id, options: .numeric) == .orderedDescending }
        series = all.filter(\.isSeries)
        films = all.filter { !$0.isSeries }
        counts = HistoryCounts(all.map { .init(titleId: $0.titleId, isSeries: $0.isSeries, item: $0.item) })

        self.plays = Recap.joined(journal: watched.compactMap { viewing in movedPlays[viewing.id].map { viewing.play?.at($0) } ?? viewing.play }, imported: counted)
        for title in imported { titles[same[title.id] ?? title.key] = Title(name: title.name, poster: title.poster, isSeries: title.isSeries, movie: title.movie) }
        // The latest viewing's: the site may have renamed the title since.
        for viewing in viewings.sorted(by: { $0.endedAt < $1.endedAt }) where viewing.play != nil {
            titles[viewing.titleId] = Title(name: viewing.name, poster: viewing.poster, isSeries: viewing.isSeries, movie: viewing.movie)
        }

        var called: [String: Set<String>] = [:]
        for line in all { called[line.titleId, default: []].insert(line.name) }
        for title in imported { called[same[title.id] ?? title.key]?.insert(title.name) }
        names = Dictionary(uniqueKeysWithValues: called.map { ($0.key, HistorySearch.Words($0.value.sorted() + [originals[$0.key]].compactMap { $0 })) })
        for line in all where !line.caption.isEmpty { captions[line.id] = HistorySearch.Words([line.caption]) }
    }
}

/// The list as it's shown: of a kind, and what was found.
struct HistoryShown: Sendable {
    let days: [HistoryDay<HistoryLine>]
    let entries: [Date: [HistoryEntry<HistoryLine>]]
    /// The entries found by the name of an episode: they're shown opened.
    let opened: Set<String>
    let isSearch: Bool
    /// Titles.
    let series: Int
    let films: Int

    init(_ lines: [HistoryLine], _ content: HistoryContent, _ search: HistorySearch?) {
        var byEpisode: Set<String> = []
        let found = search.map { search in
            // A title's answer is the same for all its lines.
            var titles: [String: Bool] = [:]
            return lines.filter { line in
                guard let names = content.names[line.titleId] else { return false }
                let isTitle = titles[line.titleId] ?? (search.match(title: names, episode: nil) != nil)
                titles[line.titleId] = isTitle
                if isTitle { return true }
                guard let caption = content.captions[line.id], search.match(title: names, episode: caption) != nil else { return false }
                byEpisode.insert(line.id)
                return true
            }
        } ?? lines
        days = HistoryDay.all(found)
        entries = Dictionary(uniqueKeysWithValues: days.map { ($0.id, HistoryEntry.all($0)) })
        opened = byEpisode.isEmpty ? [] : Set(entries.values.joined().filter { $0.items.contains { byEpisode.contains($0.id) } }.map(\.id))
        isSearch = search != nil
        let kinds = Dictionary(grouping: found, by: \.isSeries).mapValues { Set($0.map(\.titleId)).count }
        (series, films) = (kinds[true] ?? 0, kinds[false] ?? 0)
    }
}

private extension SameViewing.Entry {
    init(_ viewing: Viewing, _ synced: Set<String>) {
        self.init(
            key: HistoryEdit.key(viewing.titleId, viewing.itemKey), source: viewing.source == .site ? .site : .here, end: viewing.end, finished: viewing.finished,
            isSent: viewing.source == .site && synced.contains(ImportSync.key(viewing.titleId, viewing.season, viewing.episode))
        )
    }
}

private extension Viewing {
    /// Watched in this app on this Mac, or marked by hand (then the whole of it, at the time of the mark): not the site's
    /// list, where only the day is known.
    var play: Recap.Play? {
        guard source == .player || source == .mac || source == .manual else { return nil }
        return .init(
            titleId: titleId, isSeries: isSeries, item: itemKey, voice: voice.withoutBrackets, end: end,
            seconds: Recap.seconds(position: position, duration: duration, finished: finished), isMark: source == .manual
        )
    }

    var line: HistoryLine {
        HistoryLine(id: "viewing|\(id)", titleId: titleId, item: itemKey, season: season, episode: episode, voiceName: voiceName, name: name, detail: detail, facts: facts, poster: poster, movie: movie, isSeries: isSeries, end: end, hasTime: source != .site)
    }

    /// «14:00 · досмотрено», «14:20 · отмечено вручную», «остановились на 12:34 из 23:39».
    var facts: String {
        let how = finished ? "досмотрено" : duration > 0 ? "остановились на \(Self.clock(position)) из \(Self.clock(duration))" : "не досмотрено"
        let time = end.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "ru")))
        switch source {
        case .site: return "С сайта, время неизвестно"
        case .manual: return "\(time) · отмечено вручную"
        case .mac, .player, .place: return "\(time) · \(how)"
        }
    }

    static func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}
