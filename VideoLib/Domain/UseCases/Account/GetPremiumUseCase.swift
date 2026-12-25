import Dependencies

struct GetPremiumUseCase {
    @Dependency(\.accountRepository) private var repository

    func callAsFunction() async throws -> PremiumMark {
        try await repository.getPremium()
    }
}

extension GetPremiumUseCase: DependencyKey {
    static let liveValue = Self()
}

extension DependencyValues {
    var getPremiumUseCase: GetPremiumUseCase {
        get { self[GetPremiumUseCase.self] }
        set { self[GetPremiumUseCase.self] = newValue }
    }
}
