import Foundation

/// What a report from the player means for the journal of viewings, given the last viewing of the same film or episode.
/// Free of the database, so `scripts/tests` can check it.
enum ViewingRule {
    struct Last: Equatable, Sendable {
        var endedAt: Date
        var position: Double
        var finished: Bool
        /// Put there from the site's list: a day, with no time.
        var isFromSite: Bool
    }

    enum Step: Equatable, Sendable {
        /// A new viewing.
        case start
        /// The last one goes on.
        case resume
        /// The site's line for today is this very viewing: the player knows it better.
        case replace
        /// Back in one already watched, soon after: the viewing stands, only where it was left moves.
        case look
        /// Too little for a viewing: only where it was left is kept.
        case glance
        case ignore
    }

    /// Shorter than this is only a look.
    static let least: Double = 30
    /// Where something was left counts from here.
    static let leastPlace: Double = 10

    static func step(last: Last?, position: Double, duration: Double, finished: Bool, now: Date, calendar: Calendar = .current) -> Step {
        guard finished || position >= least else {
            guard position >= leastPlace else { return .ignore }
            // Over from the start in one left partway: it's left here now.
            return last == nil ? .glance : last?.finished == false ? .resume : .ignore
        }
        guard let last else { return .start }
        if last.isFromSite, calendar.isDate(last.endedAt, inSameDayAs: now) { return .replace }
        // Another day's stands: what's watched here is a viewing of its own.
        if last.isFromSite { return .start }
        guard last.finished else {
            // Closed after a long pause: nothing more was watched, so it ended when it was paused.
            return finished || abs(position - last.position) >= 2 ? .resume : .ignore
        }
        // Watched already. Near its start: again. Otherwise the credits still running, or a look back at a scene;
        // long after, it's another viewing that went on from the middle.
        if !finished, position <= duration * 0.2 { return .start }
        return now.timeIntervalSince(last.endedAt) > max(duration, 6 * 3600) ? .start : .look
    }

    /// A place that says «watched»: in the credits, or marked by hand.
    static let watched = Double.greatestFiniteMagnitude
    /// The last seconds count as the credits.
    static let credits: Double = 90

    /// Where to go on from: seconds in, `watched`, or nil for the start (at the end, with the mark taken off).
    static func place(position: Double, duration: Double, finished: Bool) -> Double? {
        let isAtEnd = duration <= 0 || position >= duration - credits
        if finished, isAtEnd { return watched }
        return position > 0 && (duration <= 0 || !isAtEnd) ? position : nil
    }
}
