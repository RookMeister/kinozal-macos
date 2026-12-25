import Alamofire
import Foundation

struct JSONObject {
    let raw: [String: Any]
    let function: String

    subscript<V>(_ key: String) -> V? {
        raw[key] as? V
    }

    func require<V>(_ key: String) throws -> V {
        guard let value = raw[key] as? V else {
            throw VideoLibError.parseJson(key, function)
        }

        return value
    }
}

extension Session {
    @concurrent
    func string<T>(_ convertible: URLRequestConvertible, parse: (String) throws -> T) async throws -> T {
        try await handlingErrorsPaced {
            let string = try await request(convertible)
                .tellingBan()
                .tellingRefusals(ImportPacer.current != nil)
                .validate(statusCode: 200 ..< 400)
                .serializingString()
                .value

            return try parse(string)
        }
    }

    @concurrent
    func json<T>(_ convertible: URLRequestConvertible, function: String, parse: (JSONObject) throws -> T) async throws -> T {
        try await handlingErrorsPaced {
            let data = try await request(convertible)
                .tellingBan()
                .tellingRefusals(ImportPacer.current != nil)
                .validate(statusCode: 200 ..< 400)
                .serializingData()
                .value

            guard let raw = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) as? [String: Any] else {
                throw VideoLibError.parseJson("json", function)
            }

            return try parse(JSONObject(raw: raw, function: function))
        }
    }

    func success(_ convertible: URLRequestConvertible, function: String) async throws -> Bool {
        try await json(convertible, function: function) { try $0.require("success") }
    }

    @concurrent
    func perform(_ convertible: URLRequestConvertible) async throws -> Bool {
        try await handlingErrors {
            _ = try await request(convertible)
                .tellingBan()
                .validate(statusCode: 200 ..< 400)
                .serializingData(emptyResponseCodes: Set(200 ..< 400))
                .value

            return true
        }
    }
}

private extension DataRequest {
    func tellingRefusals(_ isOn: Bool) -> Self {
        guard isOn else { return self }
        return validate { _, response, data in
            let isRefused = SiteRefusal.codes.contains(response.statusCode)
            let isStub = !isRefused && 200 ..< 400 ~= response.statusCode && data.map { SiteRefusal.isStub(String(decoding: $0, as: UTF8.self)) } ?? false
            guard isRefused || isStub else { return .success(()) }
            return .failure(SiteRefusal(code: isStub ? nil : response.statusCode, retryAfter: ImportPace.retryAfter(response.value(forHTTPHeaderField: "Retry-After"), now: .now)))
        }
    }
}

/// The import's own requests wait for their turn first.
private func handlingErrorsPaced<T>(_ operation: () async throws -> T) async throws -> T {
    guard let pacer = ImportPacer.current else { return try await handlingErrors(operation) }
    return try await pacer.paced { try await handlingErrors(operation) }
}

func handlingErrors<T>(_ operation: () async throws -> T) async throws -> T {
    do {
        return try await operation()
    } catch {
        throw handleError(error)
    }
}

func invalidInput(
    functionName: String = #function,
    lineNumber: Int = #line,
    columnNumber: Int = #column
) -> Error {
    handleError(VideoLibError.null(functionName, lineNumber, columnNumber))
}

extension String {
    var pathParts: [String] {
        components(separatedBy: "/").filter { !$0.isEmpty }
    }
}
