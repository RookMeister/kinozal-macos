import Dependencies

/// The title's trailer as the site gives it: a YouTube video's id.
struct GetMovieTrailerIdUseCase {
    @Dependency(\.movieDetailsRepository) private var repository

    func callAsFunction(id: String) async throws -> String {
        try await repository.getMovieTrailerId(id: id)
    }
}

extension GetMovieTrailerIdUseCase: DependencyKey {
    static let liveValue = Self()
}

extension DependencyValues {
    var getMovieTrailerIdUseCase: GetMovieTrailerIdUseCase {
        get { self[GetMovieTrailerIdUseCase.self] }
        set { self[GetMovieTrailerIdUseCase.self] = newValue }
    }
}
