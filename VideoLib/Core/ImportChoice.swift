import Foundation

/// «Что добавить из файла»: what the site answered about the imported titles, and which of them are chosen.
/// Free of the app, so `scripts/tests` can check it.
struct ImportChoice: Sendable {
    enum Section: CaseIterable, Identifiable, Sendable {
        case add, behind, already, dates, settled, missing, skipped, sent

        var id: Self { self }

        /// nil: the site hasn't been asked about it.
        /// `lacks`: how many of its viewings «История» doesn't have. `isAdded`: it was chosen here before. `isKept`:
        /// «Оставить как есть» was said of it.
        init?(_ state: ImportSyncRule.State, lacks: Int, isAdded: Bool = false, isKept: Bool = false) {
            switch state {
            case .waiting: return nil
            // Added, and the site turned out otherwise since: it can still be told.
            case .add: self = .add
            case .behind: self = .behind
            case .sent: self = .sent
            // Offered only when a tick would add something.
            case .left: self = lacks > 0 ? .already : .settled
            case .declined: self = isKept ? .settled : .skipped
            case _ where isAdded: self = .sent
            case .agreed: self = .add
            case .chosen: self = .behind
            case .missing: self = .missing
            case .unsure, .namesake, .noEpisode, .premium, .unread, .listless, .refused: self = .skipped
            }
        }

        var title: String {
            switch self {
            case .add: "Можно добавить"
            case .behind: "Сайт отстаёт"
            case .already: "Уже есть на сайте"
            case .dates: "Разные даты"
            case .settled: "Не нужно синхронизировать"
            case .missing: "Нет на сайте"
            case .skipped: "Пропущены"
            case .sent: "Отправлено"
            }
        }

        /// These can be added; the rest is only shown.
        var isOffered: Bool { goesToSite || self == .already }
        /// The site is told of them as well.
        var goesToSite: Bool { self == .add || self == .behind }
    }

    struct Item: Identifiable, Equatable, Sendable {
        let id: String
        let isSeries: Bool
        let name: String
        /// The last episode watched, or when the film was.
        let detail: String
        /// As MyShows has it: «Перестал смотреть».
        let status: String
        /// The last day it was watched, «2026-12-25».
        let day: String
        var section: Section
        /// How the sending ended, and when.
        let outcome: SentImport.Outcome?
        let at: Double
        /// Its page on the site, as far as it's known.
        let path: String
        let poster: String
        /// «Оставить как есть» can be taken back.
        let isKept: Bool
        /// Two days, and whether it's decided which is right.
        let dates: DateChoice?
        let dateState: DateChoice.State?
        /// Episodes of a series ticked late, instead of `dates`.
        let late: LateTitle.Asked?
        /// Said by hand which page of the site it is.
        let isLinked: Bool
        /// What the file has of it: where it isn't clear what it is on the site.
        let inFile: InFile?
        let onSite: SiteSeasons?
        /// What of the file it is, when it's a part of a series there.
        let part: String?
        /// Its seasons that have cards of their own on the site.
        let pairs: [String]
        /// The series of the file it's a season of, and how many of its seasons are linked.
        let series: String?
        let progress: String?
        /// The linked title whose name its own goes on from.
        let beginning: String?
        /// A series as the file has it, not a part.
        let isWhole: Bool
        /// Several seasons in the file, and the page is of one.
        let isApart: Bool
        /// Its page is known, the last episode isn't there.
        let lacksEpisode: Bool
        fileprivate let plain: String

        init(id: String, isSeries: Bool, name: String, detail: String, status: String, day: String, section: Section, outcome: SentImport.Outcome? = nil, at: Double = 0, path: String = "", poster: String = "", isKept: Bool = false, dates: DateChoice? = nil, dateState: DateChoice.State? = nil, late: LateTitle.Asked? = nil, isLinked: Bool = false, lacksEpisode: Bool = false, inFile: InFile? = nil, part: String? = nil, pairs: [String] = [], series: String? = nil, progress: String? = nil, beginning: String? = nil, isWhole: Bool = false, isApart: Bool = false, onSite: SiteSeasons? = nil) {
            (self.beginning, self.series, self.progress) = (beginning, series, progress)
            (self.part, self.pairs, self.isWhole, self.isApart) = (part, pairs, isWhole, isApart)
            (self.isLinked, self.lacksEpisode, self.inFile, self.onSite) = (isLinked, lacksEpisode, inFile, onSite)
            (self.dates, self.dateState, self.late) = (dates, dateState, late)
            (self.id, self.isSeries, self.name, self.detail, self.status, self.day, self.section) = (id, isSeries, name, detail, status, day, section)
            (self.outcome, self.at, self.path, self.poster, self.isKept) = (outcome, at, path, poster, isKept)
            plain = ImportChoice.plain(name)
        }
    }

    enum Filter: CaseIterable, Identifiable, Sendable {
        case all, series, films

        var id: Self { self }

        var title: String {
            switch self {
            case .all: "Все"
            case .series: "Сериалы"
            case .films: "Фильмы"
            }
        }

        func fits(_ item: Item) -> Bool {
            switch self {
            case .all: true
            case .series: item.isSeries
            case .films: !item.isSeries
            }
        }
    }

    /// The latest watched first.
    private(set) var items: [Item]
    var section: Section
    var filter = Filter.all
    var query = ""
    /// Nothing to begin with, but for what was chosen before and hasn't gone yet.
    private(set) var chosen: Set<String>
    /// Those of them that are on their way to the site already.
    let sending: Set<String>

    init(_ items: [Item], chosen: Set<String> = [], sending: Set<String> = []) {
        self.items = items.sorted { ($1.day, $0.plain, $0.id) < ($0.day, $1.plain, $1.id) }
        self.chosen = chosen.intersection(items.filter(\.section.isOffered).map(\.id))
        self.sending = sending
        section = Section.allCases.first { section in items.contains { $0.section == section } } ?? .add
    }

    var shown: [Item] {
        let query = Self.plain(query)
        return items.filter { $0.section == section && filter.fits($0) && (query.isEmpty || $0.plain.contains(query)) }
    }

    mutating func set(_ id: String, _ isOn: Bool) {
        guard items.contains(where: { $0.id == id && $0.section.isOffered }) else { return }
        if isOn { chosen.insert(id) } else { chosen.remove(id) }
    }

    /// The seasons of one series that can be added, on any tab.
    func seasons(of series: String) -> [Item] { items.filter { $0.series == series && $0.section.isOffered } }

    /// «Выбрать все» and «Снять все» are about what's shown: the rest stays as it was.
    mutating func setShown(_ isOn: Bool) {
        guard section.isOffered else { return }
        if isOn { chosen.formUnion(shown.map(\.id)) } else { chosen.subtract(shown.map(\.id)) }
    }

    /// «Оставить как есть», of the chosen of those the site is behind in.
    mutating func keepChosen() -> Set<String> {
        let ids = Set(items.filter { $0.section == .behind && chosen.contains($0.id) }.map(\.id))
        items.removeAll { ids.contains($0.id) }
        chosen.subtract(ids)
        if !items.contains(where: { $0.section == section }) { section = sections.first ?? .add }
        return ids
    }

    /// The answers came further while it's open: what's shown and ticked stays, as far as it can still be sent.
    func updated(_ new: ImportChoice) -> ImportChoice {
        var next = ImportChoice(new.items, chosen: chosen, sending: new.sending)
        if next.sections.contains(section) { next.section = section }
        (next.filter, next.query) = (filter, query)
        return next
    }

    /// Offered where both kinds were imported: those with something in this section, and the one that's on.
    var filters: [Filter] {
        guard filter != .all || (items.contains(where: \.isSeries) && items.contains { !$0.isSeries }) else { return [] }
        return Filter.allCases.filter { $0 == filter || count($0) > 0 }
    }

    /// What's shown: series apart from films; of what was sent, by how it ended, the latest first.
    var groups: [(title: String, items: [Item])] {
        let shown = shown
        if section == .dates {
            return [("Не решено", shown.filter { $0.dateState == .open }), ("Решено", shown.filter { $0.dateState != .open })].filter { !$0.1.isEmpty }
        }
        guard section != .sent else {
            return SentImport.Outcome.allCases.map { outcome in
                (outcome.title, shown.filter { $0.outcome == outcome }.enumerated().sorted { ($1.element.at, $0.offset) < ($0.element.at, $1.offset) }.map(\.element))
            }.filter { !$0.1.isEmpty }
        }
        // These can be put right all at once.
        let apart = section == .skipped || section == .missing ? shown.filter { !$0.pairs.isEmpty } : []
        let rest = apart.isEmpty ? shown : shown.filter(\.pairs.isEmpty)
        return ([("Сезоны отдельно на сайте", apart)] + [Filter.series, .films].map { kind in (kind.title, rest.filter(kind.fits)) }).filter { !$0.1.isEmpty }
    }

    /// Of the shown, those with two days and no decision yet.
    var undecided: [DateChoice] { shown.filter { $0.dateState == .open }.compactMap(\.dates) }

    /// Those with something in them.
    var sections: [Section] { Section.allCases.filter { section in items.contains { $0.section == section } } }
    /// Of two days, what isn't decided.
    func count(_ section: Section) -> Int { items.count { $0.section == section && ($0.dateState ?? .open) == .open } }
    /// Beside the tab's name: «3 · решено 27», so it adds up with «Все».
    func detail(_ section: Section) -> String? {
        let (open, chosen) = (count(section), chosen(section))
        let decided = items.count { $0.section == section } - open
        let parts = [open > 0 ? open.grouped : nil, chosen > 0 ? "выбрано \(chosen.grouped)" : nil, decided > 0 ? "решено \(decided.grouped)" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    /// Of the section shown.
    func count(_ filter: Filter) -> Int { items.count { $0.section == section && filter.fits($0) } }
    func chosen(_ section: Section) -> Int { items.count { $0.section == section && chosen.contains($0.id) } }

    var chosenForSite: Int { items.count { $0.section.goesToSite && chosen.contains($0.id) } }
    var chosenSeries: Int { items.count { $0.isSeries && chosen.contains($0.id) } }
    var chosenFilms: Int { chosen.count - chosenSeries }

    /// «Ёлки» is found by «елки».
    private static func plain(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces).lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil).replacing("ё", with: "е")
    }
}
