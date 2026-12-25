import Foundation

/// What the file has of a title, to tell which one on the site it is. Free of the app, so `scripts/tests` can check it.
struct InFile: Equatable, Sendable {
    struct Episode: Sendable {
        let season: String
        /// Empty: a special without a number.
        let episode: String
        var name = ""
        let day: Date?
    }

    /// In short: the seasons, how many episodes, the last of them and its day.
    let summary: String
    /// Every season with its episodes; empty for a film.
    let seasons: String

    /// «Фильм, 102 мин · просмотрен 5 мая 2023».
    static func film(minutes: Double, day: Date?) -> InFile {
        let what = ["Фильм", minutes > 0 ? "\(Int(minutes.rounded())) мин" : nil].compactMap { $0 }.joined(separator: ", ")
        return InFile(summary: [what, day.map { "просмотрен \(ReleaseDay.full($0))" }].compactMap { $0 }.joined(separator: " · "), seasons: "")
    }

    /// `episodes`: an empty number is a special's.
    static func series(_ episodes: [Episode], minutes: Double) -> InFile {
        var numbers: [Int: Set<Int>] = [:]
        var days: [Int: [Date]] = [:]
        var specials: [Episode] = []
        for line in episodes {
            guard let season = Int(line.season), let episode = Int(line.episode) else {
                specials.append(line)
                continue
            }
            numbers[season, default: []].insert(episode)
            if let day = line.day { days[season, default: []].append(day) }
        }
        let known = numbers.keys.sorted()
        let count = numbers.values.reduce(0) { $0 + $1.count }
        let last = ImportSyncRule.last(episodes.map { ($0.season, $0.episode) })
        let latest = last.flatMap { last in episodes.first { Int($0.season) == last.season && Int($0.episode) == last.episode } }
        let parts: [String?] = [
            known.isEmpty ? nil : known.count == 1 ? "\(known[0]) сезон" : "\(ranges(known)) сезоны",
            count > 0 ? count.counted("серия", "серии", "серий") : nil,
            !specials.isEmpty ? specials.count.counted("спецвыпуск", "спецвыпуска", "спецвыпусков") : nil,
            minutes > 0 ? "по \(Int(minutes.rounded())) мин" : nil,
        ]
        let ending = last.map { "последняя: \($0.season) сезон, \($0.episode) серия" + (latest.flatMap { $0.name.isEmpty ? nil : " «\($0.name)»" } ?? "") + (latest?.day.map { ", \(ReleaseDay.full($0))" } ?? "") }
        return InFile(
            summary: [parts.compactMap { $0 }.joined(separator: ", "), ending ?? ""].filter { !$0.isEmpty }.joined(separator: " · "),
            seasons: (known.map { season in
                [SiteSeasons.Season(season, numbers[season] ?? []).text, span(days[season] ?? [])].compactMap { $0 }.joined(separator: ", ")
            } + (specials.isEmpty ? [] : ["Спецвыпуски: " + specials.map { $0.name.isEmpty ? "\($0.season) сезон, без названия" : "«\($0.name)»" }.joined(separator: ", ")])).joined(separator: "\n")
        )
    }

    /// «3 марта 2024 – 20 мая 2024»; one day is one.
    private static func span(_ days: [Date]) -> String? {
        guard let first = days.min(), let last = days.max() else { return nil }
        let (from, to) = (ReleaseDay.full(first), ReleaseDay.full(last))
        return from == to ? from : "\(from) – \(to)"
    }

    /// Of the site's episodes, the one as far from the beginning as the file's last: a guess, for numbering that goes on
    /// through the seasons or begins anew in each. nil when the file has gaps, or the site has fewer.
    static func sameByOrder(_ file: [EpisodePlace], on site: [EpisodePlace]) -> EpisodePlace? {
        let (file, site) = (Set(file).sorted(), Set(site).sorted())
        guard !file.isEmpty, file.count <= site.count, file[0].season == 1 else { return nil }
        for (before, place) in zip([EpisodePlace(season: 1, episode: 0)] + file, file) {
            let isNext = place.season == before.season ? place.episode == before.episode + 1 : place.season == before.season + 1 && (place.episode == 1 || place.episode == before.episode + 1)
            guard isNext else { return nil }
        }
        return site[file.count - 1]
    }

    /// «1–3, 5».
    static func ranges(_ numbers: [Int]) -> String {
        var runs: [ClosedRange<Int>] = []
        for number in numbers {
            if let last = runs.last, last.upperBound + 1 == number { runs[runs.count - 1] = last.lowerBound ... number } else { runs.append(number ... number) }
        }
        return runs.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)–\($0.upperBound)" }.joined(separator: ", ")
    }
}

/// The seasons and episodes a title has on the site, as they were when last seen.
struct SiteSeasons: Codable, Equatable, Sendable {
    struct Season: Codable, Equatable, Sendable {
        let number: Int
        /// «1–12».
        let episodes: String
        let count: Int

        init(_ number: Int, _ episodes: Set<Int>) { (self.number, self.episodes, count) = (number, InFile.ranges(episodes.sorted()), episodes.count) }

        /// «2 сезон: 1–12 (12 серий)».
        var text: String { "\(number) сезон: \(episodes) (\(count.counted("серия", "серии", "серий")))" }
    }

    let seasons: [Season]
    /// All the voice-overs were looked through; nil: only one, by an earlier build.
    let isWhole: Bool?

    /// What the seasons are said to be.
    var title: String { isWhole == true ? "На сайте" : "В просмотренных озвучках" }

    init(_ places: [EpisodePlace], isWhole: Bool? = nil) {
        self.isWhole = isWhole
        seasons = Dictionary(grouping: places, by: \.season).map { Season($0.key, Set($0.value.map(\.episode))) }.sorted { $0.number < $1.number }
    }

    /// The seasons of a schedule that has come to them: «1 сезон 2 серия», «26 ноября 2025».
    static func out(_ schedule: [(title: String, day: String)], now: Date) -> Set<Int> {
        Set(schedule.compactMap { item in ReleaseDay.parse(item.day).flatMap { $0 <= now ? EpisodePlace(item.title)?.season : nil } })
    }

    /// «1 сезон, 24 серии».
    var summary: String {
        guard let first = seasons.first else { return "серий нет" }
        let count = seasons.reduce(0) { $0 + $1.count }
        return "\(seasons.count == 1 ? "\(first.number) сезон" : "\(InFile.ranges(seasons.map(\.number))) сезоны"), \(count.counted("серия", "серии", "серий"))"
    }

    var text: String { seasons.map(\.text).joined(separator: "\n") }
}
