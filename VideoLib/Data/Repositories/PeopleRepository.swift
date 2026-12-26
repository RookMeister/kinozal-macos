import Alamofire
import Dependencies
import Foundation

struct PeopleRepository: Sendable {
    @Dependency(\.session) private var session

    func getPersonDetails(id: String) async throws -> PersonDetailed {
        let id = id.replacingOccurrences(of: "person/", with: "").replacingOccurrences(of: "/", with: "")
        return try await session.string(SiteRequest(path: "person/\(id)"), parse: PeopleParser.parse)
    }
}

extension PeopleRepository: DependencyKey {
    static let liveValue = PeopleRepository()
}

extension DependencyValues {
    var peopleRepository: PeopleRepository {
        get { self[PeopleRepository.self] }
        set { self[PeopleRepository.self] = newValue }
    }
}
