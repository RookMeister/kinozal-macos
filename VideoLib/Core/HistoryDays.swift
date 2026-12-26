import Foundation

/// A line of «История», as much of it as the list's rules need. Free of the app, so `scripts/tests` can check them.
protocol HistoryItem {
    var titleId: String { get }
    /// Empty for a film.
    var season: String { get }
    var episode: String { get }
    /// The voice-over; empty when it isn't known.
    var voiceName: String { get }
    var end: Date { get }
    /// The time of day is known, not only the day.
    var hasTime: Bool { get }
}

extension HistoryItem {
    var place: EpisodePlace? { EpisodePlace(season: season, episode: episode) }
}

/// What was watched on a day, the latest first.
struct HistoryDay<Item: HistoryItem>: Identifiable {
    /// Its start.
    let id: Date
    let items: [Item]

    /// The day a viewing ended. `items`: the latest first; those of a day keep their order.
    static func all(_ items: [Item], calendar: Calendar = .current) -> [HistoryDay] {
        Dictionary(grouping: items) { calendar.startOfDay(for: $0.end) }
            .map { HistoryDay(id: $0.key, items: $0.value) }
            .sorted { $0.id > $1.id }
    }
}

/// Which days are folded. All are open at first.
struct HistoryFolds: Equatable {
    private var folded: Set<Date> = []
    /// While the list is narrowed down, what's found is in sight at first; the days folded before come back after it.
    private var foldedHere: Set<Date> = []
    private(set) var isNarrowed = false

    func isOpen(_ day: Date) -> Bool { !(isNarrowed ? foldedHere : folded).contains(day) }

    mutating func toggle(_ day: Date) {
        if isNarrowed { foldedHere.formSymmetricDifference([day]) } else { folded.formSymmetricDifference([day]) }
    }

    /// Another filter, or none.
    mutating func narrow(_ isNarrowed: Bool) { (self.isNarrowed, foldedHere) = (isNarrowed, []) }
}

extension HistoryDay: Sendable where Item: Sendable {}
