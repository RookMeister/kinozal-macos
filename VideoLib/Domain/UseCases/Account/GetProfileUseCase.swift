import Dependencies

struct GetProfileUseCase {
    @Dependency(\.accountRepository) private var repository

    func callAsFunction() async throws -> SiteProfile {
        try await repository.getProfile()
    }
}

extension GetProfileUseCase: DependencyKey {
    static let liveValue = Self()
}

extension DependencyValues {
    var getProfileUseCase: GetProfileUseCase {
        get { self[GetProfileUseCase.self] }
        set { self[GetProfileUseCase.self] = newValue }
    }
}
