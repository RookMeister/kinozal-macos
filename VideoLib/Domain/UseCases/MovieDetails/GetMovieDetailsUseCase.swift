import Defaults
import Dependencies

struct GetMovieDetailsUseCase {
    @Dependency(\.movieDetailsRepository) private var repository

    func callAsFunction(movieId: String) async throws -> MovieDetailed {
        let details = try await repository.getMovieDetails(movieId: movieId)
        if let id = details.movieId.id {
            let name = details.nameOriginal.flatMap { $0.isEmpty ? nil : $0 } ?? details.nameRussian
            if Defaults[.originalNames][id] != name { Defaults[.originalNames][id] = name }
            TitleGenres.save((details.genres ?? []).map(\.name), of: id)
        }
        return details
    }
}

extension GetMovieDetailsUseCase: DependencyKey {
    static let liveValue = Self()
}

extension DependencyValues {
    var getMovieDetailsUseCase: GetMovieDetailsUseCase {
        get { self[GetMovieDetailsUseCase.self] }
        set { self[GetMovieDetailsUseCase.self] = newValue }
    }
}
