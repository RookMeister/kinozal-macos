import Defaults
import Foundation
import Synchronization

extension DownloadFolders: Defaults.Serializable {}

extension Defaults.Keys {
    static let downloadFolders = Key<DownloadFolders>("download_folders", default: DownloadFolders())
}

/// The downloads folders on the disk: the app's way into the ones the user picked, kept open while it runs (aria2, its
/// child, gets in the same way).
enum DownloadPlaces {
    enum Failure: LocalizedError {
        case notWritable

        var errorDescription: String? { "В эту папку нельзя записывать. Выберите другую." }
    }

    /// ~/Downloads/КиноЗал («КиноЗал Тест» for the test build). There from the first download on.
    static var standard: URL? {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?
            .appending(path: AppInfo.name, directoryHint: .isDirectory)
    }

    /// By the path a folder was picked at: where it is now.
    private static let opened = Mutex<[String: URL]>([:])

    /// Where new downloads go; nil while the picked folder can't be reached (its disk isn't connected, it was deleted).
    static var current: URL? {
        guard let folder = Defaults[.downloadFolders].current else { return standard }
        return reachable(folder)
    }

    /// Every folder with downloads that can be reached, the current one first.
    static var all: [URL] {
        let folders = Defaults[.downloadFolders]
        let current = folders.current.flatMap(reachable)
        let rest = [standard].compactMap { $0 }.filter(\.isFileOnDisk) + folders.former.compactMap(reachable)
        return (current.map { [$0] } ?? []) + rest
    }

    /// «Загрузки › КиноЗал».
    static var shownName: String {
        guard let path = Defaults[.downloadFolders].current?.path ?? standard.map(realPath) else { return "" }
        // The sandbox's own home is its container: the user's is asked of the system.
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? ""
        let shown = DownloadFolders.shownPath(path, home: home)
        var url = URL(filePath: path, directoryHint: .isDirectory)
        var names: [String] = []
        for _ in shown {
            // As Finder calls it: «Фильмы» for Movies.
            names.insert(FileManager.default.displayName(atPath: url.path(percentEncoded: false)), at: 0)
            url.deleteLastPathComponent()
        }
        return names.joined(separator: " › ")
    }

    /// Opens the picked folders; again after a disk was connected or taken out.
    static func open() {
        for folder in Defaults[.downloadFolders].all where reachable(folder) == nil {
            opened.withLock { $0.removeValue(forKey: folder.path) }?.stopAccessingSecurityScopedResource()

            var isStale = false
            // Without asking for a network disk's password at launch.
            guard let url = try? URL(resolvingBookmarkData: folder.bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &isStale),
                  url.startAccessingSecurityScopedResource()
            else { continue }

            opened.withLock { $0[folder.path] = url }
            if isStale, let bookmark = try? bookmark(url) {
                Defaults[.downloadFolders].renew(folder.path, bookmark: bookmark)
            }
        }
    }

    /// `url`: from the system's panel, which lets the app into it until it quits. The bookmark is for the launches after.
    static func choose(_ url: URL) throws {
        let path = realPath(url)
        if path == standard.map(realPath) {
            reset()
            return
        }
        guard FileManager.default.isWritableFile(atPath: path) else { throw Failure.notWritable }

        let folder = try DownloadFolders.Folder(path: path, bookmark: bookmark(url))
        // One picked before may be a different folder by now, at the same path.
        opened.withLock { _ = $0.removeValue(forKey: path) }
        Defaults[.downloadFolders].choose(folder)
        open()
    }

    static func reset() {
        Defaults[.downloadFolders].choose(nil)
    }

    static func isSame(_ lhs: URL, _ rhs: URL) -> Bool { realPath(lhs) == realPath(rhs) }

    private static func bookmark(_ url: URL) throws -> Data {
        try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// A folder thrown away is found in the Trash by its bookmark: downloads don't go there.
    private static func reachable(_ folder: DownloadFolders.Folder) -> URL? {
        guard let url = opened.withLock({ $0[folder.path] }), url.isFileOnDisk,
              !url.pathComponents.contains(".Trash"), !url.pathComponents.contains(".Trashes")
        else { return nil }
        return url
    }

    /// ~/Downloads in the sandbox is a link in its container. No «/» at the end.
    private static func realPath(_ url: URL) -> String {
        // One that isn't there yet is resolved by the folder it will be in.
        let real = url.isFileOnDisk
            ? url.resolvingSymlinksInPath()
            : url.deletingLastPathComponent().resolvingSymlinksInPath().appending(path: url.lastPathComponent)
        let path = real.path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
