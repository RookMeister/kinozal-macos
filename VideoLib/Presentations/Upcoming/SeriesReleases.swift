import Foundation

/// КиноЗал: what's coming of a series you're watching, for «Скоро выйдет».
struct SeriesReleases: Equatable, Identifiable, Sendable {
    let movie: MovieSimple
    /// Aired in the last days, and the site doesn't have it yet.
    let late: EpisodeRelease?
    /// From today on, the nearest first.
    let upcoming: [EpisodeRelease]

    var id: String { movie.movieId }
    /// The one its row is about.
    var next: EpisodeRelease? { late ?? upcoming.first }

    init?(_ movie: MovieWatchLater, airing: SeasonAiring?, now: Date) {
        guard let airing, let place = movie.place else { return nil }
        self.movie = movie.simple
        late = movie.isCaughtUp ? airing.late(after: place, now: now) : nil
        upcoming = airing.upcoming(after: place, now: now)
        if late == nil, upcoming.isEmpty { return nil }
    }

    /// `movie.simple` is a new value each time (its id): what's shown is what counts.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.movie.movieId == rhs.movie.movieId && lhs.late == rhs.late && lhs.upcoming == rhs.upcoming
    }
}
