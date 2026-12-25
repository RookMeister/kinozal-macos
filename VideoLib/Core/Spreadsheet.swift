import Compression
import Foundation

/// The little of .xlsx that a table of texts and numbers needs: a zip of XML files. Free of the app, so `scripts/tests`
/// can check it.
struct Spreadsheet: Equatable, Sendable {
    enum Failure: Error, Equatable { case notSpreadsheet, tooBig, damaged }

    struct Sheet: Equatable, Sendable {
        let name: String
        /// The first one is the header.
        var rows: [[Cell]]
    }

    enum Cell: Equatable, Sendable {
        case empty
        case text(String)
        case number(Double)

        var text: String {
            switch self {
            case .empty: ""
            case let .text(text): text
            case let .number(number): Spreadsheet.written(number)
            }
        }

        var number: Double? {
            switch self {
            case .empty: nil
            case let .text(text): Double(text.trimmingCharacters(in: .whitespaces))
            case let .number(number): number
            }
        }
    }

    var sheets: [Sheet]

    /// «24», «4.5».
    static func written(_ number: Double) -> String {
        number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : String(number)
    }

    // MARK: Reading

    /// `most`: how much the file may unpack to, in bytes.
    init(_ data: Data, most: Int = 200_000_000) throws {
        let zip = try Zip(data, most: most)
        guard let workbook = try zip.file("xl/workbook.xml"), let links = try zip.file("xl/_rels/workbook.xml.rels") else { throw Failure.notSpreadsheet }
        let targets = try Reader.read(links).links
        let strings = try zip.file("xl/sharedStrings.xml").map { try Reader.read($0).strings } ?? []
        sheets = try Reader.read(workbook).sheets.compactMap { name, link in
            guard let target = targets[link] else { return nil }
            let path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/\(target)"
            return try zip.file(path).map { try Sheet(name: name, rows: Reader.read($0, strings: strings).rows) }
        }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        private(set) var strings: [String] = []
        private(set) var sheets: [(String, String)] = []
        private(set) var links: [String: String] = [:]
        private(set) var rows: [[Cell]] = []

        private let shared: [String]
        private var text = ""
        private var isText = false
        private var string = ""
        private var isPhonetic = false
        private var kind = ""
        private var column = 0
        private var value: String?

        private init(shared: [String]) { self.shared = shared }

        static func read(_ data: Data, strings: [String] = []) throws -> Reader {
            // The format has none; entities declared in one could unpack without end.
            guard data.range(of: Data("<!DOCTYPE".utf8)) == nil else { throw Failure.damaged }
            let reader = Reader(shared: strings)
            let parser = XMLParser(data: data)
            parser.shouldProcessNamespaces = true
            parser.delegate = reader
            guard parser.parse() else { throw Failure.damaged }
            return reader
        }

        func parser(_: XMLParser, didStartElement name: String, namespaceURI _: String?, qualifiedName _: String?, attributes: [String: String]) {
            switch name {
            case "sheet":
                if let name = attributes["name"], let link = attributes.first(where: { $0.key == "id" || $0.key.hasSuffix(":id") })?.value { sheets.append((name, link)) }
            case "Relationship":
                if let id = attributes["Id"], let target = attributes["Target"] { links[id] = target }
            case "si": string = ""
            case "row": rows.append([])
            case "c":
                kind = attributes["t"] ?? ""
                column = attributes["r"].flatMap(Spreadsheet.column) ?? rows.last?.count ?? 0
                value = nil
                string = ""
            case "rPh": isPhonetic = true
            case "v", "t":
                text = ""
                isText = true
            default: break
            }
        }

        func parser(_: XMLParser, foundCharacters characters: String) {
            if isText { text += characters }
        }

        func parser(_: XMLParser, didEndElement name: String, namespaceURI _: String?, qualifiedName _: String?) {
            switch name {
            case "t":
                isText = false
                if !isPhonetic { string += text }
            case "v":
                isText = false
                value = text
            case "rPh": isPhonetic = false
            case "si": strings.append(string)
            case "c":
                // A column far out is a damaged file, not a table.
                guard !rows.isEmpty, column < 1000 else { return }
                while rows[rows.count - 1].count <= column { rows[rows.count - 1].append(.empty) }
                rows[rows.count - 1][column] = cell
            default: break
            }
        }

        private var cell: Cell {
            switch kind {
            case "s":
                guard let index = value.flatMap({ Int($0) }), shared.indices.contains(index), !shared[index].isEmpty else { return .empty }
                return .text(shared[index])
            case "inlineStr": return string.isEmpty ? .empty : .text(string)
            case "", "n": return value.flatMap(Double.init).map(Cell.number) ?? .empty
            default: return value.map { $0.isEmpty ? .empty : .text($0) } ?? .empty
            }
        }
    }

    /// «C12» → 2.
    private static func column(_ place: String) -> Int? {
        var number = 0
        for letter in place.utf8 {
            guard (65 ... 90).contains(letter), number < 100_000 else { break }
            number = number * 26 + Int(letter) - 64
        }
        return number > 0 ? number - 1 : nil
    }
}

/// A zip archive: whole files, stored or deflated, without encryption or the 64-bit sizes.
private struct Zip {
    private struct Entry { let method, packed, size, start: Int }

    private let bytes: [UInt8]
    private var entries: [String: Entry] = [:]

    init(_ data: Data, most: Int) throws {
        guard data.count <= most else { throw Spreadsheet.Failure.tooBig }
        bytes = [UInt8](data)
        guard bytes.count >= 22, number(0, 4) == 0x0403_4B50 else { throw Spreadsheet.Failure.notSpreadsheet }
        // The list of files is at the end, before a comment of up to 64 KB.
        guard let end = (max(0, bytes.count - 22 - 65535) ... bytes.count - 22).last(where: { number($0, 4) == 0x0605_4B50 }) else { throw Spreadsheet.Failure.damaged }
        var (place, total) = (number(end + 16, 4), 0)
        for _ in 0 ..< number(end + 10, 2) {
            guard place + 46 <= bytes.count, number(place, 4) == 0x0201_4B50, number(place + 8, 2) & 1 == 0 else { throw Spreadsheet.Failure.damaged }
            let length = number(place + 28, 2)
            guard place + 46 + length <= bytes.count else { throw Spreadsheet.Failure.damaged }
            let name = String(decoding: bytes[place + 46 ..< place + 46 + length], as: UTF8.self)
            let entry = Entry(method: number(place + 10, 2), packed: number(place + 20, 4), size: number(place + 24, 4), start: number(place + 42, 4))
            total += entry.size
            guard total <= most else { throw Spreadsheet.Failure.tooBig }
            entries[name] = entry
            place += 46 + length + number(place + 30, 2) + number(place + 32, 2)
        }
    }

    private func number(_ place: Int, _ count: Int) -> Int {
        (0 ..< count).reduce(0) { $0 | Int(bytes[place + $1]) << (8 * $1) }
    }

    /// nil when there's no such file in it.
    func file(_ name: String) throws -> Data? {
        guard let entry = entries[name] else { return nil }
        guard entry.start + 30 <= bytes.count, number(entry.start, 4) == 0x0403_4B50 else { throw Spreadsheet.Failure.damaged }
        let start = entry.start + 30 + number(entry.start + 26, 2) + number(entry.start + 28, 2)
        guard start + entry.packed <= bytes.count else { throw Spreadsheet.Failure.damaged }
        let packed = bytes[start ..< start + entry.packed]
        switch entry.method {
        case 0: return Data(packed)
        case 8:
            guard entry.size > 0, entry.packed > 0 else { return Data() }
            // No more than it says it is, whatever is inside.
            var unpacked = [UInt8](repeating: 0, count: entry.size)
            let count = packed.withUnsafeBufferPointer { compression_decode_buffer(&unpacked, entry.size, $0.baseAddress!, $0.count, nil, COMPRESSION_ZLIB) }
            guard count == entry.size else { throw Spreadsheet.Failure.damaged }
            return Data(unpacked)
        default: throw Spreadsheet.Failure.damaged
        }
    }
}
