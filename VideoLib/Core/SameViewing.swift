import Foundation

/// Which imported titles the journal has too. КиноЗал marks in MyShows what you watch here, so the file has those
/// viewings again, mostly under the original name while the journal keeps the Russian one. One viewing is one line and
/// counts once, the journal's. Free of the app, so `scripts/tests` can check it.
enum SameViewing {
    struct Line: Hashable, Sendable {
        /// «season|episode»; anything for a film.
        let item: String
        /// Days since 1970: the file knows no time.
        let day: Int
    }

    struct Title: Sendable {
        let id: String
        let isSeries: Bool
        let name: String
        /// The journal's: once the title's page has been seen here. The file's name is mostly the original one itself.
        var original: String?
        /// The imported one's number on the site, when it was found there.
        var siteId = ""
        /// 0 when not known.
        var minutes: Double = 0
        var lines: Set<Line> = []
    }

    /// The day in MyShows may be the next or the last one: midnight, another time zone.
    static func isNear(_ a: Int, _ b: Int) -> Bool { abs(a - b) <= 1 }

    // MARK: One line

    /// Where a line of «История» comes from, the one that stands first.
    enum Source: Int, Sendable {
        /// Watched in this app, or marked here by hand.
        case here
        case site
        case file
    }

    struct Entry: Sendable {
        /// The film or the episode: the title's number and `itemKey`.
        let key: String
        let source: Source
        var end: Date
        var finished = true
        /// The site has it from the import: its day there is that of the sending.
        var isSent = false
        /// There's a page to open.
        var hasPage = true

        fileprivate var rank: Int { source == .site && isSent ? 3 : source.rawValue }
    }

    /// A film or an episode is one line, however far apart the days are: which of these stand, by their places.
    static func once(_ entries: [Entry]) -> [Int] {
        var best: [String: Int] = [:]
        for (number, entry) in entries.enumerated() {
            guard let other = best[entry.key].map({ entries[$0] }) else {
                best[entry.key] = number
                continue
            }
            let isBetter = if entry.rank != other.rank { entry.rank < other.rank } else if entry.finished != other.finished { entry.finished } else { entry.end > other.end }
            if isBetter { best[entry.key] = number }
        }
        return best.values.sorted()
    }

    /// Of those that stand, the lines of «История»: an imported title is there once its page on the site is known.
    static func shown(_ standing: [Int], _ entries: [Entry]) -> [Int] { standing.filter { entries[$0].source != .file || entries[$0].hasPage } }

    /// The imported viewing in «Итоги»: the file's length on the day of the line that stands. nil: watched to the end here,
    /// so it's counted. Of one left half-way here, the rest. `plays`: what was watched here of it.
    static func counted(minutes: Double, stands: Entry, plays: [(finished: Bool, seconds: Double)]) -> (end: Date, seconds: Double)? {
        guard !plays.contains(where: \.finished) else { return nil }
        return (stands.end, max(0, minutes * 60 - (plays.map(\.seconds).max() ?? 0)))
    }

    // MARK: One title

    /// This many episodes on the same days tell a series whose original name isn't known.
    private static let enough = 3

    /// A name from the file to look for on the site: which title of the journal it is, its own data doesn't tell.
    struct Question: Hashable, Sendable {
        let name: String
        let isSeries: Bool
        /// What the answer is kept under.
        var key: String { SameViewing.key(name, isSeries) }
    }

    struct Outcome: Equatable, Sendable {
        /// The imported title's id → the journal's title. What's doubtful isn't in it: better two lines than a lost one.
        var same: [String: String] = [:]
        /// Not told apart yet, the latest watched first.
        var questions: [Question] = []
    }

    private static func key(_ name: String, _ isSeries: Bool) -> String { "\(isSeries)|\(MyShowsFile.plain(name))" }

    /// A title in the site's answer to a search; the kind isn't always said.
    struct Card: Sendable {
        let id: String
        let name: String
        var isSeries: Bool?
    }

    /// What's kept of an answer: the likeliest titles, which come first. Namesakes are left out: which of them it is, a
    /// search can't tell.
    static func answer(_ cards: [Card], isSeries: Bool) -> [String] {
        let fit = cards.filter { $0.isSeries ?? isSeries == isSeries }
        let names = Dictionary(grouping: fit) { MyShowsFile.plain($0.name) }.mapValues { Set($0.map(\.id)).count }
        return fit.prefix(5).filter { names[MyShowsFile.plain($0.name)] == 1 }.map(\.id)
    }

    /// `answers`: what the site found by a name of the file, by `Question.key`; only the numbers of titles.
    static func compare(journal: [Title], imported: [Title], answers: [String: [String]] = [:]) -> Outcome {
        var out = Outcome(same: titles(journal: journal, imported: imported))
        let taken = Set(out.same.values)
        func item(_ title: Title, _ line: Line) -> String { title.isSeries ? line.item : "" }

        // Watched on the same days, the same kind and length: only of these it's worth asking.
        var index: [Line: Set<Int>] = [:]
        for (number, title) in imported.enumerated() where out.same[title.id] == nil {
            for line in title.lines { index[Line(item: "\(title.isSeries)|\(item(title, line))", day: line.day), default: []].insert(number) }
        }
        var near: [(own: String, imported: [Int])] = []
        for own in journal where own.original == nil && !taken.contains(own.id) {
            let numbers = Set(own.lines.flatMap { line in
                (line.day - 1 ... line.day + 1).flatMap { index[Line(item: "\(own.isSeries)|\(item(own, line))", day: $0)] ?? [] }
            }).filter { number in
                let minutes = imported[number].minutes
                guard minutes > 0, own.minutes > 0 else { return true }
                return own.isSeries ? (0.6 ... 1.6).contains(own.minutes / minutes) : abs(own.minutes - minutes) <= 5
            }
            if !numbers.isEmpty { near.append((own.id, numbers.sorted())) }
        }

        func question(_ number: Int) -> Question { Question(name: MyShowsFile.Name(imported[number].name).base, isSeries: imported[number].isSeries) }
        // An answer counts once all that could be this title are answered: another may turn out to fit as well.
        var pairs: [(own: String, number: Int)] = []
        for (own, numbers) in near where numbers.allSatisfy({ answers[question($0).key] != nil }) {
            pairs += numbers.filter { answers[question($0).key]?.contains(own) == true }.map { (own, $0) }
        }
        for (own, number) in pairs where pairs.count(where: { $0.own == own }) == 1 && pairs.count(where: { $0.number == number }) == 1 {
            // Another of the journal's that isn't answered for yet, but is in this one's answer too.
            let rivals = near.count { $0.imported.contains(number) && answers[question(number).key]?.contains($0.own) == true }
            if rivals == 1 { out.same[imported[number].id] = own }
        }

        var asked: Set<String> = []
        let last = Dictionary(uniqueKeysWithValues: Set(near.flatMap(\.imported)).map { ($0, imported[$0].lines.map(\.day).max() ?? 0) })
        out.questions = last.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { question($0.key) }
            .filter { answers[$0.key] == nil && !MyShowsFile.plain($0.name).isEmpty && asked.insert($0.key).inserted }
        return out
    }

    /// As far as the names, the numbers and the days tell by themselves.
    static func titles(journal: [Title], imported: [Title]) -> [String: String] {
        var same: [String: String] = [:]
        for title in imported where !title.siteId.isEmpty { same[title.id] = title.siteId }
        var taken = Set(same.values)

        // By name. Several of one name: only the one whose viewings fall on the same days.
        var named: [String: [Title]] = [:]
        for title in journal where !taken.contains(title.id) {
            let names = [title.original, title.name].compactMap { $0 }.flatMap { [$0] + $0.components(separatedBy: " / ") }
            for key in Set(names.filter { !MyShowsFile.plain($0).isEmpty }.map { key($0, title.isSeries) }) { named[key, default: []].append(title) }
        }
        for (key, group) in Dictionary(grouping: imported, by: { key(MyShowsFile.Name($0.name).base, $0.isSeries) }) {
            guard let found = named[key] else { continue }
            let rest = group.filter { $0.siteId.isEmpty }
            let isSure = group.count == 1 && found.count == 1 && !MyShowsFile.Name(group[0].name).isQualified
            let pairs = rest.flatMap { title in found.map { (title, $0) } }.filter { title, own in
                // A film and its remake.
                if !title.isSeries, title.minutes > 0, own.minutes > 0, abs(title.minutes - own.minutes) > 5 { return false }
                return isSure || !common(own, title).isEmpty
            }
            for (title, own) in pairs where pairs.count(where: { $0.0.id == title.id }) == 1 && pairs.count(where: { $0.1.id == own.id }) == 1 {
                same[title.id] = own.id
                taken.insert(own.id)
            }
        }

        // By the episodes: the original name isn't known.
        var index: [Line: [Int]] = [:]
        for (number, title) in imported.enumerated() where title.isSeries && same[title.id] == nil {
            for line in title.lines { index[line, default: []].append(number) }
        }
        let lastDay = imported.lazy.flatMap(\.lines).map(\.day).max() ?? 0
        var owners: [Int: [String]] = [:]
        for own in journal where own.isSeries && own.original == nil && !taken.contains(own.id) {
            var items: [Int: Set<String>] = [:]
            for line in own.lines {
                for day in line.day - 1 ... line.day + 1 {
                    for number in index[Line(item: line.item, day: day)] ?? [] { items[number, default: []].insert(line.item) }
                }
            }
            // Another that shares even two of them makes it a guess.
            guard items.count(where: { $0.value.count > 1 }) == 1, let (number, common) = items.first(where: { $0.value.count > 1 }), common.count >= enough else { continue }
            let title = imported[number]
            // Most of what was watched here by the time of the file is in it.
            let known = Set(own.lines.filter { $0.day <= lastDay + 1 }.map(\.item))
            guard common.count * 2 >= known.count else { continue }
            // Whole seasons marked in one go have any episode on that day.
            let days = Set(own.lines.filter { common.contains($0.item) }.map(\.day))
            let around = title.lines.count { line in days.contains { isNear($0, line.day) } }
            guard around <= common.count * 2 else { continue }
            if title.minutes > 0, own.minutes > 0, !(0.6 ... 1.6).contains(own.minutes / title.minutes) { continue }
            owners[number, default: []].append(own.id)
        }
        for (number, ids) in owners where ids.count == 1 { same[imported[number].id] = ids[0] }
        return same
    }

    private static func common(_ own: Title, _ title: Title) -> Set<Line> {
        own.lines.filter { line in (line.day - 1 ... line.day + 1).contains { title.lines.contains(Line(item: line.item, day: $0)) } }
    }
}
