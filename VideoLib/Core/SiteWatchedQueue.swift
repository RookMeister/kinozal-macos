import Defaults
import Foundation

/// КиноЗал: the site's «Просмотрен» tick for a title. Requests go one after another and run to the end: a quick second
/// press waits for the first, and leaving the page doesn't cut one off half-way (as an effect of the page it would be).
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

    /// Sets the title's tick in the site's list (`to`: nil only reads it) and returns it as the site then has it; nil
    /// when signed out, the title isn't in the list or the site couldn't be reached.
    static func tick(titleId: String, to watched: Bool?) async -> Bool? {
        guard Defaults[.isLoggedIn] else { return nil }
        // Only reading, and the list has just come: no need to ask for all of it again.
        if watched == nil, SiteList.isFresh { return Defaults[.titleMarks][titleId]?.ticked }
        let list = GetWatchingLaterMoviesUseCase()
        guard let line = try? await list().first(where: { $0.watchLaterId.id == titleId }) else { return nil }
        guard let watched, line.watched != watched else { return line.watched }
        guard (try? await SwitchWatchedItemUseCase()(item: line)) == true else { return line.watched }
        return (try? await list().first(where: { $0.watchLaterId.id == titleId }))?.watched
    }
}
