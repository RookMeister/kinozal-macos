import Alamofire
import Dependencies
import Foundation

struct Aria2Repository: Sendable {
    @Dependency(\.session) private var session

    /// nil: aria2 didn't answer.
    func call(_ request: Aria2Request) async -> Aria2Response<String>? {
        try? await send(request)
    }

    /// Every download aria2 knows of: under way, waiting or paused, and those that ended. nil: it didn't answer.
    func statuses() async -> [StatusResult]? {
        let keys = Aria2Value.list(StatusResult.CodingKeys.allCases.map(\.rawValue))
        let responses: [Aria2Response<[StatusResult]>]? = try? await send([
            Aria2Request(.tellActive, keys),
            Aria2Request(.tellWaiting, .number(0), .number(1000), keys),
            Aria2Request(.tellStopped, .number(0), .number(1000), keys),
        ])
        return responses?.compactMap(\.result).flatMap(\.self)
    }

    private func send<D: Decodable & Sendable>(_ body: some Encodable & Sendable) async throws -> D {
        try await session.request(
            Const.rpc.appending(path: "jsonrpc", directoryHint: .notDirectory),
            method: .post,
            parameters: body,
            encoder: JSONParameterEncoder.default,
            headers: [.contentType("application/json-rpc")]
        )
        .serializingDecodable(D.self)
        .value
    }
}

extension Aria2Repository: DependencyKey {
    static let liveValue = Aria2Repository()
}

extension DependencyValues {
    var aria2Repository: Aria2Repository {
        get { self[Aria2Repository.self] }
        set { self[Aria2Repository.self] = newValue }
    }
}
