import Defaults
import Foundation

/// КиноЗал: what the site's list says of a title, kept between launches: its page and the franchise rows say at once
/// whether it's watched and when, instead of after asking the site.
struct TitleMark: Codable, Hashable, Sendable, Defaults.Serializable {
    /// The site's «Просмотрен» tick.
    var ticked: Bool
    /// Ticked, or a series watched up to its season's end (as the library's «Просмотрен»).
    var finished: Bool
    /// The day it was last watched.
    var date: Date?
    /// Where the site says you are in a series.
    var season: Int?
    var episode: Int?

    var place: EpisodePlace? { season.flatMap { season in episode.map { EpisodePlace(season: season, episode: $0) } } }
    var finishedPlace: EpisodePlace? { finished ? place : nil }
}

extension Defaults.Keys {
    /// By the title's number on the site. Rewritten with every answer of the site's list.
    static let titleMarks = Key<[String: TitleMark]>("title_marks", default: [:])
}

extension TitleMark {
    /// The whole list, as the site has just sent it.
    static func save(_ list: [MovieWatchLater], now: Date = .now) {
        let seasons = Defaults[.seasonsAiring]
        let overrides = Defaults[.watchingOverrides]
        var marks: [String: TitleMark] = [:]
        for movie in list {
            guard let id = movie.watchLaterId.id else { continue }
            marks[id] = TitleMark(movie, airing: seasons[id], override: overrides[id], now: now)
        }
        if marks != Defaults[.titleMarks] { Defaults[.titleMarks] = marks }
    }

    /// One title's again: its list was changed by hand.
    static func save(_ movie: MovieWatchLater, now: Date = .now) {
        guard let id = movie.watchLaterId.id, !movie.isFromBookmarks else { return }
        Defaults[.titleMarks][id] = TitleMark(movie, airing: Defaults[.seasonsAiring][id], override: Defaults[.watchingOverrides][id], now: now)
    }

    /// The site has no minutes for an episode, only the one you're on: on a season's last one, with nothing more offered,
    /// it counts as watched. Unless the title was put back in another list by hand since.
    private init(_ movie: MovieWatchLater, airing: SeasonAiring?, override: WatchingOverride?, now: Date) {
        let place = movie.place
        let day = movie.day(now: now)
        let goesOn = place.flatMap { airing?.continues(after: $0, now: now) } ?? false
        let putBack = override?.holds(since: day) ?? false
        self.init(
            ticked: movie.watched,
            finished: movie.watched || (movie.isCaughtUp(airing: airing) && !goesOn && !putBack),
            date: day,
            season: place?.season,
            episode: place?.episode
        )
    }

    static func set(_ id: String?, ticked: Bool) {
        guard let id, var mark = Defaults[.titleMarks][id] else { return }
        mark.ticked = ticked
        mark.finished = ticked
        Defaults[.titleMarks][id] = mark
    }
}

/// Whether a title is watched and on which day: by the site's list, else by what this Mac played to its end.
struct WatchedStatus: Hashable, Sendable {
    var watched: Bool
    var date: Date?

    init(mark: TitleMark?, history: WatchHistory?) {
        // A series' last episode played to its end doesn't make the series watched.
        let playedHere = history.flatMap { $0.season.isEmpty && $0.position >= PlayerFeature.watchedMark ? Date(timeIntervalSince1970: $0.updatedAt) : nil }
        let finished = mark.map { $0.finished && ($0.ticked || history?.isPartway(at: $0.place, siteDay: $0.date) != true) } ?? false
        watched = finished || playedHere != nil
        date = finished ? mark?.date ?? playedHere : playedHere
    }

    /// «Просмотрено 11 декабря».
    static func text(_ date: Date?, now: Date = .now) -> String {
        date.map { "Просмотрено \(ReleaseDay.past($0, now: now))" } ?? "Просмотрено"
    }
}
