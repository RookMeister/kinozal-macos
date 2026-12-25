import Foundation

/// Files downloaded earlier that no line on «Загрузки» tells of any more: found in the downloads folder by the names
/// the app gives them (see `DownloadPath`).
enum DownloadSearch {
    /// An episode, and how its season and itself are called on the disk («Сезон 2», «Серия 5»).
    struct Place: Equatable, Sendable {
        let seasonId: String
        let episodeId: String
        let season: String
        let episode: String
    }

    struct Found: Equatable, Sendable {
        /// nil for a film.
        let place: Place?
        let url: URL
        let quality: String
    }

    /// A film's files, the best quality first.
    static func film(title: String, acting: String, in root: URL) -> [Found] {
        films(in: root).compactMap { name -> Found? in
            let quality = DownloadPath.quality(in: name)
            guard DownloadPath.film(title: title, acting: acting, quality: quality) == name else { return nil }
            return Found(place: nil, url: root.appending(path: name, directoryHint: .notDirectory), quality: quality)
        }
        .sorted(by: isBetter)
    }

    /// A series' files, the best quality of each episode first.
    static func episodes(_ places: [Place], title: String, acting: String, in root: URL) -> [Found] {
        guard !places.isEmpty else { return [] }

        // The former folders have the quality in their name: which there are, the disk tells.
        let formerQualities = Set(names(in: root).map(DownloadPath.quality(in:))).subtracting([""])
        var found: [Found] = []

        for (season, places) in Dictionary(grouping: places, by: \.season) {
            func look(_ quality: String, in directory: URL, among files: Set<String>, _ path: (Place) -> DownloadPath) {
                for place in places {
                    let file = path(place).file
                    guard files.contains(file) else { continue }
                    found.append(Found(place: place, url: directory.appending(path: file, directoryHint: .notDirectory), quality: quality))
                }
            }

            let directory = DownloadPath(title: title, acting: acting, season: season, episode: "", quality: "").directory(in: root)
            let files = Set(films(in: directory))
            for quality in Set(files.map(DownloadPath.quality(in:))) {
                look(quality, in: directory, among: files) {
                    DownloadPath(title: title, acting: acting, season: season, episode: $0.episode, quality: quality)
                }
            }

            for quality in formerQualities {
                let directory = DownloadPath.former(title: title, acting: acting, season: season, episode: "", quality: quality).directory(in: root)
                look(quality, in: directory, among: Set(films(in: directory))) {
                    DownloadPath.former(title: title, acting: acting, season: season, episode: $0.episode, quality: quality)
                }
            }
        }
        return found.sorted(by: isBetter)
    }

    private static func names(in directory: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
    }

    /// Whole ones only: aria2 keeps its «.aria2» beside a file that isn't finished.
    private static func films(in directory: URL) -> [String] {
        let all = Set(names(in: directory))
        return all.filter { $0.hasSuffix(".mp4") && !all.contains($0 + ".aria2") }
    }

    private static func isBetter(_ lhs: Found, _ rhs: Found) -> Bool {
        let (left, right) = (height(lhs.quality), height(rhs.quality))
        // «1080p Ultra» over «1080p».
        return left != right ? left > right : lhs.quality.count > rhs.quality.count
    }

    /// «1080p Ultra» → 1080, «4K» → 2160.
    private static func height(_ quality: String) -> Int {
        let number = Int(quality.prefix { $0.isNumber }) ?? 0
        return quality.contains("K") ? number * 540 : number
    }
}
