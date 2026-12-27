import CryptoKit
import Foundation

/// The files the history goes in through a disk of the user's. Each device writes two of its own for each account of the
/// site and only reads the others', so none is ever written by two at once. The Apple TV app reads and writes the same,
/// byte for byte. Free of the app, so `scripts/tests` can run it.
enum HistoryFiles {
    /// Sixteen characters made by a Mac, shown only there and typed on the others: without them the files can't be read.
    struct Key: Sendable, Equatable {
        /// No 0 and O, 1 and I to mix up.
        static let alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

        let code: String
        private let files: SymmetricKey
        private let names: SymmetricKey

        init() {
            self.init(checked: String((0 ..< 16).map { _ in Self.alphabet.randomElement()! }))
        }

        /// As it's typed: in any case, with dashes and spaces or without.
        init?(_ text: String) {
            let code = text.uppercased().filter { !$0.isWhitespace && $0 != "-" }.map { character -> Character in
                switch character {
                case "O": "0"
                case "I", "L": "1"
                default: character
                }
            }
            guard code.count == 16, code.allSatisfy({ Self.alphabet.contains($0) }) else { return nil }
            self.init(checked: String(code))
        }

        private init(checked code: String) {
            self.code = code
            func key(_ purpose: String) -> SymmetricKey {
                HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(code.utf8)), info: Data(purpose.utf8), outputByteCount: 32)
            }
            files = key("kinozal-files")
            names = key("kinozal-names")
        }

        /// «ABCD-EFGH-JKMN-PQRS».
        var shown: String {
            stride(from: 0, to: 16, by: 4).map { String(code.dropFirst($0).prefix(4)) }.joined(separator: "-")
        }

        /// The account's part of the names: its number itself doesn't get to the disk.
        func name(of account: String) -> String {
            HMAC<SHA256>.authenticationCode(for: Data(account.utf8), using: names).prefix(8).map { String(format: "%02x", $0) }.joined()
        }

        /// `name` goes under the seal: a file can't be passed off as another.
        func seal(_ contents: Contents, name: String) throws -> Data {
            let head = try JSONEncoder().encode(Head(version: HistoryFiles.version, device: contents.device, name: contents.name))
            let text = ([String(decoding: head, as: UTF8.self)] + contents.records).joined(separator: "\n")
            let packed = try (Data(text.utf8) as NSData).compressed(using: .zlib) as Data
            guard let sealed = try AES.GCM.seal(packed, using: files, authenticating: Data(name.utf8)).combined else { throw CocoaError(.coderInvalidValue) }
            return sealed
        }

        func open(_ data: Data, name: String) throws(Unreadable) -> Contents {
            guard let box = try? AES.GCM.SealedBox(combined: data), let packed = try? AES.GCM.open(box, using: files, authenticating: Data(name.utf8)) else { throw .otherKey }
            guard let text = try? (packed as NSData).decompressed(using: .zlib) as Data else { throw .otherVersion }
            let lines = text.split(separator: UInt8(ascii: "\n"))
            guard let first = lines.first, let head = try? JSONDecoder().decode(Head.self, from: first), head.version == HistoryFiles.version else { throw .otherVersion }
            return Contents(device: head.device, name: head.name, records: lines.dropFirst().filter { Place($0) != nil }.map { String(decoding: $0, as: UTF8.self) })
        }
    }

    enum Unreadable: Error { case otherKey, otherVersion }

    struct Contents: Equatable, Sendable {
        let device: String
        /// The device's, as people call it.
        let name: String
        /// `{kind,id,stamp,data}` each, as `SyncJournal` makes and reads them.
        let records: [String]
    }

    private struct Head: Codable {
        let version: Int
        let device: String
        let name: String
    }

    static let version = 1

    /// How many changes gather before the whole history is written again.
    static let few = 300

    /// Which record it is, and when it was changed.
    private struct Place: Decodable {
        let kind: String
        let id: String
        let stamp: Int64

        init?(_ line: Data) {
            guard let place = try? JSONDecoder().decode(Self.self, from: line) else { return nil }
            self = place
        }
    }

    // MARK: Names

    static func all(_ account: String, _ device: String) -> String { "\(account)-\(device)-all" }
    static func new(_ account: String, _ device: String) -> String { "\(account)-\(device)-new" }

    /// Something else in the folder isn't touched.
    static func isOne(_ name: String) -> Bool { name.wholeMatch(of: #/[0-9a-f]{16}-[0-9a-f]{32}-(all|new)/#) != nil }

    // MARK: Changes

    /// Both lists as one: of the same record the later change stands; of two made at the same moment, the added one.
    static func merged(_ records: [String], adding: [String]) -> [String] {
        var order: [String] = []
        var latest: [String: (stamp: Int64, record: String)] = [:]
        for record in records + adding {
            guard let place = Place(Data(record.utf8)) else { continue }
            let key = "\(place.kind)|\(place.id)"
            if let known = latest[key] {
                if place.stamp < known.stamp { continue }
            } else {
                order.append(key)
            }
            latest[key] = (place.stamp, record)
        }
        return order.compactMap { latest[$0]?.record }
    }
}
