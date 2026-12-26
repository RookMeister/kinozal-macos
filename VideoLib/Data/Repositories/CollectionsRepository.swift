import Alamofire
import Dependencies

struct CollectionsRepository: Sendable {
    @Dependency(\.session) private var session

    func getCollections(page: Int) async throws -> [MoviesCollection] {
        try await session.string(SiteRequest(path: "collections/".page(page)), parse: CollectionsParser.parseCollections)
    }

    func getMoviesInCollection(_ filter: Filters, collectionId: String, page: Int) async throws -> [MovieSimple] {
        try await session.string(SiteRequest.list("collections/\(collectionId)/", filter: filter.siteName, page: page), parse: CollectionsParser.parseMoviesInCollection)
    }
}

extension CollectionsRepository: DependencyKey {
    static let liveValue = CollectionsRepository()
}

extension DependencyValues {
    var collectionsRepository: CollectionsRepository {
        get { self[CollectionsRepository.self] }
        set { self[CollectionsRepository.self] = newValue }
    }
}
