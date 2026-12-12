import Dependencies

struct GetQuickInfoUseCase {
    @Dependency(\.movieDetailsRepository) private var repository

    func callAsFunction(id: String) async throws -> QuickInfo {
        try await repository.getQuickInfo(id: id)
    }
}

extension GetQuickInfoUseCase: DependencyKey {
    static let liveValue = Self()
}

extension DependencyValues {
    var getQuickInfoUseCase: GetQuickInfoUseCase {
        get { self[GetQuickInfoUseCase.self] }
        set { self[GetQuickInfoUseCase.self] = newValue }
    }
}
