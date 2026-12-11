import Foundation

/// КиноЗал: how far the site's schedule takes the season a series is watched in, kept between launches. «Досмотреть»
/// only says there's nothing more to play; whether the season is over or the next episode comes out in a week is
/// known from the title's page. A season's schedule is there whole from the start, so it's read once.
struct SeasonAiring: Codable, Hashable, Sendable {
    let season: Int
    /// The last episode the schedule gives a date for, and that date; nil when it gives none.
    let lastEpisode: Int?
    let lastDay: Date?

    /// Days an aired episode may take to reach the site (a voice-over still on its way).
    private static let arrivalDays = 30

    /// Whether the season goes on after the episode you're on.
    func continues(after place: EpisodePlace, now: Date) -> Bool {
        guard place.season == season, let lastEpisode, let lastDay, lastEpisode > place.episode else { return false }
        return now.timeIntervalSince(lastDay) <= Double(Self.arrivalDays) * 86400
    }
}
