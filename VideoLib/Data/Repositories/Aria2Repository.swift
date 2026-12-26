import Alamofire
import Dependencies
import Foundation

struct Aria2Repository: Sendable {
    @Dependency(\.session) private var session

    private func request(_ data: some Encodable & Sendable) -> DataRequest {
        session.request(
            Const.rpc.appending(path: "jsonrpc", directoryHint: .notDirectory),
            method: .post,
            parameters: data,
            encoder: JSONParameterEncoder.default,
            headers: [.contentType("application/json-rpc")]
        )
    }

    func call<D: Decodable & Sendable>(data: some Encodable & Sendable) async throws -> Aria2Response<D> {
        try await request(data).serializingDecodable(Aria2Response<D>.self).value
    }

    func multicall<D: Decodable & Sendable>(data: [some Encodable & Sendable]) async throws -> [Aria2Response<D>] {
        try await request(data).serializingDecodable([Aria2Response<D>].self).value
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
