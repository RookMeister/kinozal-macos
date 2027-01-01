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

/// What was asked of the site a moment before the app was closed isn't asked again when it's opened.
enum Relaunch {
    /// Home's first shelf.
    static let shelf: TimeInterval = 30 * 60

    /// One from the future: the clock was set back since.
    static func isRecent(_ came: Date?, for lifetime: TimeInterval, now: Date) -> Bool {
        guard let came else { return false }
        return came <= now && now.timeIntervalSince(came) < lifetime
    }
}
