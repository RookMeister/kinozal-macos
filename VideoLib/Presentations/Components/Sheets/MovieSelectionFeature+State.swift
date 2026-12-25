import Defaults
import Foundation

// What the page says of the title: what «Смотреть» starts, where you stopped, what's watched and how far.
extension MovieSelectionFeature.State {
    typealias Stop = MovieSelectionFeature.Stop

    /// The finished place, unless it was left partway on this Mac.
    private var watchedPlace: EpisodePlace? {
        guard let finishedPlace else { return nil }
        let left = positions.first { key, _ in
            let parts = key.split(separator: "|")
            return parts.count == 2 && EpisodePlace(season: String(parts[0]), episode: String(parts[1])) == finishedPlace
        }?.value
        if let left, left >= 30, !isFinished(left) { return nil }
        return finishedPlace
    }

    /// Everything the player needs, once a voice-over, an episode (for a series) and a quality are ready.
    var playerData: PlayerData? { playerData() }

    /// The same, «С начала» (`startOver`): the player then ignores where it was left. What's downloaded in this voice-over
    /// plays from the file, without waiting for the site's stream; the rest streams.
    func playerData(startOver: Bool = false) -> PlayerData? {
        guard let details, let selectedActing else { return nil }
        if details.series != nil, selectedEpisode == nil { return nil }

        let downloaded = OfflineTitle.downloaded(titleId: details.movieId.id, name: details.nameRussian, acting: selectedActing, seasons: details.series == nil ? nil : seasons ?? [])
        let file = downloaded?.file(selectedSeason, selectedEpisode)
        let quality = selectedQuality ?? file.map { file in details.movieId.id.flatMap { Defaults[.titleQualities][$0] } ?? file.quality }

        guard let quality, let movie = file?.movie ?? movie, !movie.needPremium else { return nil }
        return PlayerData(details: details, selectedActing: selectedActing, seasons: seasons, selectedSeason: selectedSeason, selectedEpisode: selectedEpisode, selectedQuality: quality, movie: movie, startOver: startOver, offline: downloaded)
    }

    static func positionKey(_ season: MovieSeason?, _ episode: MovieEpisode?) -> String {
        Viewing.itemKey(season?.seasonId, episode?.episodeId)
    }

    /// The length the site gives, in seconds: a film's, or a series' usual episode (episodes run a little
    /// longer or shorter, so for a series it is an estimate).
    var nominalDuration: Double? {
        guard let minutes = details?.duration, minutes >= 10 else { return nil }
        return Double(minutes * 60)
    }

    /// The player's mark: left in the last 90 s of the real stream (the credits) or played to its end. It knows the
    /// stream's length, so this is what counts; the player starts such a one from 0.
    static func isPlayedToEnd(_ position: Double) -> Bool {
        position >= PlayerFeature.watchedMark
    }

    /// Watched: only the player's mark. The site's minutes are nominal (a stream runs a few longer or shorter), so
    /// guessing from them would have the page say «Смотреть» where the player then resumes, or the other way
    /// round; the player knows the real length and marks the credits itself.
    func isFinished(_ position: Double) -> Bool {
        Self.isPlayedToEnd(position)
    }

    /// Where the chosen episode or film was left, past its first 10 s and before its end: the page offers
    /// «Продолжить с 12:34» and «С начала».
    var resumePosition: Double? {
        guard let position = positions[Self.positionKey(selectedSeason, selectedEpisode)], position >= 10, !isFinished(position) else { return nil }
        return position
    }

    /// Where you stopped: what was played here since the page opened; else the site's mark (signed in, so it
    /// knows the other devices too); else this Mac's last choice.
    var stop: Stop? {
        if let latestPosition, latestPosition != selectPosition, let stop = Stop(latestPosition) { return stop }
        if let ownStop { return ownStop }
        // The episode the site's page has picked is where you stopped only for a title in your list there: for one
        // you never watched it picks one anyway (often the last), and everything before it would be ticked.
        if Defaults[.isLoggedIn] { return SiteStop(details?.series, titleId: details?.movieId.id) != nil ? details?.series.map(Stop.init) : nil }
        return selectPosition.flatMap(Stop.init)
    }

    /// Where a series opens: the stop, or the site's own pick when there's none (without an account it marks
    /// an episode too, which isn't where you stopped, so it never ticks anything).
    var openingPoint: Stop? {
        stop ?? details?.series.map(Stop.init)
    }

    /// Ticked and dimmed: by the one rule (`LocalWatched.isWatched`), in any voice-over; or played to its end here just
    /// now. Never by the site alone.
    func isWatched(_ season: MovieSeason, _ episode: MovieEpisode) -> Bool {
        if positions[Self.positionKey(season, episode)].map(isFinished) == true { return true }
        return watchedHere.isWatched(selectedActing?.voiceId, EpisodePlace(season: season.seasonId, episode: episode.episodeId))
    }

    /// A series whose last episode out in this voice-over is watched, with nothing left partway: «Смотреть» has nothing
    /// to offer, and the next episode stands in its place. Nil while there is something to play.
    var nextEpisodeNote: NextEpisodeNote? {
        guard let details, details.series != nil, resumePosition == nil,
              let season = seasons?.last(where: { !$0.episodes.isEmpty }), let episode = season.episodes.last,
              isWatched(season, episode)
        else { return nil }
        return NextEpisodeNote(after: EpisodePlace(season: season.seasonId, episode: episode.episodeId), schedule: EpisodeSchedule(details.schedule).days, now: .now)
    }

    /// КиноЗал: the banner's watched button — the title's tick on the site where it has one, else what's watched here:
    /// the film, or a series' chosen episode.
    var isTitleWatched: Bool {
        details?.series != nil ? isSeriesWatched : isFilmWatched
    }

    /// In the site's list: the whole of it. The chosen episode may well be watched while the season goes on (the last
    /// one out in this voice-over); its own card says so.
    private var isSeriesWatched: Bool {
        if let siteWatched { return siteWatched || watchedPlace != nil }
        guard let selectedSeason, let selectedEpisode else { return false }
        return isWatched(selectedSeason, selectedEpisode)
    }

    /// Unticked on the site, it's still watched when the player has it played to its end.
    private var isFilmWatched: Bool {
        if siteWatched == true { return true }
        if siteWatched == nil, let id = selectedActing?.voiceId, watchedHere.films.contains(id) { return true }
        return positions[Self.positionKey(nil, nil)].map(isFinished) ?? false
    }

    /// How far into an episode you got (0…1): against its real length where the player saved it, else the site's
    /// usual one; from 30 s in until it's watched.
    func progress(_ season: MovieSeason, _ episode: MovieEpisode) -> Double? {
        let key = Self.positionKey(season, episode)
        guard let position = positions[key], position >= 30, let length = durations[key] ?? nominalDuration,
              !isWatched(season, episode)
        else { return nil }
        return min(1, position / length)
    }
}
