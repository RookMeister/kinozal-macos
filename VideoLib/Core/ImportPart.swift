import Foundation

/// A part of a series of the file that is a title of its own on the site: a season with a card of its own, or an episode
/// that is a film there. Said by hand; from then on it's an imported title like the others. Kept, so that another file is
/// split the same way. Free of the app, so `scripts/tests` can check it.
struct ImportPart: Codable, Equatable, Sendable {
    /// The series' key in the file.
    let parent: String
    /// The season in the file.
    let season: String
    /// The episode's key in the file, when it's a film on the site; nil: the whole season.
    let line: String?
    /// As the site calls it.
    let name: String
    /// Of the film, as its page says.
    var minutes: Double?
    /// The season is this one in its card; nil: not known until the card is read.
    var toSeason: Int?
    /// How much less the numbers there are: the file may go on counting through the seasons.
    var shift = 0
    /// All the seasons, one after another in the page's only one; `season` is «*» then.
    var run: [SeasonPick]?

    static let all = "*"

    var id: String { "part|\(line ?? "\(parent)|\(season)")" }
    var isFilm: Bool { line != nil }

    /// Whose this episode of the file is. An episode linked by itself is no longer its season's.
    static func of(_ key: String, _ parent: String, _ season: String, among parts: [ImportPart]) -> ImportPart? {
        parts.first { $0.line == key } ?? parts.first { $0.line == nil && $0.parent == parent && $0.takes(key, season) }
    }

    /// Of its series, whether this episode is the part's.
    func takes(_ key: String, _ season: String) -> Bool {
        if let line { return line == key }
        return run.map { $0.contains { $0.season == season } } ?? (self.season == season)
    }

    /// The numbers an episode has in the file, by its key (see `MyShowsFile`).
    static func origin(_ key: String, _ parent: String) -> (season: String, episode: String)? {
        guard key.hasPrefix(parent + "|") else { return nil }
        let parts = key.dropFirst(parent.count + 1).split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return nil }
        // «3#2»: the same episode for the second time.
        return (String(parts[0]), String(parts[1].prefix { $0 != "#" }))
    }

    /// The site's numbers of an episode of the file.
    func onSite(_ season: String, _ episode: String) -> (season: String, episode: String) {
        if let run {
            guard let own = run.first(where: { $0.season == season }) else { return (season, episode) }
            return ("\(own.toSeason)", Int(episode).map { "\($0 - own.shift)" } ?? episode)
        }
        guard !isFilm, let toSeason else { return (season, episode) }
        return ("\(toSeason)", Int(episode).map { "\($0 - shift)" } ?? episode)
    }

    /// And back.
    func inFile(_ season: String, _ episode: String) -> (season: String, episode: String) {
        guard !isFilm, toSeason != nil else { return (season, episode) }
        return (self.season, Int(episode).map { "\($0 + shift)" } ?? episode)
    }

    /// The file's last is this one on the site.
    func numbered(_ last: EpisodePlace, as place: EpisodePlace) -> ImportPart {
        var part = self
        if let run {
            part.run = run.map { SeasonPick(season: $0.season, toSeason: place.season, shift: $0.shift + last.episode - place.episode) }
            part.toSeason = place.season
            return part
        }
        // `last` as it is now, which may be numbered already.
        (part.toSeason, part.shift) = (place.season, last.episode + (toSeason == nil ? 0 : shift) - place.episode)
        return part
    }

    /// Linked by hand to a season of another number, while the site has the very one: an earlier build saw one voice-over only.
    static func doubt(_ inFile: Int?, linked: Int?, there: [Int]) -> String? {
        guard let inFile, let linked, inFile != linked, there.contains(inFile) else { return nil }
        return "Проверьте сезон: в файле \(inFile), связан с \(linked), а на сайте есть и \(inFile)."
    }

    /// Where the season is in its card: in the only season there, or in that of its number. The episodes have the same
    /// numbers, or go in the same order from the first. nil: they don't fit, the person has to say.
    static func numbering(_ episodes: [Int], season: Int?, on site: [EpisodePlace]) -> (season: Int, shift: Int)? {
        let seasons = Set(site.map(\.season))
        guard let first = episodes.min(), let last = episodes.max(),
              let there = seasons.count == 1 ? seasons.first : season.flatMap({ seasons.contains($0) ? $0 : nil })
        else { return nil }
        let numbers = Set(site.filter { $0.season == there }.map(\.episode))
        // A later season, and far more episodes there: they may be all the seasons in one.
        if let season, season > 1, season != there, numbers.count >= last * 2 { return nil }
        if numbers.contains(last) { return (there, 0) }
        return first > 1 && numbers.contains(last - first + 1) ? (there, first - 1) : nil
    }
}

/// Which season of a page a season of the file is, when the page has several, or numbers them otherwise: the file may have
/// two series where the site has one of two seasons.
struct SeasonPick: Codable, Equatable, Sendable {
    /// Of the file, with the numbers of its episodes.
    struct Season: Equatable, Sendable {
        let season: String
        let episodes: [Int]
    }

    let season: String
    let toSeason: Int
    let shift: Int

    /// The episodes have these numbers there, or go in order from the first. Otherwise the last one has to be shown.
    static func shift(_ episodes: [Int], in season: Int, on site: [EpisodePlace]) -> Int? {
        ImportPart.numbering(episodes, season: season, on: site.filter { $0.season == season })?.shift
    }

    /// What it will be on the site.
    static func places(_ episodes: [Int], in season: Int, on site: [EpisodePlace]) -> Set<EpisodePlace> {
        let shift = shift(episodes, in: season, on: site) ?? 0
        return Set(episodes.map { EpisodePlace(season: season, episode: $0 - shift) })
    }

    /// Needn't be asked: the season of the same number, or the only one there. Not when another title of the file has it.
    static func initial(_ own: Season, on site: [EpisodePlace], taken: Set<EpisodePlace>) -> Int? {
        let seasons = Set(site.map(\.season))
        let same = Int(own.season).flatMap { seasons.contains($0) ? $0 : nil }
        guard let season = same ?? ImportPart.numbering(own.episodes, season: Int(own.season), on: site)?.season, shift(own.episodes, in: season, on: site) != nil else { return nil }
        return taken.isDisjoint(with: places(own.episodes, in: season, on: site)) ? season : nil
    }

    /// A hint: the only free season with as many episodes.
    static func likely(_ own: Season, on site: [EpisodePlace], taken: Set<EpisodePlace>) -> Int? {
        let fit = Dictionary(grouping: site, by: \.season).filter { season, places in
            Set(places).count == Set(own.episodes).count && taken.isDisjoint(with: places) && shift(own.episodes, in: season, on: site) != nil
        }
        return fit.count == 1 ? fit.first?.key : nil
    }

    /// The file has several seasons, the page one, with its episodes numbered through: which are which. nil when it isn't
    /// clear: a gap in the file, or more episodes in it than there.
    static func run(_ seasons: [Season], on site: [EpisodePlace]) -> [SeasonPick]? {
        let own = seasons.compactMap { season in Int(season.season).flatMap { $0 > 0 ? (number: $0, season: season.season, episodes: Set(season.episodes).sorted()) : nil } }.sorted { $0.number < $1.number }
        let there = Set(site.map(\.episode)).sorted()
        guard own.count > 1, own.map(\.number) == Array(1 ... own.count), let toSeason = site.first?.season, site.allSatisfy({ $0.season == toSeason }),
              there == Array(1 ... max(1, there.count)) else { return nil }
        var passed = 0
        var picks: [SeasonPick] = []
        for (_, season, episodes) in own {
            guard let first = episodes.first, let last = episodes.last, last - first + 1 == episodes.count, first == 1 || first == passed + 1 else { return nil }
            picks.append(SeasonPick(season: season, toSeason: toSeason, shift: first == 1 ? -passed : 0))
            passed += episodes.count
        }
        return passed <= there.count ? picks : nil
    }

    /// nil: the page is what the title is as a whole, with the same numbers. A season the site doesn't have at all is no
    /// reason to take it apart.
    static func made(_ picked: [String: Int], _ seasons: [Season], on site: [EpisodePlace]) -> [SeasonPick]? {
        let there = Set(site.map(\.season))
        let made = seasons.compactMap { own in picked[own.season].map { SeasonPick(season: own.season, toSeason: $0, shift: shift(own.episodes, in: $0, on: site) ?? 0) } }
        let isWhole = made.allSatisfy { Int($0.season) == $0.toSeason && $0.shift == 0 }
            && seasons.allSatisfy { own in picked[own.season] != nil || !(Int(own.season).map(there.contains) ?? false) }
        return isWhole ? nil : made
    }

    /// The linked title whose name this one's goes on from: «Name: Second part» after «Name».
    static func beginning(_ name: String, among linked: [(id: String, name: String)]) -> String? {
        let own = MyShowsFile.Name(name).base.lowercased()
        return linked.filter { title in
            let start = MyShowsFile.Name(title.name).base.lowercased()
            guard start.count >= 4, own.count > start.count, own.hasPrefix(start) else { return false }
            let next = own[own.index(own.startIndex, offsetBy: start.count)]
            return !next.isLetter && !next.isNumber
        }.max { $0.name.count < $1.name.count }?.id
    }
}

/// A card of the search for one season: «Name [ТВ-2]».
struct SeasonCard: Codable, Equatable, Sendable {
    let number: Int
    let titleId: String
    let path: String
    let poster: String
    let name: String
    /// «2011, США, Драмы».
    let details: String

    /// The name without the mark, and the number in it. «[ТВ-3, часть 2]» isn't a season's: no number.
    static func read(_ name: String) -> (base: String, number: Int?, isMarked: Bool) {
        guard let match = name.firstMatch(of: #/\s*\[\s*[TtТт][VvВв]\s*[-‐‑–—−]?\s*(\d{1,2})\s*([^\]]*)\]/#) else { return (name, nil, false) }
        let rest = match.2.trimmingCharacters(in: .whitespaces)
        return (name.replacingCharacters(in: match.range, with: "").trimmingCharacters(in: .whitespaces), rest.isEmpty ? Int(match.1) : nil, true)
    }

    /// A page marked as a later season's isn't what a file that ends in another season means: its numbers may be the same.
    static func fits(_ page: String, last: EpisodePlace?) -> Bool {
        guard let last, let number = read(page).number, number > 1 else { return true }
        return last.season == number
    }

    struct Found: Sendable {
        let titleId: String
        let path: String
        let poster: String
        let name: String
        let details: String
    }

    /// The cards of one name, at least one of them marked. The first may have no mark. Two of one number: neither.
    static func groups(_ found: [Found]) -> [[SeasonCard]] {
        var order: [String] = []
        var named: [String: [(card: SeasonCard, isMarked: Bool)]] = [:]
        var marked: Set<String> = []
        for card in found {
            let (base, number, isMarked) = read(card.name)
            let key = MyShowsFile.plain(base)
            guard !key.isEmpty else { continue }
            if isMarked { marked.insert(key) }
            guard let number = number ?? (isMarked ? nil : 1) else { continue }
            if named[key] == nil { order.append(key) }
            named[key, default: []].append((SeasonCard(number: number, titleId: card.titleId, path: card.path, poster: card.poster, name: card.name, details: card.details), isMarked))
        }
        return order.filter(marked.contains).map { key in
            let cards = named[key] ?? []
            return Dictionary(grouping: cards, by: \.card.number).values.compactMap { same in
                let sure = same.filter(\.isMarked)
                return sure.count == 1 ? sure[0].card : same.count == 1 ? same[0].card : nil
            }.sorted { $0.number < $1.number }
        }.filter { !$0.isEmpty }
    }

    /// The group that is this title: by the card's name, or by the names on a page of it that was read.
    static func of(_ name: String, _ found: [Found], pages: [(id: String, names: [String?])]) -> [SeasonCard] {
        let base = MyShowsFile.Name(name).base
        return groups(found).first { group in
            group.contains { MyShowsFile.isName(base, among: read($0.name).base) }
                || pages.contains { page in group.contains { $0.titleId == page.id } && page.names.contains { MyShowsFile.isName(base, among: $0.map { read($0).base }) } }
        } ?? []
    }

    /// The seasons of the file that have a card.
    static func pairs(_ seasons: [String], _ cards: [SeasonCard]) -> [(season: String, card: SeasonCard)] {
        seasons.compactMap { season in cards.first { $0.number == Int(season) }.map { (season, $0) } }
    }
}

extension MyShowsFile {
    /// The parts said by hand become titles of their own.
    mutating func split(_ parts: [ImportPart]) {
        guard !parts.isEmpty else { return }
        let parents = Dictionary(titles.map { ($0.key, $0) }) { first, _ in first }
        var lines: [String: [Episode]] = [:]
        change { line in
            guard let part = ImportPart.of(line.key, line.titleKey, line.season, among: parts) else { return }
            lines[part.id, default: []].append(line)
            line.titleKey = part.id
            (line.season, line.episode) = part.onSite(line.season, line.episode)
        }
        add(parts.compactMap { part in
            guard let own = lines[part.id], let first = own.first, let parent = parents[part.parent] else { return nil }
            return Title(
                key: part.id, isSeries: !part.isFilm, name: part.name, status: parent.status, rating: part.isFilm ? first.rating : parent.rating,
                minutes: part.minutes ?? parent.minutes, left: nil, day: part.isFilm ? first.day : ""
            )
        })
    }
}
