import Foundation

/// A finished download's line, read back: «2 сезон, 5 серия · Дубляж · 1080p». Files downloaded before the history
/// kept whose they are have nothing else to go by.
struct DownloadLine: Equatable, Sendable {
    /// The numbers on the site («2», «5»); nil for a film.
    var season: String?
    var episode: String?
    /// Empty when the title has one unnamed voice-over.
    var acting = ""
    var quality = ""

    /// nil when the episode isn't numbered («Спецвыпуск»): nothing says which one it is on the site.
    init?(_ detail: String) {
        var parts = detail.components(separatedBy: " · ").filter { !$0.isEmpty }
        if let first = parts.first, let match = first.wholeMatch(of: #/(\d+) сезон, (\d+) серия/#) {
            season = String(match.1)
            episode = String(match.2)
            parts.removeFirst()
        } else if let first = parts.first, first.contains("сезон") || first.contains("серия") {
            return nil
        }
        if let last = parts.last, last.contains(#/^\d{3,4}p/#) {
            quality = last
            parts.removeLast()
        }
        acting = parts.joined(separator: " · ")
    }
}
