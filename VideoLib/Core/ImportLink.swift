import Foundation

/// What an imported title is on the site, as the person said it: stronger than what the check would find by the name and
/// the length, and kept through another check or another file. Free of the app, so `scripts/tests` can check it.
struct ImportLink: Codable, Equatable, Sendable {
    /// Its number, page and poster there.
    let titleId: String
    let path: String
    let poster: String
    /// The site numbers the episodes otherwise: which of them is the last watched, and which that is in the file.
    var season: Int?
    var episode: Int?
    var inFile: String?

    var place: EpisodePlace? { season.flatMap { season in episode.map { EpisodePlace(season: season, episode: $0) } } }

    static func written(_ place: EpisodePlace?) -> String { place.map { "\($0.season)|\($0.episode)" } ?? "" }

    /// The last watched one, by the site's numbers. A later file went further: then that has to be told anew.
    func last(_ inFile: EpisodePlace?) -> EpisodePlace? {
        guard let place, self.inFile == Self.written(inFile) else { return inFile }
        return place
    }

    func with(_ place: EpisodePlace, for inFile: EpisodePlace?) -> ImportLink {
        var link = self
        (link.season, link.episode, link.inFile) = (place.season, place.episode, Self.written(inFile))
        return link
    }
}
