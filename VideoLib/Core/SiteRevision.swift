import os

/// КиноЗал: a count of the changes this app made on the site (a tick, a bookmark, a place saved by the player). A page
/// that shows the site's data notes it when it loads and, shown again after it moved on, asks the site anew.
enum SiteRevision {
    private static let value = OSAllocatedUnfairLock(initialState: 0)

    static var current: Int { value.withLock { $0 } }

    static func bump() { value.withLock { $0 += 1 } }
}
