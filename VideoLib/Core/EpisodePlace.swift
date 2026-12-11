import Foundation

/// КиноЗал: a season and an episode by number, as the site writes them («2 сезон 5 серия»), in the order they're
/// watched.
struct EpisodePlace: Hashable, Comparable, Sendable {
    let season: Int
    let episode: Int

    init(season: Int, episode: Int) {
        self.season = season
        self.episode = episode
    }

    /// From a line with both in it: «1 сезон 7 серия (Дубляж)».
    init?(_ text: String) {
        guard let match = text.firstMatch(of: #/(\d+)\s*сезон\s*(\d+)\s*серия/#.ignoresCase()),
              let season = Int(match.1), let episode = Int(match.2)
        else { return nil }
        self.init(season: season, episode: episode)
    }

    /// From a text for each: «(2 сезон)», «5 серия»; the first number of each counts.
    init?(season: String, episode: String) {
        guard let season = Self.firstNumber(season), let episode = Self.firstNumber(episode) else { return nil }
        self.init(season: season, episode: episode)
    }

    static func < (lhs: EpisodePlace, rhs: EpisodePlace) -> Bool {
        (lhs.season, lhs.episode) < (rhs.season, rhs.episode)
    }

    private static func firstNumber(_ text: String) -> Int? {
        text.firstMatch(of: #/\d+/#).flatMap { Int($0.output) }
    }
}
