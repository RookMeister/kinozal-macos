import Foundation
import os

/// КиноЗал: when an answer of the site came and what the app had changed there by then: asked for again only once it's
/// old or something has changed since (see SiteRevision).
struct Freshness: Equatable, Sendable {
    private var came: Date?
    private var revision = 0

    mutating func renew(now: Date = .now) {
        came = now
        revision = SiteRevision.current
    }

    func isFresh(for lifetime: TimeInterval, now: Date = .now) -> Bool {
        guard let came, revision == SiteRevision.current else { return false }
        return now.timeIntervalSince(came) < lifetime
    }
}

/// The site's continue list, asked for by Home, the library and every title's page.
enum SiteList {
    /// Going back and forth between pages doesn't ask for it each time.
    static let lifetime: TimeInterval = 60

    private static let last = OSAllocatedUnfairLock(initialState: Freshness())

    /// The remembered marks (TitleMark) are what the site would say now.
    static var isFresh: Bool { last.withLock { $0.isFresh(for: lifetime) } }

    static func came() { last.withLock { $0.renew() } }
    static func forget() { last.withLock { $0 = Freshness() } }
}
