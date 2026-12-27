import Foundation

/// What lets the app into the user's own disk: in the app's own folder, readable by the user only, as the MyShows
/// token is (see `MyShowsToken`).
struct PrivateFile<Value: Codable> {
    let name: String

    private var url: URL? {
        guard let support = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        let folder = support.appending(path: Bundle.main.bundleIdentifier ?? "com.kinozal.mac", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: name, directoryHint: .notDirectory)
    }

    func read() -> Value? {
        url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    func write(_ value: Value) -> Bool {
        guard let url, let data = try? JSONEncoder().encode(value) else { return false }
        do {
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }

    func remove() {
        if let url { try? FileManager.default.removeItem(at: url) }
    }
}
