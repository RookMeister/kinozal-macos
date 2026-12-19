import Defaults
import Dependencies
import Foundation

/// Whose file a download from before the history kept it is: from the title's page when there's a connection (names,
/// IMDb and the voice-overs, as for a new download), else from its line in the history and what's known offline.
enum DownloadIdentity {
    static func find(_ item: FinishedDownload) async -> DownloadData? {
        if let data = item.data { return data }
        guard let line = DownloadLine(item.detail) else { return nil }

        if !Connectivity.shared.isOffline {
            @Dependency(\.getMovieDetailsUseCase) var getMovieDetailsUseCase
            if let details = try? await getMovieDetailsUseCase(movieId: item.movie.movieId),
               let acting = details.voiceActing?.first(where: { LocalWatched.voiceKey($0.name) == LocalWatched.voiceKey(line.acting) })
            {
                let data = data(line, details: details, acting: acting)
                await keep(data, for: item)
                return data
            }
        }
        return offline(item, line)
    }

    /// Kept with the download, so it's found once and then plays with no connection.
    @MainActor
    private static func keep(_ data: DownloadData, for item: FinishedDownload) {
        guard let index = Defaults[.finishedDownloads].firstIndex(where: { $0.id == item.id }), Defaults[.finishedDownloads][index].data == nil else { return }
        Defaults[.finishedDownloads][index].data = data
    }

    /// The voice-over's number by its name, when some page has shown it. Not kept: the page knows more.
    private static func offline(_ item: FinishedDownload, _ line: DownloadLine) -> DownloadData? {
        guard let titleId = item.movie.movieId.id else { return nil }
        let key = LocalWatched.voiceKey(line.acting)
        guard let acting = Defaults[.actingNames].first(where: { LocalWatched.voiceKey($0.value) == key }) else { return nil }
        let details = MovieDetailed(movieId: item.movie.movieId, nameRussian: item.movie.name ?? "", nameOriginal: nil, hposter: "", poster: item.movie.poster ?? "", duration: nil, description: "", releaseDate: nil, countries: nil, ageRestriction: nil, rated: false, imdbRating: nil, kpRating: nil, waRating: nil, genres: nil, lists: nil, collections: nil, slogan: nil, schedule: nil, franchise: nil, producer: nil, actors: nil, available: true, comingSoon: false, favs: "", voiceActing: nil, series: nil, voiceActingRating: nil, watchAlsoMovies: [], commentsCount: 0, year: nil)
        return data(line, details: details, acting: MovieVoiceActing(name: acting.value, voiceId: titleId, translatorId: acting.key, isCamrip: "0", isAds: "0", isDirector: "0", isPremium: false, isSelected: true, url: nil))
    }

    private static func data(_ line: DownloadLine, details: MovieDetailed, acting: MovieVoiceActing) -> DownloadData {
        let episode = line.episode.map { MovieEpisode(episodeId: $0, name: $0, isSelected: true, url: nil) }
        let season = line.season.map { MovieSeason(seasonId: $0, name: $0, episodes: episode.map { [$0] } ?? [], isSelected: true, url: nil) }
        return DownloadData(details: details, acting: acting, season: season, episode: episode, quality: line.quality).forPlayback
    }
}
