import Foundation

/// The server the history goes through (`sync-server` in the repository): the user's own, its address entered by hand.
struct SyncServer: Codable, Sendable {
    let address: URL
    let deviceId: String
    let token: String

    struct Device: Decodable, Identifiable, Sendable {
        let id: String
        let name: String
        /// Milliseconds since 1970; to the hour.
        let seenAt: Double
        let isThis: Bool

        var seen: Date { Date(timeIntervalSince1970: seenAt / 1000) }
    }

    /// Entered on another device, it connects that one: once, within ten minutes.
    struct Code: Decodable, Equatable, Sendable {
        let code: String
        let expiresAt: Double

        var ends: Date { Date(timeIntervalSince1970: expiresAt / 1000) }
        /// «ABCD-EFGH».
        var shown: String { "\(code.prefix(4))-\(code.dropFirst(4))" }
    }

    enum Failure: Error {
        case unreachable
        /// It doesn't know this device, or no longer does.
        case unauthorized
        case badCode
        /// It answered, but not as it should: another site at that address, say, or its day's limit is used up.
        case strange(Int)

        var text: String {
            switch self {
            case .unreachable: "Сервер не отвечает. Проверьте интернет и адрес"
            case .unauthorized: "Сервер не знает это устройство. Подключите его заново по коду"
            case .badCode: "Код не подошёл: он действует десять минут и только один раз"
            case let .strange(status): "Сервер ответил не так, как ожидалось (\(status))"
            }
        }
    }

    // MARK: Requests

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }()

    static func pair(_ address: URL, code: String, name: String) async throws -> SyncServer {
        struct Answer: Decodable { let deviceId: String; let token: String }
        let body = try JSONEncoder().encode(["code": code, "name": name])
        let answer = try decoded(Answer.self, await send("POST", address, "v1/pair", token: nil, body: body))
        return SyncServer(address: address, deviceId: answer.deviceId, token: answer.token)
    }

    /// The request and the answer as they are: the database makes the one and reads the other (see `SyncJournal`).
    func sync(_ request: String) async throws -> String {
        String(decoding: try await send("POST", "v1/sync", body: Data(request.utf8)), as: UTF8.self)
    }

    func newCode() async throws -> Code { try Self.decoded(Code.self, await send("POST", "v1/codes")) }

    func devices() async throws -> [Device] {
        struct Answer: Decodable { let devices: [Device] }
        return try Self.decoded(Answer.self, await send("GET", "v1/devices")).devices
    }

    func disconnect(_ id: String) async throws { _ = try await send("DELETE", "v1/devices/\(id)") }

    private func send(_ method: String, _ path: String, body: Data? = nil) async throws -> Data {
        try await Self.send(method, address, path, token: token, body: body)
    }

    private static func decoded<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw Failure.strange(200) }
    }

    private static func send(_ method: String, _ address: URL, _ path: String, token: String?, body: Data?) async throws -> Data {
        var request = URLRequest(url: address.appending(path: path))
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        guard let (data, response) = try? await session.data(for: request) else { throw Failure.unreachable }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 401: throw Failure.unauthorized
        case 403 where path == "v1/pair": throw Failure.badCode
        case let status: throw Failure.strange(status)
        }
    }

    // MARK: On disk

    /// In the app's own folder, readable by the user only, as the MyShows token is (see `MyShowsToken`).
    private static var file: URL? {
        guard let support = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        let folder = support.appending(path: Bundle.main.bundleIdentifier ?? "com.kinozal.mac", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "sync-server", directoryHint: .notDirectory)
    }

    static var saved: SyncServer? {
        file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(SyncServer.self, from: $0) }
    }

    func save() -> Bool {
        guard let file = Self.file, let data = try? JSONEncoder().encode(self) else { return false }
        do {
            try data.write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return true
        } catch {
            return false
        }
    }

    static func forget() {
        if let file { try? FileManager.default.removeItem(at: file) }
    }
}
