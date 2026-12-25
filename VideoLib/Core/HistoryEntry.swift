import Foundation

/// What «История» shows on one line: a film, an episode, or all the episodes of a series seen that day.
struct HistoryEntry<Item: HistoryItem>: Identifiable {
    /// The same while it's of the same series and day.
    let id: String
    /// In the order they were watched.
    let items: [Item]

    var isGroup: Bool { items.count > 1 }

    /// A day's lines, the latest first: a series stands where its latest episode is.
    static func all(_ day: HistoryDay<Item>) -> [HistoryEntry] {
        var order: [String] = []
        var groups: [String: [Item]] = [:]
        for item in day.items {
            let key = "\(item.titleId)|\(item.season.isEmpty && item.episode.isEmpty)"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(item)
        }
        return order.map { key in
            let items = (groups[key] ?? []).enumerated().sorted { lhs, rhs in
                if lhs.element.end != rhs.element.end { return lhs.element.end < rhs.element.end }
                if let left = lhs.element.place, let right = rhs.element.place, left != right { return left < right }
                return lhs.offset < rhs.offset
            }.map(\.element)
            return HistoryEntry(id: "\(key)|\(Int(day.id.timeIntervalSince1970))", items: items)
        }
    }

    /// «2 сезон, серии 3–10 · Озвучка», «1 сезон: 10–12 · 2 сезон: 1–3». A voice-over is named when it's the only one.
    var text: String {
        let voices = Set(items.map(\.voiceName))
        return [HistoryText.episodes(items.map { ($0.season, $0.episode) }), voices.count == 1 ? voices.first : nil].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// «8 серий · 14:52–21:31»; no time when one of them hasn't any.
    func facts(_ calendar: Calendar = .current) -> String {
        let count = items.count.counted("серия", "серии", "серий")
        guard items.allSatisfy(\.hasTime), let first = items.first?.end, let last = items.last?.end else { return count }
        let (from, to) = (HistoryText.time(first, calendar), HistoryText.time(last, calendar))
        return "\(count) · \(from == to ? from : "\(from)–\(to)")"
    }
}

extension HistoryEntry: Sendable where Item: Sendable {}

enum HistoryText {
    /// Runs of episodes named in a line; what's more is left to its list.
    static let mostRuns = 6

    static func time(_ date: Date, _ calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// «2 сезон», or a name as it is.
    static func numbered(_ name: String, _ word: String) -> String { name.first?.isNumber == true ? "\(name) \(word)" : name }

    static func episodes(_ episodes: [(season: String, episode: String)]) -> String {
        let seasons = Dictionary(grouping: episodes, by: \.season).sorted { (Int($0.key) ?? .max, $0.key) < (Int($1.key) ?? .max, $1.key) }
        var left = mostRuns
        var parts: [(season: String, runs: [String], specials: Int)] = []
        var isCut = false
        for (season, episodes) in seasons {
            guard left > 0 else { isCut = true; break }
            let runs = ranges(episodes.compactMap { Int($0.episode) }) + Set(episodes.map(\.episode).filter { !$0.isEmpty && Int($0) == nil }).sorted()
            if runs.count > left { isCut = true }
            parts.append((season, Array(runs.prefix(left)), episodes.count(where: \.episode.isEmpty)))
            left -= runs.count
        }
        let texts = parts.map { season, runs, specials in
            let list = runs.joined(separator: ", ")
            let special = specials == 0 ? nil : specials == 1 ? "спецвыпуск" : specials.counted("спецвыпуск", "спецвыпуска", "спецвыпусков")
            if parts.count > 1 { return "\(numbered(season, "сезон")): \([list, special].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))" }
            let isOne = Int(list) != nil
            return [numbered(season, "сезон"), list.isEmpty ? nil : isOne ? "\(list) серия" : "серии \(list)", special].compactMap { $0 }.joined(separator: ", ")
        }
        return texts.joined(separator: " · ") + (isCut ? "…" : "")
    }

    /// «3», «5–10».
    static func ranges(_ numbers: [Int]) -> [String] {
        var runs: [ClosedRange<Int>] = []
        for number in Set(numbers).sorted() {
            if let last = runs.last, last.upperBound + 1 == number { runs[runs.count - 1] = last.lowerBound ... number } else { runs.append(number ... number) }
        }
        return runs.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)–\($0.upperBound)" }
    }
}
