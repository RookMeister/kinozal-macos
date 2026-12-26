import Alamofire
import Dependencies

struct MovieListsRepository: Sendable {
    @Dependency(\.session) private var session

    private func movies(_ path: String, filter: Filters, genre: Int = 0, page: Int) async throws -> [MovieSimple] {
        try await session.string(SiteRequest.list(path, filter: filter.siteName, genre: genre, page: page)) { try MovieListsParser.parse(from: $0).1 }
    }

    /// The titles of the whole site.
    private func getMovies(_ filter: Filters, genre: Int, page: Int) async throws -> [MovieSimple] {
        try await movies("", filter: filter, genre: genre, page: page)
    }

    /// «Новинки»: the site has no «soon» among them.
    func getNewestMovies(_ filter: Filters = .latest, genre: Int = 0, page: Int = 1) async throws -> [MovieSimple] {
        try await movies("new/", filter: filter, genre: genre, page: page)
    }

    /// A shelf of the main page.
    func getMovies(in category: Categories, genre: Int = 0, page: Int = 1) async throws -> [MovieSimple] {
        switch category {
        case .hot: try await getHotMovies(genre: genre)
        case .watchingNow: try await getMovies(.watching, genre: genre, page: page)
        case .newest: try await getNewestMovies(genre: genre, page: page)
        case .announced: try await getMoviesByGenre(.latest, genreId: MovieGenre.announcedId, page: page)
        case .latest: try await getMovies(.latest, genre: genre, page: page)
        case .popular: try await getMovies(.popular, genre: genre, page: page)
        case .soon: try await getMovies(.soon, genre: genre, page: page)
        }
    }

    func getMoviesByCountry(_ filter: Filters, countryId: String, genre: Int, page: Int) async throws -> [MovieSimple] {
        let parts = countryId.pathParts

        guard parts.count == 2 else {
            throw invalidInput()
        }

        return try await movies("\(parts[0])/\(parts[1])/", filter: filter, genre: genre, page: page)
    }

    func getMoviesByGenre(_ filter: Filters, genreId: String, page: Int) async throws -> [MovieSimple] {
        let parts = genreId.pathParts.prefix(2)

        guard !parts.isEmpty else {
            throw invalidInput()
        }

        return try await movies(parts.joined(separator: "/") + "/", filter: filter, page: page)
    }

    private func getHotMovies(genre: Int) async throws -> [MovieSimple] {
        try await session.string(SiteRequest(path: "engine/ajax/get_newest_slider_content.php", form: ["id": genre]), parse: MovieListsParser.parseHotMovies)
    }

    func getMovieList(listId: String, page: Int) async throws -> (String, [MovieSimple]) {
        let list = listId.pathParts

        guard list.count > 1 else {
            throw invalidInput()
        }

        // The type and the list, then a genre, a year or both.
        let path = list.prefix(4).joined(separator: "/") + "/"

        return try await session.string(SiteRequest(path: path.page(page)), parse: MovieListsParser.parse)
    }
}

extension MovieListsRepository: DependencyKey {
    static let liveValue = MovieListsRepository()
}

extension DependencyValues {
    var movieListsRepository: MovieListsRepository {
        get { self[MovieListsRepository.self] }
        set { self[MovieListsRepository.self] = newValue }
    }
}
