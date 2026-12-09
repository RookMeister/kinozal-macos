import Foundation

/// Background page loads (the banner's titles, «Далее»'s pictures, posters for new episodes) at a person's pace: one
/// at a time, with an uneven pause between them, instead of a burst of pages in a second.
enum BrowsePace {
    /// Waits like someone moving on to the next page: 1.5–4 s, never the same twice. Throws on cancellation.
    static func next() async throws {
        try await Task.sleep(for: .milliseconds(Int.random(in: 1500 ... 4000)))
    }
}
