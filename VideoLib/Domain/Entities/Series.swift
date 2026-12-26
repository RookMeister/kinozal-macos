import Foundation

struct Series: Codable, Hashable {
    let acting: String
    let season: String
    let episode: String
    /// All there is in this voice acting, as the page has it. Not kept on disk.
    var seasons: [MovieSeason]?

    private enum CodingKeys: CodingKey { case acting, season, episode }

    init(acting: String, season: String, episode: String, seasons: [MovieSeason]? = nil) {
        (self.acting, self.season, self.episode, self.seasons) = (acting, season, episode, seasons)
    }
}
