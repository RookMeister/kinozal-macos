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

    // Read by hand, not by a regular expression: the library and a title's page read hundreds of these in a row, on the
    // main thread.

    /// From a line with both in it: «1 сезон 7 серия (Дубляж)».
    init?(_ text: String) {
        var rest = text[...]
        while let start = rest.firstIndex(where: \.isDigit) {
            rest = rest[start...]
            var line = rest
            if let season = Self.takeNumber(&line), Self.takeWord("сезон", &line), let episode = Self.takeNumber(&line), Self.takeWord("серия", &line) {
                self.init(season: season, episode: episode)
                return
            }
            rest = rest.drop(while: \.isDigit)
        }
        return nil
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
        Int(text.drop { !$0.isDigit }.prefix(while: \.isDigit))
    }

    /// The number the line begins with, and the spaces after it.
    private static func takeNumber(_ line: inout Substring) -> Int? {
        let digits = line.prefix(while: \.isDigit)
        line = line[digits.endIndex...].drop(while: \.isWhitespace)
        return Int(digits)
    }

    /// The same with a word, whatever its case.
    private static func takeWord(_ word: String, _ line: inout Substring) -> Bool {
        let start = line.prefix(word.count)
        guard start.lowercased() == word else { return false }
        line = line[start.endIndex...].drop(while: \.isWhitespace)
        return true
    }
}

extension Character {
    /// 0–9.
    var isDigit: Bool { isASCII && isNumber }
}
