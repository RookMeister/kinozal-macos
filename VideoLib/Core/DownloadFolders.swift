import Foundation

/// The folders picked for downloads instead of ~/Downloads/КиноЗал: where new ones go, and the former ones, whose files
/// go on playing (and what was begun there is finished there).
struct DownloadFolders: Codable, Hashable, Sendable {
    struct Folder: Codable, Hashable, Sendable {
        let path: String
        /// The sandbox lets the app into a folder of the user's only by this, launch after launch.
        var bookmark: Data
    }

    /// nil: ~/Downloads/КиноЗал.
    private(set) var current: Folder?
    /// The latest first.
    private(set) var former: [Folder] = []

    var all: [Folder] { (current.map { [$0] } ?? []) + former }

    /// nil: back to ~/Downloads/КиноЗал.
    mutating func choose(_ folder: Folder?) {
        former = all.filter { $0.path != folder?.path }
        current = folder
    }

    /// A fresh bookmark for a folder that was moved or renamed since. The path stays: it's what the folder is known by.
    mutating func renew(_ path: String, bookmark: Data) {
        if current?.path == path { current?.bookmark = bookmark }
        for index in former.indices where former[index].path == path { former[index].bookmark = bookmark }
    }

    /// What of the path is shown: from the home folder («Movies», «Кино») or from the disk («SSD», «Кино»).
    static func shownPath(_ path: String, home: String) -> [String] {
        let parts = path.split(separator: "/").map(String.init)
        let homeParts = home.split(separator: "/").map(String.init)
        if parts.count > homeParts.count, parts.starts(with: homeParts) { return Array(parts.dropFirst(homeParts.count)) }
        if parts.count > 1, parts[0] == "Volumes" { return Array(parts.dropFirst()) }
        return parts
    }
}
