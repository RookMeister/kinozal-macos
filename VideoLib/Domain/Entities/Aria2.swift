import Foundation

enum Aria2Method: String, Encodable {
    case addUri = "aria2.addUri"
    case remove = "aria2.remove"
    case forcePause = "aria2.forcePause"
    case unpause = "aria2.unpause"
    case tellActive = "aria2.tellActive"
    case tellWaiting = "aria2.tellWaiting"
    case tellStopped = "aria2.tellStopped"
    case changeGlobalOption = "aria2.changeGlobalOption"
    case removeDownloadResult = "aria2.removeDownloadResult"
}

/// One argument of a call to aria2. It takes an option's value only as text, a number is passed over in silence.
enum Aria2Value: Encodable {
    case text(String)
    case number(Int)
    case list([String])
    case options([String: String])

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()

        switch self {
        case let .text(value): try container.encode(value)
        case let .number(value): try container.encode(value)
        case let .list(value): try container.encode(value)
        case let .options(value): try container.encode(value)
        }
    }
}

struct Aria2Request: Encodable {
    let jsonrpc = "2.0"
    let id = UUID().uuidString
    let method: Aria2Method
    let params: [Aria2Value]

    /// The launch's secret goes first in every call.
    init(_ method: Aria2Method, _ params: Aria2Value...) {
        self.method = method
        self.params = [.text("token:\(Const.token)")] + params
    }
}

struct Aria2Response<D: Decodable>: Decodable {
    let result: D?
    let error: Failure?

    struct Failure: Decodable {
        let code: Int
    }
}

extension Aria2Response: Sendable where D: Sendable {}

/// Why a download failed, by aria2's exit status; only those a file from a video server can end with.
enum Aria2Failure {
    static func text(_ code: Int?) -> String {
        switch code {
        case 2: String(localized: "key.aria2.error.timeOut")
        case 3: String(localized: "key.aria2.error.resourceNotFound")
        case 6: String(localized: "key.aria2.error.networkProblem")
        case 8: String(localized: "key.aria2.error.cannotResume")
        case 9: String(localized: "key.aria2.error.notEnoughDiskSpace")
        case 10: String(localized: "key.aria2.error.pieceLengthChanged")
        case 11: String(localized: "key.aria2.error.duplicateDownload")
        case 13: String(localized: "key.aria2.error.fileAlreadyExists")
        case 14: String(localized: "key.aria2.error.fileRenamingFailed")
        case 15: String(localized: "key.aria2.error.fileOpenError")
        case 16: String(localized: "key.aria2.error.fileCreateError")
        case 17: String(localized: "key.aria2.error.fileIoError")
        case 18: String(localized: "key.aria2.error.dirCreateError")
        case 19: String(localized: "key.aria2.error.nameResolveError")
        case 22: String(localized: "key.aria2.error.httpProtocolError")
        case 23: String(localized: "key.aria2.error.httpTooManyRedirects")
        case 24: String(localized: "key.aria2.error.httpAuthFailed")
        case 29: String(localized: "key.aria2.error.httpServiceUnavailable")
        default: String(localized: "key.aria2.error.unknownError")
        }
    }
}

struct StatusResult: Decodable, Hashable {
    let gid: String
    private(set) var status: Status
    let totalLength: Int64
    let completedLength: Int64
    let downloadSpeed: Int
    let errorCode: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case gid, status, totalLength, completedLength, downloadSpeed, errorCode
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        gid = try container.decode(String.self, forKey: .gid)
        status = try container.decode(Status.self, forKey: .status)
        totalLength = try Int64(container.decode(String.self, forKey: .totalLength)).orThrow()
        completedLength = try Int64(container.decode(String.self, forKey: .completedLength)).orThrow()
        downloadSpeed = try Int(container.decode(String.self, forKey: .downloadSpeed)).orThrow()
        errorCode = try container.decodeIfPresent(String.self, forKey: .errorCode).flatMap(Int.init)
    }

    mutating func pause() {
        status = .paused
    }

    mutating func unpause() {
        if status == .paused {
            status = .waiting
        }
    }
}

enum Status: String, Decodable {
    case active, waiting, paused, error, complete, removed
}
