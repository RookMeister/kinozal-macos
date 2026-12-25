import Defaults
import Foundation

/// The downloaded files of one title in one voice-over, for the player: with no connection it moves between those only;
/// opened from the title's page (`streamsRest`), what isn't downloaded comes from the site.
struct OfflineTitle: Codable, Hashable, Sendable {
    struct File: Codable, Hashable, Sendable {
        /// nil for a film.
        let seasonId: String?
        let episodeId: String?
        let url: URL
        let quality: String

        /// Not deleted since.
        var isOnDisk: Bool { url.isFileOnDisk }

        /// What the player plays: the file as the only stream.
        var movie: MovieVideo {
            MovieVideo(videos: [.init(quality: quality, urls: [url], needAccount: false, needPremium: false)], subtitles: [], needPremium: false, thumbnails: nil)
        }
    }

    /// Some may have been deleted since (see `file`).
    let files: [File]
    /// nil in a player window restored from before this was kept.
    var streamsRest: Bool?

    /// It has nothing but the files.
    var isOnlyFiles: Bool { streamsRest != true }

    /// The episode's file (a film's: nil, nil); one deleted since doesn't count where the site has the episode too.
    func file(_ season: MovieSeason?, _ episode: MovieEpisode?) -> File? {
        files.first { $0.seasonId == season?.seasonId && $0.episodeId == episode?.episodeId && (isOnlyFiles || $0.isOnDisk) }
    }

    /// What was downloaded of the title in this voice-over, the latest download of each first; then the files in the
    /// downloads folder that nothing is remembered of, by their names. nil when there's nothing.
    /// `seasons`: nil for a film.
    static func downloaded(titleId: String?, name: String, acting: MovieVoiceActing, seasons: [MovieSeason]?, among downloads: [FinishedDownload] = Defaults[.finishedDownloads]) -> OfflineTitle? {
        guard let titleId else { return nil }
        let files = downloads.compactMap { item -> File? in
            guard item.movie.movieId.id == titleId else { return nil }
            if let data = item.data { return data.acting.translatorId == acting.translatorId ? File(data, url: item.fileURL) : nil }
            // From before the history kept whose file it is: by its line there.
            guard let line = DownloadLine(item.detail), LocalWatched.voiceKey(line.acting) == LocalWatched.voiceKey(acting.name) else { return nil }
            return File(seasonId: line.season, episodeId: line.episode, url: item.fileURL, quality: line.quality)
        }
        let all = files + unlisted(titleId: titleId, name: name, acting: acting, seasons: seasons, among: downloads)
        return all.isEmpty ? nil : OfflineTitle(files: all, streamsRest: true)
    }

    /// Two titles may share a name (a film and its remake), and the files' names don't tell them apart: what is known to
    /// be another title's isn't taken.
    private static func unlisted(titleId: String, name: String, acting: MovieVoiceActing, seasons: [MovieSeason]?, among downloads: [FinishedDownload]) -> [File] {
        // The former folders too: changing the folder leaves the files where they are.
        let roots = DownloadPlaces.all

        func path(_ url: URL) -> String { url.path(percentEncoded: false) }
        /// «Название [Озвучка]» of an episode's file.
        func titleFolder(_ url: URL) -> String { url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent }

        let known = Set(downloads.map { path($0.fileURL) })
        let found: [DownloadSearch.Found]
        if let seasons {
            let places = seasons.flatMap { season in
                season.episodes.map {
                    DownloadSearch.Place(seasonId: season.seasonId, episodeId: $0.episodeId, season: season.nameOnDisk, episode: $0.nameOnDisk)
                }
            }
            let others = Set(downloads.filter { $0.movie.movieId.id != titleId }.map { titleFolder($0.fileURL) })
            found = roots.flatMap { DownloadSearch.episodes(places, title: name, acting: acting.name, in: $0) }.filter { !others.contains(titleFolder($0.url)) }
        } else {
            found = roots.flatMap { DownloadSearch.film(title: name, acting: acting.name, in: $0) }
        }
        return found
            .filter { !known.contains(path($0.url)) }
            .map { File(seasonId: $0.place?.seasonId, episodeId: $0.place?.episodeId, url: $0.url, quality: $0.quality) }
    }
}

extension OfflineTitle.File {
    init(_ data: DownloadData, url: URL) {
        self.init(seasonId: data.season?.seasonId, episodeId: data.episode?.episodeId, url: url, quality: data.quality)
    }
}

extension FinishedDownload {
    /// The player's data for this file: the title as it was when downloaded, and the episodes of it in this voice-over
    /// that are on disk too, in order. nil when it isn't known whose file it is (see `DownloadIdentity`).
    func playerData(among downloads: [FinishedDownload]) -> PlayerData? {
        guard let data else { return nil }

        guard let season = data.season, let episode = data.episode else {
            let file = OfflineTitle.File(seasonId: nil, episodeId: nil, url: fileURL, quality: data.quality)
            return PlayerData(details: data.details, selectedActing: data.acting, seasons: nil, selectedSeason: nil, selectedEpisode: nil, selectedQuality: data.quality, movie: file.movie, offline: OfflineTitle(files: [file]))
        }

        // This one first: of an episode downloaded in two qualities, the one asked for plays.
        let same = [self] + downloads.filter {
            $0.id != id && $0.data?.details.movieId == data.details.movieId && $0.data?.acting.translatorId == data.acting.translatorId && $0.isOnDisk
        }

        var files: [OfflineTitle.File] = []
        var episodes: [String: [MovieEpisode]] = [:]
        var seasons: [MovieSeason] = []
        for item in same {
            guard let its = item.data, let itsSeason = its.season, let itsEpisode = its.episode else { continue }
            guard !files.contains(where: { $0.seasonId == itsSeason.seasonId && $0.episodeId == itsEpisode.episodeId }) else { continue }
            files.append(.init(its, url: item.fileURL))
            episodes[itsSeason.seasonId, default: []].append(itsEpisode)
            if !seasons.contains(where: { $0.seasonId == itsSeason.seasonId }) { seasons.append(itsSeason) }
        }

        func inOrder(_ lhs: String, _ rhs: String) -> Bool { lhs.compare(rhs, options: .numeric) == .orderedAscending }
        let all = seasons
            .sorted { inOrder($0.seasonId, $1.seasonId) }
            .map { $0.with(episodes: episodes[$0.seasonId, default: []].sorted { inOrder($0.episodeId, $1.episodeId) }) }
        guard let file = files.first, let current = all.first(where: { $0.seasonId == season.seasonId }) else { return nil }

        return PlayerData(
            details: data.details.with(schedule: same.flatMap { $0.data?.details.schedule ?? [] }),
            selectedActing: data.acting, seasons: all, selectedSeason: current, selectedEpisode: episode,
            selectedQuality: data.quality, movie: file.movie, offline: OfflineTitle(files: files)
        )
    }
}

extension MovieEpisode {
    /// «Серия 5»: its file's name, without the quality.
    var nameOnDisk: String { String(localized: "key.episode-\(name.contains(/^\d/) ? name : episodeId)") }
}

extension MovieSeason {
    /// «Сезон 2»: its folder's name.
    var nameOnDisk: String { String(localized: "key.season-\(name.contains(/^\d/) ? name : seasonId)") }

    func with(episodes: [MovieEpisode]) -> MovieSeason {
        MovieSeason(seasonId: seasonId, name: name, episodes: episodes, isSelected: isSelected, url: url, id: id)
    }
}

extension MovieDetailed {
    func with(schedule: [SeriesScheduleGroup]?) -> MovieDetailed {
        MovieDetailed(movieId: movieId, nameRussian: nameRussian, nameOriginal: nameOriginal, hposter: hposter, poster: poster, duration: duration, description: description, releaseDate: releaseDate, countries: countries, ageRestriction: ageRestriction, rated: rated, rating: rating, votes: votes, imdbRating: imdbRating, kpRating: kpRating, waRating: waRating, genres: genres, lists: lists, collections: collections, slogan: slogan, schedule: schedule, franchise: franchise, producer: producer, actors: actors, available: available, comingSoon: comingSoon, favs: favs, voiceActing: voiceActing, series: series, voiceActingRating: voiceActingRating, watchAlsoMovies: watchAlsoMovies, commentsCount: commentsCount, year: year, id: id)
    }

    /// Only what playing the file needs (the names, the facts under the pause screen, MyShows' match): the history of
    /// downloads is kept in the settings, and a whole page per file would swell it. `series` goes too: where the site
    /// had you on the day of the download says nothing later.
    func forPlayback(season: MovieSeason?, episode: MovieEpisode?) -> MovieDetailed {
        let place = season.flatMap { season in episode.flatMap { EpisodePlace(season: season.seasonId, episode: $0.episodeId) } }
        let schedule: [SeriesScheduleGroup]? = place.flatMap { place in
            let items = (self.schedule ?? []).flatMap(\.items).filter { EpisodePlace($0.title) == place }
            return items.isEmpty ? nil : [SeriesScheduleGroup(name: "", items: items)]
        }
        return MovieDetailed(movieId: movieId, nameRussian: nameRussian, nameOriginal: nameOriginal, hposter: "", poster: poster, duration: duration, description: description, releaseDate: nil, countries: nil, ageRestriction: ageRestriction, rated: false, imdbRating: imdbRating, kpRating: kpRating, waRating: nil, genres: genres, lists: nil, collections: nil, slogan: nil, schedule: schedule, franchise: nil, producer: nil, actors: nil, available: true, comingSoon: false, favs: "", voiceActing: nil, series: nil, voiceActingRating: nil, watchAlsoMovies: [], commentsCount: 0, year: year, id: id)
    }
}

extension DownloadData {
    /// For the history: the title and this very episode, without the rest of the page and the season.
    var forPlayback: DownloadData {
        DownloadData(
            details: details.forPlayback(season: season, episode: episode), acting: acting,
            season: season.map { season in season.with(episodes: episode.map { [$0] } ?? []) }, episode: episode,
            quality: quality, subtitles: subtitles, id: id
        )
    }
}
