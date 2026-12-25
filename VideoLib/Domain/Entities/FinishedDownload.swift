import Defaults
import Foundation

/// КиноЗал: a file that was downloaded, in the history on «Загрузки». The file is the viewer's: taking a line off the
/// history leaves it where it is (and the app goes on playing it, see `isHidden`), and a file deleted in Finder leaves
/// its line.
struct FinishedDownload: Codable, Hashable, Identifiable, Defaults.Serializable {
    let movie: MovieSimple
    /// «2 сезон, 5 серия · Дубляж · 1080p».
    let detail: String
    let fileURL: URL
    /// Bytes.
    let size: Int64
    let date: Date
    /// Whose file it is, for the app's own player: the title, voice-over and episode. nil for one downloaded before
    /// this was kept, until it's worked out (see `DownloadIdentity`).
    var data: DownloadData?
    /// Taken off the list while the file stayed: «Загрузки» doesn't show it, the title's page and the player still know
    /// whose file it is. nil: shown.
    var isHidden: Bool?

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
        self.data = data.forPlayback
    }

    var isOnDisk: Bool { fileURL.isFileOnDisk }
}

extension [FinishedDownload] {
    /// What «Загрузки» shows.
    var shown: [FinishedDownload] { filter { $0.isHidden != true } }

    /// These taken off the list. One whose file is gone has nothing left to remember.
    func hiding(_ ids: Set<URL>) -> [FinishedDownload] {
        compactMap { item in
            guard ids.contains(item.id) || item.isHidden == true else { return item }
            guard item.isOnDisk else { return nil }
            var item = item
            item.isHidden = true
            return item
        }
    }
}

extension Defaults.Keys {
    /// Newest first.
    static let finishedDownloads = Key<[FinishedDownload]>("finished_downloads", default: [])
}
