import Foundation

/// The subtitles downloaded beside a film (.vtt, .srt), for the player to draw itself: AVFoundation shows only those
/// inside the file or the stream.
struct SubtitleCues: Equatable, Sendable {
    struct Cue: Equatable, Sendable {
        let start: Double
        let end: Double
        let text: String
    }

    /// In order of their start.
    let cues: [Cue]

    init(_ text: String) {
        let blocks = text
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n\n")
        cues = blocks.compactMap(Self.cue).sorted { $0.start < $1.start }
    }

    /// What's said at a moment, nil in between; two at once one above the other.
    func text(at time: Double) -> String? {
        let lines = cues.prefix { $0.start <= time }.suffix(8).filter { time < $0.end }.map(\.text)
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func cue(_ block: String) -> Cue? {
        let lines = block.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let index = lines.firstIndex(where: { $0.contains("-->") }), let (start, end) = times(lines[index]) else { return nil }
        let text = lines[(index + 1)...].joined(separator: "\n")
            .replacing(#/<[^>]+>|\{\\[^}]*\}/#, with: "")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : Cue(start: start, end: end, text: text)
    }

    /// «00:00:01.000 --> 00:00:05.000», with settings after the end sometimes: «line:90%».
    static func times(_ line: String) -> (start: Double, end: Double)? {
        let times = line.components(separatedBy: "-->")
        guard times.count == 2, let start = seconds(times[0]),
              let end = seconds(times[1].trimmingCharacters(in: .whitespaces).components(separatedBy: " ")[0]), end > start
        else { return nil }
        return (start, end)
    }

    /// «01:02:03.500», «02:03.500», «01:02:03,500».
    private static func seconds(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").components(separatedBy: ":")
        guard (2 ... 3).contains(parts.count) else { return nil }
        let numbers = parts.compactMap(Double.init)
        guard numbers.count == parts.count else { return nil }
        return numbers.reduce(0) { $0 * 60 + $1 }
    }
}

/// A subtitles file next to the film: «Серия 5 [Русские].vtt» beside «Серия 5.mp4».
struct SubtitleFile: Equatable, Hashable, Sendable {
    let name: String
    let url: URL

    static func beside(_ film: URL) -> [SubtitleFile] {
        let base = film.deletingPathExtension().lastPathComponent
        let files = (try? FileManager.default.contentsOfDirectory(at: film.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { ["vtt", "srt"].contains($0.pathExtension.lowercased()) }
            .compactMap { file in
                let stem = file.deletingPathExtension().lastPathComponent
                guard stem.hasPrefix(base + " ["), stem.hasSuffix("]") else { return nil }
                return SubtitleFile(name: String(stem.dropFirst(base.count + 2).dropLast()), url: file)
            }
            .sorted { $0.name < $1.name }
    }
}
