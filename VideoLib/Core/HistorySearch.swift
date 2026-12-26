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

    private let words: [String]
    private let joined: String

    /// nil: nothing to look for.
    init?(_ query: String) {
        words = Self.words(query)
        joined = words.joined()
        if words.isEmpty { return nil }
    }

    /// Not without the episode's own name.
    func finds(_ episode: Words, of title: Words) -> Bool {
        finds(episode) || words.allSatisfy { title.text.contains($0) || episode.text.contains($0) }
    }

    /// Also a name written together: «seawolf» for «Sea-Wolf».
    func finds(_ words: Words) -> Bool {
        self.words.allSatisfy(words.text.contains) || joined.count >= 4 && words.joined.contains(joined)
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "ё", with: "е")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
