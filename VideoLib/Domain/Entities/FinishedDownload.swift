import Defaults
import Foundation

/// КиноЗал: a file that was downloaded, in the history on «Загрузки». The file is the viewer's: taking a line off the
/// history leaves it where it is, and a file deleted in Finder leaves its line.
struct FinishedDownload: Codable, Hashable, Identifiable, Defaults.Serializable {
    let movie: MovieSimple
    /// «2 сезон, 5 серия · Дубляж · 1080p».
    let detail: String
    let fileURL: URL
    /// Bytes.
    let size: Int64
    let date: Date

    var id: URL { fileURL }

    init(_ download: Download, size: Int64, date: Date) {
        let data = download.data
        movie = MovieSimple(movieId: data.details.movieId, name: data.details.nameRussian, poster: data.details.poster)
        func numbered(_ name: String, _ word: String) -> String { name.first?.isNumber == true ? "\(name) \(word)" : name }
        let place = data.season.flatMap { season in
            data.episode.map { "\(numbered(season.name, "сезон")), \(numbered($0.name, "серия"))" }
        }
        detail = [place, data.acting.name, data.quality].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        fileURL = download.fileURL
        self.size = size
        self.date = date
    }

    var isOnDisk: Bool { FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) }
}

extension Defaults.Keys {
    /// Newest first.
    static let finishedDownloads = Key<[FinishedDownload]>("finished_downloads", default: [])
}
