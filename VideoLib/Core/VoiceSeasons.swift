import Foundation

/// The seasons a series has in one voice-over. The site tells them only one voice-over at a time, so they're kept between
/// launches (see `VoiceSeasons+Kept.swift`) and few are asked for. On its own (Foundation only) so scripts/tests can
/// check it.
struct VoiceSeasons: Codable, Hashable, Sendable {
    struct Season: Codable, Hashable, Sendable {
        let id: String
        /// «2», or the site's own name for it.
        let name: String
    }

    let seasons: [Season]
    /// When the site said so.
    let readAt: Date

    /// Days before a voice-over is asked about again: seasons come rarely, and choosing it reads it anew anyway.
    private static let keptDays = 7.0

    func has(_ seasonId: String) -> Bool { seasons.contains { $0.id == seasonId } }

    /// «сезон 3», «сезоны 1–17, 20–21», «сезоны 1–2, Спецвыпуски»; nil: there are none.
    var text: String? {
        let numbers = Set(seasons.compactMap { Int($0.name) }).sorted()
        let named = seasons.map(\.name).filter { Int($0) == nil && !$0.isEmpty }

        var ranges: [ClosedRange<Int>] = []
        for number in numbers {
            if let last = ranges.last, last.upperBound + 1 == number {
                ranges[ranges.count - 1] = last.lowerBound ... number
            } else {
                ranges.append(number ... number)
            }
        }
        let parts = ranges.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)–\($0.upperBound)" } + named
        guard !parts.isEmpty else { return nil }
        let word = numbers.isEmpty ? "" : numbers.count == 1 ? "сезон " : "сезоны "
        return word + parts.joined(separator: ", ")
    }

    /// Which voice-overs (by number) to ask the site about, at most `limit`, in the order given, each once: the site may
    /// list one twice, the usual and the director's cut.
    static func unread(_ actings: [String], known: [String: VoiceSeasons], limit: Int, now: Date) -> [String] {
        var seen: Set<String> = []
        let wanted = actings.filter { acting in
            guard seen.insert(acting).inserted else { return false }
            return known[acting].map { now.timeIntervalSince($0.readAt) > keptDays * 86400 } ?? true
        }
        return Array(wanted.prefix(limit))
    }

    /// The titles read last, at most `limit`: the rest aren't kept.
    static func trimmed(_ titles: [String: [String: VoiceSeasons]], limit: Int) -> [String: [String: VoiceSeasons]] {
        guard titles.count > limit else { return titles }
        let latest = titles.mapValues { $0.values.map(\.readAt).max() ?? .distantPast }
        let kept = titles.keys.sorted { (latest[$0] ?? .distantPast) > (latest[$1] ?? .distantPast) }.prefix(limit)
        return titles.filter { kept.contains($0.key) }
    }
}
