import Foundation

/// Where a series' episode is saved: «Название [Озвучка]/Сезон 2/Серия 5 [1080p].mp4». One folder per voice-over, the
/// quality in the file's name, as a film has it.
struct DownloadPath: Equatable, Sendable {
    let folders: [String]
    let file: String

    /// The longest name a file system takes.
    private static let limit = 255

    init(title: String, acting: String, season: String, episode: String, quality: String) {
        folders = [Self.name(title, tags: [acting]), Self.name(season)]
        file = Self.name(episode, tags: [quality], suffix: ".mp4")
    }

    /// Before: the quality was on the title's folder, «Название [1080p] [Озвучка]/Сезон 2/Серия 5.mp4».
    private init(formerTitle title: String, acting: String, season: String, episode: String, quality: String) {
        folders = [Self.name(title, tags: [quality, acting]), Self.name(season)]
        file = Self.name(episode, suffix: ".mp4")
    }

    static func former(title: String, acting: String, season: String, episode: String, quality: String) -> DownloadPath {
        DownloadPath(formerTitle: title, acting: acting, season: season, episode: episode, quality: quality)
    }

    func directory(in root: URL) -> URL {
        folders.reduce(root) { $0.appending(path: $1, directoryHint: .isDirectory) }
    }

    /// The name is shortened, never the tags. «/» is shown by Finder where a name has «:», and the other way round.
    private static func name(_ name: String, tags: [String] = [], suffix: String = "") -> String {
        let end = tags.filter { !$0.isEmpty }.map { " [\($0)]" }.joined() + suffix
        let room = max(1, limit - end.count)
        let short = name.count > room ? "\(name.prefix(max(1, room - 3)))..." : name
        return (short + end).replacingOccurrences(of: ":", with: ".").replacingOccurrences(of: "/", with: ":")
    }
}
