import Foundation

/// The pictures over the player's timeline: a WebVTT list where each cue is a piece of a sprite, «1.jpg#xywh=0,0,160,90».
enum WebVTTParser {
    static func parse(_ text: String, from url: URL) throws -> WebVTT {
        let text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        guard text.hasPrefix("WEBVTT") else { throw VideoLibError.parseJson("parse", "WEBVTT") }
        return WebVTT(cues: text.components(separatedBy: "\n\n").compactMap { cue($0, from: url) })
    }

    private static func cue(_ block: String, from url: URL) -> WebVTT.Cue? {
        let lines = block.components(separatedBy: "\n")
        guard let index = lines.firstIndex(where: { $0.contains("-->") }), index + 1 < lines.count,
              let times = SubtitleCues.times(lines[index])
        else { return nil }

        let parts = lines[index + 1].components(separatedBy: "#xywh=")
        let frame = parts.count == 2 ? parts[1].components(separatedBy: ",").compactMap(Double.init) : []
        return WebVTT.Cue(
            timing: .init(start: Int((times.start * 1000).rounded()), end: Int((times.end * 1000).rounded())),
            imageUrl: URL(string: parts[0], relativeTo: url)?.absoluteString,
            frame: frame.count == 4 ? CGRect(x: frame[0], y: frame[1], width: frame[2], height: frame[3]) : nil
        )
    }
}
