import Defaults
import Dependencies
import Foundation

/// The library (see `WatchLibrary`), with what the site has now.
struct GetWatchingLaterMoviesUseCase {
    @Dependency(\.accountRepository) private var repository

    func callAsFunction() async throws -> [MovieWatchLater] {
        let asked = Date.now
        let account = SiteAccount.signedIn
        do {
            let movies = try await repository.getWatchingLaterMovies()
            // Signed in to another meanwhile: this list isn't its.
            guard account == SiteAccount.signedIn else { throw CancellationError() }
            guard Defaults[.isLoggedIn], SiteAccount.isCurrent(account) else { return movies }
            if await WatchLibrary.siteCame(movies, of: account, asked: asked) { SiteList.came() }
        } catch {
            // Out of reach: what this Mac knows.
            let known = await WatchLibrary.current()
            guard !known.isEmpty, Defaults[.isLoggedIn], !(error is CancellationError) else { throw error }
            return known
        }
        return await WatchLibrary.current()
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
