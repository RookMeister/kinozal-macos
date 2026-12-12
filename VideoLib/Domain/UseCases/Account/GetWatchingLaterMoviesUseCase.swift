import Defaults
import Dependencies

struct GetWatchingLaterMoviesUseCase {
    @Dependency(\.accountRepository) private var repository

    func callAsFunction() async throws -> [MovieWatchLater] {
        let movies = try await repository.getWatchingLaterMovies()
        // Every answer is remembered: the pages say at once what's watched (see TitleMark).
        if Defaults[.isLoggedIn] {
            TitleMark.save(movies)
            SiteList.came()
        }
        return movies
    }
}

extension GetWatchingLaterMoviesUseCase: DependencyKey {
    static let liveValue = Self()
}

extension DependencyValues {
    var getWatchingLaterMoviesUseCase: GetWatchingLaterMoviesUseCase {
        get { self[GetWatchingLaterMoviesUseCase.self] }
        set { self[GetWatchingLaterMoviesUseCase.self] = newValue }
    }
}
