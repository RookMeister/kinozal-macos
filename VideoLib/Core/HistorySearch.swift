import Foundation

/// Search in «История»: words in any order, whatever their case, «ё» as «е», punctuation left out.
struct HistorySearch: Sendable {
    /// What a line is found by, made ready once: a history may have thousands of lines.
    struct Words: Sendable {
        fileprivate let text: String
        fileprivate let joined: String

        init(_ names: [String]) {
            let words = names.flatMap(HistorySearch.words)
            (text, joined) = (words.joined(separator: " "), words.joined())
        }
    }

    enum Match: Equatable, Sendable {
        case title
        /// Not without the episode's own name.
        case episode
    }

    private let words: [String]
    private let joined: String

    /// nil: nothing to look for.
    init?(_ query: String) {
        words = Self.words(query)
        joined = words.joined()
        if words.isEmpty { return nil }
    }

    func match(title: Words, episode: Words?) -> Match? {
        if isIn(title) { return .title }
        guard let episode, !episode.text.isEmpty else { return nil }
        return isIn(episode) || words.allSatisfy({ title.text.contains($0) || episode.text.contains($0) }) ? .episode : nil
    }

    /// Also a name written together: «seawolf» for «Sea-Wolf».
    private func isIn(_ words: Words) -> Bool {
        self.words.allSatisfy(words.text.contains) || joined.count >= 4 && words.joined.contains(joined)
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "ё", with: "е")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// «Найдено: 3 сериала, 1 фильм».
    static func found(series: Int, films: Int) -> String? {
        let parts = [series > 0 ? series.counted("сериал", "сериала", "сериалов") : nil, films > 0 ? films.counted("фильм", "фильма", "фильмов") : nil].compactMap { $0 }
        return parts.isEmpty ? nil : "Найдено: " + parts.joined(separator: ", ")
    }
}
