import Foundation

/// A film or an episode is one line of «История», wherever it's known from: this app, the site's list or a file. Free of the
/// app, so `scripts/tests` can check it.
enum OneViewing {
    /// Where a line comes from, the one that stands first.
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
        /// From a file, and stands before the site's.
        var isOverSite = false

        fileprivate var rank: Int { source == .here ? 0 : source == .file && isOverSite ? 1 : source == .site ? 2 : 3 }
    }

    /// Which of these stand, by their places, however far apart the days are.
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

    /// In «Итоги»: the file's length on the day of the line that stands. nil: watched to the end here, so it's counted. Of
    /// one left half-way here, the rest. `plays`: what was watched here of it.
    static func counted(minutes: Double, stands: Entry, plays: [(finished: Bool, seconds: Double)]) -> (end: Date, seconds: Double)? {
        guard !plays.contains(where: \.finished) else { return nil }
        return (stands.end, max(0, minutes * 60 - (plays.map(\.seconds).max() ?? 0)))
    }
}
