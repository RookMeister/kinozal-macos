import Foundation

/// An episode just out of a series the user watches or follows.
struct NewEpisode: Sendable {
    /// The series' number on the site.
    let id: String
    let movie: MovieSimple
    /// «5 сезон, 8 серия».
    let place: String

    /// The newest release per series, for series in the continue list or ones the account follows, not watched yet
    /// (`LocalWatched.isWatched`, in any voice-over, nor reached by the site); twenty at most.
    static func all(in groups: [SeriesUpdateGroup], watchList: [MovieWatchLater], watchedHere: LocalWatched) -> [NewEpisode] {
        let places = MovieWatchLater.places(in: watchList)
        let stops = SiteStop.all(in: watchList)
        let covers = Dictionary(watchList.filter { !$0.cover.isEmpty }.compactMap { movie in movie.watchLaterId.id.map { ($0, movie.cover) } }) { first, _ in first }

        var seen: Set<String> = []
        return Array(groups.flatMap(\.releasedEpisodes).compactMap { item -> NewEpisode? in
            guard let id = item.seriesId.id, !seen.contains(id), places[id] != nil || item.tracked,
                  !watchedHere.isWatched(id, item.place), stops[id]?.reaches(item.place) != true
            else { return nil }

            seen.insert(id)
            return NewEpisode(
                id: id,
                movie: MovieSimple(movieId: item.seriesId, name: item.seriesName, poster: covers[id]),
                place: place(of: item)
            )
        }.prefix(20))
    }

    var releaseKey: String { Self.releaseKey(id: id, place: place) }

    fileprivate static func releaseKey(id: String, place: String) -> String { "\(id)|\(place)" }

    /// «5 сезон, 8 серия».
    fileprivate static func place(of item: SeriesUpdateItem) -> String {
        [item.season.withoutBrackets, item.releasedEpisode.trimmingCharacters(in: .whitespacesAndNewlines)]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

extension SeriesUpdateItem {
    /// One episode in the feed: the series' number and «(2 сезон)5 серия».
    var releaseKey: String { NewEpisode.releaseKey(id: seriesId.id ?? seriesId, place: NewEpisode.place(of: self)) }
}
