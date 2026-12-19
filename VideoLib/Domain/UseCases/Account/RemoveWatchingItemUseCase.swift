import Defaults
import Dependencies
import SQLiteData

/// Takes a title off the continue list, as «Удалить сохранение» on the site does, and forgets this Mac's saved places
/// for it. A title that's there only from «Буду смотреть» bookmark folders comes out of those folders instead.
struct RemoveWatchingItemUseCase {
    @Dependency(\.accountRepository) private var repository
    @Dependency(\.defaultDatabase) private var database

    /// bookmarkFolders: the folders a bookmarked title sits in (ignored for one from the continue list).
    func callAsFunction(item: MovieWatchLater, bookmarkFolders: [Int] = []) async throws -> Bool {
        let id = item.watchLaterId.id
        let removed: Bool

        if item.isFromBookmarks {
            // Found in no folder: nothing to take out, and the title would only come back on the next load.
            guard let id, !bookmarkFolders.isEmpty else { return false }
            var all = true
            for folder in bookmarkFolders where all {
                all = try await repository.removeFromBookmarks(movies: [id], bookmarkUserCategory: folder)
            }
            removed = all
        } else {
            // One the site's list doesn't have comes off here alone.
            removed = item.dataId == WatchLibrary.onlyHere ? true : try await repository.removeWatchingItem(item: item)
            if removed, let id {
                WatchLibrary.remove(id)
                Defaults[.titleMarks][id] = nil
            }
        }

        if removed, let id {
            await SiteMarks.shared.forget(titleId: id)
            try? await database.write { try WatchHistory.forget(id, in: $0) }
        }

        return removed
    }
}

extension RemoveWatchingItemUseCase: DependencyKey {
    static let liveValue = Self()
}

extension DependencyValues {
    var removeWatchingItemUseCase: RemoveWatchingItemUseCase {
        get { self[RemoveWatchingItemUseCase.self] }
        set { self[RemoveWatchingItemUseCase.self] = newValue }
    }
}
