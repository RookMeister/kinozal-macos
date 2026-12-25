import Foundation

/// This Mac's history didn't open at launch: what became of it, told over the main window. Free of the database library,
/// so `scripts/tests` can check it.
enum HistoryTrouble: Equatable, Sendable {
    /// The file is damaged: it's put aside, here, and a new history is started.
    case replaced(URL)
    /// The file is where it was but can't be used now: this launch's viewings aren't kept.
    case unavailable

    /// Whether to start a new history, by SQLite's primary code for what went wrong. Not for what passes by itself: the
    /// disk is full, the file is in use or can't be read now. Then the history stays for the next launch.
    static func needsNew(_ code: Int32?) -> Bool {
        // PERM, BUSY, LOCKED, NOMEM, READONLY, IOERR, FULL, CANTOPEN, AUTH.
        guard let code else { return true }
        return ![3, 5, 6, 7, 8, 10, 13, 14, 23].contains(code)
    }

    /// Moves the file, with what SQLite keeps beside it, to «VideoLib-broken-<date>.db». nil: it couldn't be moved.
    static func putAside(_ file: URL, now: Date = .now) -> URL? {
        let old = file.path(percentEncoded: false)
        let aside = file.deletingPathExtension().path(percentEncoded: false) + "-broken-\(Int(now.timeIntervalSince1970)).db"
        do { try FileManager.default.moveItem(atPath: old, toPath: aside) } catch { return nil }
        for suffix in ["-wal", "-shm"] { try? FileManager.default.moveItem(atPath: old + suffix, toPath: aside + suffix) }
        return URL(filePath: aside)
    }
}
