import Foundation
import Synchronization

/// Background page loads (the banner's titles, the schedules, the library) at a person's pace: one at a time, with an uneven
/// pause between them, instead of a burst of pages in a second.
enum BrowsePace {
    private static let line = Mutex(PaceLine())

    /// Waits like someone moving on to the next page: 1.5–4 s after the last one, whoever asked for it. Throws on cancellation.
    static func next() async throws {
        let gap = Double.random(in: 1.5 ... 4)
        try await Task.sleep(for: .seconds(line.withLock { $0.wait(gap: gap, now: ProcessInfo.processInfo.systemUptime, isAfterNow: true) }))
    }
}

/// Requests to the site leave one after another, not all at once: a burst at launch may have the whole home network cut off
/// from it for a while.
enum SitePace {
    /// Connections to one server at a time, the pictures' too (the system's own limit is 6): it's new connections that get cut off.
    static let connections = 2
    private static let gap = 0.3
    private static let line = Mutex(PaceLine())

    /// How long this request waits for its turn.
    static func turn() -> Double {
        line.withLock { $0.wait(gap: gap, now: ProcessInfo.processInfo.systemUptime) }
    }
}
