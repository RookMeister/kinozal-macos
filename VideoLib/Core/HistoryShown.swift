import Foundation

/// The list as it's shown: of a kind, and what was found.
struct HistoryShown: Sendable {
    let days: [HistoryDay<HistoryLine>]
    let entries: [Date: [HistoryEntry<HistoryLine>]]
    /// The entries found by the name of an episode: they're shown opened.
    let opened: Set<String>
    let isSearch: Bool
    let counts: HistoryCounts

    init(_ lines: [HistoryLine], _ content: HistoryContent, _ search: HistorySearch?) {
        var byEpisode: Set<String> = []
        let found = search.map { search in
            // A title's answer is the same for all its lines.
            var titles: [String: Bool] = [:]
            return lines.filter { line in
                guard let names = content.names[line.titleId] else { return false }
                let isTitle = titles[line.titleId] ?? search.finds(names)
                titles[line.titleId] = isTitle
                if isTitle { return true }
                guard let caption = content.captions[line.id], search.finds(caption, of: names) else { return false }
                byEpisode.insert(line.id)
                return true
            }
        } ?? lines
        days = HistoryDay.all(found)
        entries = Dictionary(uniqueKeysWithValues: days.map { ($0.id, HistoryEntry.all($0)) })
        opened = byEpisode.isEmpty ? [] : Set(entries.values.joined().filter { $0.items.contains { byEpisode.contains($0.id) } }.map(\.id))
        isSearch = search != nil
        counts = HistoryCounts(found)
    }
}
