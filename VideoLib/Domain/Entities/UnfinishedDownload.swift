import Defaults
import Foundation

/// КиноЗал: a download that was started and hasn't finished, kept between launches: quitting stops the downloader, and
/// the next launch goes on with the file from where it was.
struct UnfinishedDownload: Codable, Hashable, Defaults.Serializable {
    let data: DownloadData
    var isPaused = false
    /// The downloads folder it was begun in: it's finished there, whichever is picked since. nil: from before there was
    /// a choice.
    var folder: URL?
}

extension Defaults.Keys {
    static let unfinishedDownloads = Key<[UnfinishedDownload]>("unfinished_downloads", default: [])
}
