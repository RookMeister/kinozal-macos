import CryptoKit
import Foundation

/// The app's folder on the user's Yandex Disk: the history goes through it as files (see `HistoryFiles`). It sees no other
/// folder there. The app's number at Yandex isn't in the code: it's entered by hand, as the site's address is.
struct YandexDisk: Codable, Sendable {
    let client: String
    let token: String
    /// Yandex gives it for a year and doesn't prolong it without a secret an app can't keep.
    let ends: Date
    /// See `HistoryFiles.Key`.
    let code: String

    enum Failure: Error {
        case unreachable
        case unauthorized
        case badCode
        case badClient
        case badKey
        case newerVersion
        case full
        /// It has the file, but hasn't put it in its place yet.
        case unsettled
        case strange(Int)

        var text: String {
            switch self {
            case .unreachable: "Яндекс Диск не отвечает. Проверьте интернет"
            case .unauthorized: "Вход в Яндекс закончился. Войдите ещё раз"
            case .badCode: "Код Яндекса не подошёл: он действует десять минут и только один раз"
            case .badClient: "Яндекс не знает приложение с таким ClientID"
            case .badKey: "Код не подходит к истории на Диске. Он показан на подключённом Mac: «Настройки» › «Устройства»"
            case .newerVersion: "На другом устройстве КиноЗал новее. Обновите его здесь"
            case .full: "На Яндекс Диске нет места"
            case .unsettled: "Яндекс Диск ещё не сохранил историю, скоро попробуем снова"
            case let .strange(status): "Яндекс Диск ответил не так, как ожидалось (\(status))"
            }
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.httpCookieStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    private static func send(_ request: URLRequest) async throws -> (Data, Int) {
        guard let (data, response) = try? await session.data(for: request) else { throw Failure.unreachable }
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private static func decoded<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw Failure.strange(200) }
    }

    // MARK: Signing in

    /// One sign-in: the page shows a code, and only who opened it can exchange the code for a token (PKCE).
    struct SignIn: Sendable {
        let client: String
        private let verifier = Data((0 ..< 32).map { _ in UInt8.random(in: .min ... .max) }).base64url

        init(client: String) { self.client = client }

        var page: URL {
            URL(string: "https://oauth.yandex.ru/authorize")!.appending(queryItems: [
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "client_id", value: client),
                URLQueryItem(name: "redirect_uri", value: "https://oauth.yandex.ru/verification_code"),
                URLQueryItem(name: "code_challenge", value: Data(SHA256.hash(data: Data(verifier.utf8))).base64url),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
            ])
        }

        func token(_ code: String) async throws -> Token {
            struct Answer: Decodable { let access_token: String; let expires_in: Double }
            struct Refusal: Decodable { let error: String }
            var form = URLComponents()
            form.queryItems = [
                URLQueryItem(name: "grant_type", value: "authorization_code"),
                URLQueryItem(name: "code", value: code.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }),
                URLQueryItem(name: "client_id", value: client),
                URLQueryItem(name: "code_verifier", value: verifier),
            ]
            var request = URLRequest(url: URL(string: "https://oauth.yandex.ru/token")!)
            request.httpMethod = "POST"
            request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let (data, status) = try await YandexDisk.send(request)
            guard status == 200 else {
                switch (try? JSONDecoder().decode(Refusal.self, from: data))?.error {
                case "invalid_grant", "bad_verification_code": throw Failure.badCode
                case "invalid_client", "unauthorized_client": throw Failure.badClient
                default: throw Failure.strange(status)
                }
            }
            let answer = try YandexDisk.decoded(Answer.self, data)
            return Token(client: client, value: answer.access_token, ends: Date(timeIntervalSinceNow: answer.expires_in))
        }
    }

    struct Token: Sendable {
        let client: String
        let value: String
        let ends: Date

        func disk(_ key: HistoryFiles.Key) -> YandexDisk { YandexDisk(client: client, token: value, ends: ends, code: key.code) }
    }

    // MARK: Files

    struct File: Decodable, Sendable {
        let name: String
        let md5: String?
        let modified: String?

        var changed: Date? { modified.flatMap { try? Date($0, strategy: .iso8601) } }
    }

    private struct Link: Decodable { let href: URL }

    /// The history's files; the token is enough for it, so a key can be tried on them before it's kept.
    static func files(_ token: String) async throws -> [File] {
        struct Folder: Decodable {
            struct Items: Decodable { let items: [File] }
            let _embedded: Items
        }
        let (data, status) = try await ask(token, "", path: "app:/", [
            "limit": "1000",
            "fields": "_embedded.items.name,_embedded.items.md5,_embedded.items.modified",
        ])
        // The folder appears with the first file.
        if status == 404 { return [] }
        return try decoded(Folder.self, checked(data, status))._embedded.items.filter { HistoryFiles.isOne($0.name) }
    }

    /// nil: it's gone since it was listed.
    static func read(_ token: String, _ name: String) async throws -> Data? {
        let (data, status) = try await ask(token, "/download", path: "app:/\(name)")
        if status == 404 { return nil }
        // The file itself is at another address, and the token isn't sent there.
        let (file, answer) = try await send(URLRequest(url: decoded(Link.self, checked(data, status)).href))
        if answer == 404 { return nil }
        guard answer == 200 else { throw Failure.strange(answer) }
        return file
    }

    /// Whole, in place of the one that's there.
    func write(_ data: Data, _ name: String) async throws {
        let (link, status) = try await Self.ask(token, "/upload", path: "app:/\(name)", ["overwrite": "true"])
        var request = try URLRequest(url: Self.decoded(Link.self, Self.checked(link, status)).href)
        request.httpMethod = "PUT"
        request.httpBody = data
        switch try await Self.send(request).1 {
        case 201: return
        case 202:
            // Taken, but not in the folder yet: it counts only once it's there.
            let (file, status) = try await Self.ask(token, "", path: "app:/\(name)", ["fields": "name,md5,modified"])
            guard status == 200, try Self.decoded(File.self, file).md5 == data.md5 else { throw Failure.unsettled }
        case 507: throw Failure.full
        case let status: throw Failure.strange(status)
        }
    }

    private static func ask(_ token: String, _ what: String, path: String, _ more: [String: String] = [:]) async throws -> (Data, Int) {
        let query = (more.merging(["path": path]) { $1 }).sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: URL(string: "https://cloud-api.yandex.net/v1/disk/resources\(what)")!.appending(queryItems: query))
        request.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        return try await send(request)
    }

    private static func checked(_ data: Data, _ status: Int) throws -> Data {
        switch status {
        case 200: return data
        case 401: throw Failure.unauthorized
        case 507: throw Failure.full
        default: throw Failure.strange(status)
        }
    }

    // MARK: On disk

    static let saved = PrivateFile<YandexDisk>(name: "yandex-disk")
}

extension Data {
    var md5: String { Insecure.MD5.hash(data: self).map { String(format: "%02x", $0) }.joined() }

    fileprivate var base64url: String {
        base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }
}
