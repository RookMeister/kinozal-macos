import Defaults
import Dependencies

struct RemoveWatchingItemUseCase {
    @Dependency(\.accountRepository) private var repository

    func callAsFunction(item: MovieWatchLater) async throws -> Bool {
        let removed = try await repository.removeWatchingItem(item: item)
        if removed, let id = item.watchLaterId.id { Defaults[.titleMarks][id] = nil }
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
