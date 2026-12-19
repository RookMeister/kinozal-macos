import Defaults
import Foundation

/// КиноЗал: a title's «Просмотрен» tick. Changes go one after another and run to the end: a quick second press waits
/// for the first, and leaving the page doesn't cut one off half-way (as an effect of the page it would be).
actor SiteWatchedQueue {
    static let shared = SiteWatchedQueue()

    private var last: Task<Void, Never>?

    func run<T: Sendable>(_ work: @escaping @Sendable () async -> T) -> Task<T, Never> {
        let previous = last
        let task = Task.detached {
            await previous?.value
            return await work()
        }
        last = Task { _ = await task.value }
        return task
    }

    /// Sets the title's tick (`to`: nil only reads it) and returns it as the library has it; nil when signed out, or
    /// only reading and the title isn't in the library.
    static func tick(titleId: String, to watched: Bool?) async -> Bool? {
        guard Defaults[.isLoggedIn] else { return nil }
        if let watched {
            await WatchLibrary.tick(titleId, watched)
            return watched
        }
        // The list has just come: no need to ask for all of it again.
        if !SiteList.isFresh { _ = try? await GetWatchingLaterMoviesUseCase()() }
        return Defaults[.titleMarks][titleId]?.ticked
    }

    /// The ticks set with no connection.
    func flush() async {
        await run { await WatchLibrary.sendTicks() }.value
    }
}
