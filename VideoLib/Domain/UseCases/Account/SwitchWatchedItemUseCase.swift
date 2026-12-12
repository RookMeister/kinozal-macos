import Dependencies

struct SwitchWatchedItemUseCase {
    @Dependency(\.accountRepository) private var repository

    func callAsFunction(item: MovieWatchLater) async throws -> Bool {
        let switched = try await repository.switchWatchedItem(item: item)
        if switched { TitleMark.set(item.watchLaterId.id, ticked: !item.watched) }
        return switched
    }
}

extension SwitchWatchedItemUseCase: DependencyKey {
    static let liveValue = Self()
}

extension DependencyValues {
    var switchWatchedItemUseCase: SwitchWatchedItemUseCase {
        get { self[SwitchWatchedItemUseCase.self] }
        set { self[SwitchWatchedItemUseCase.self] = newValue }
    }
}
