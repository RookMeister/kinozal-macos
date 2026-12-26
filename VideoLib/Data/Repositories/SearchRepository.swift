import Alamofire
import Dependencies

struct SearchRepository: Sendable {
    @Dependency(\.session) private var session

    func search(query: String, page: Int) async throws -> [MovieSimple] {
        try await session.string(SiteRequest(path: "search/", query: ["do": "search", "subaction": "search", "q": query, "page": page]), parse: SearchParser.parseSearch)
    }

    func categories() async throws -> [MovieType] {
        try await session.string(SiteRequest(path: ""), parse: SearchParser.parseCategories)
    }
}

extension SearchRepository: DependencyKey {
    static let liveValue = SearchRepository()
}

extension DependencyValues {
    var searchRepository: SearchRepository {
        get { self[SearchRepository.self] }
        set { self[SearchRepository.self] = newValue }
    }
}
