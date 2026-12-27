import Foundation

/// The episode a series was last watched at, as «История» has it: a title's page opens there, and one with nothing in
/// «История» opens at its first episode, whichever the site's page has picked. Free of the app, so `scripts/tests` can check it.
struct LastEpisode: Equatable, Sendable {
    let season: String
    let episode: String
    /// The voice-over's number; empty where it isn't known (not watched in this app).
    var acting = ""
    /// Seconds since 1970; only the day, for one not watched in this app.
    let endedAt: Double

    /// `here`: watched in this app, on any of the devices. `site`: watched elsewhere, from the site's list. `file`: from a
    /// file, long ago: they count only where nothing was watched here.
    static func last(here: [LastEpisode], site: [LastEpisode], file: [LastEpisode], calendar: Calendar = .current) -> LastEpisode? {
        if let own = here.max(by: { $0.endedAt < $1.endedAt }) {
            return latest(site.filter { $0.endedAt > own.endedAt }, calendar) ?? own
        }
        return latest(site + file, calendar)
    }

    /// Of one day, the furthest: which was the last that day isn't known.
    private static func latest(_ all: [LastEpisode], _ calendar: Calendar) -> LastEpisode? {
        var last: (one: LastEpisode, day: Date, place: EpisodePlace)?
        for one in all {
            guard let place = EpisodePlace(season: one.season, episode: one.episode) else { continue }
            let day = calendar.startOfDay(for: Date(timeIntervalSince1970: one.endedAt))
            if let last, day < last.day || (day == last.day && place <= last.place) { continue }
            last = (one, day, place)
        }
        return last?.one
    }
}
