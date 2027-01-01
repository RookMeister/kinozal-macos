import Foundation

/// Turns at least a gap apart. On its own (Foundation only) so scripts/tests can check it.
struct PaceLine: Equatable, Sendable {
    /// The last turn given out.
    private var last: Double?

    /// Seconds from `now` to the next turn, which is taken. `isAfterNow`: the gap goes before the first one too.
    mutating func wait(gap: Double, now: Double, isAfterNow: Bool = false) -> Double {
        let turn = max(now + (isAfterNow ? gap : 0), last.map { $0 + gap } ?? now)
        last = turn
        return turn - now
    }
}
