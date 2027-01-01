import AVKit
import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI

/// Where the stream is going to start, and how long it was last time.
struct AwaitedStart: Equatable, Sendable {
    let seconds: Double
    let duration: Double?
}

@Reducer
struct PlayerFeature {
    @ObservableState
    struct State: Equatable {
        let poster: String
        let name: String
        let favs: String
        /// The title's id on the site, for another voice-over's seasons.
        let movieId: String
        /// The title's voice-overs, to switch between during playback, and each one's share of the viewers.
        let actings: [MovieVoiceActing]
        let popularity: [MovieVoiceActingRating]
        /// For the pause screen: the title's description as one paragraph, its facts («2024 · Драма, Триллер · 16+»)
        /// and the site's schedule, for the episodes' names.
        let synopsis: String?
        let facts: [String]
        let schedule: EpisodeSchedule
        let hideMainWindow = Defaults[.hideMainWindow]
        let times: [Int]
        /// The title as MyShows' scrobble describes it (names, year, IMDb); the episode is filled in per report.
        let myShowsTitle: MyShowsItem
        /// Whose history it's watched into: signed in to another account since, nothing more is kept or sent.
        let account = Defaults[.historyAccount]
        /// None at all before the first one, which takes over what was here.
        var isOwnHistory: Bool { account == nil || account == Defaults[.historyAccount] }

        var voiceActing: MovieVoiceActing

        var seasons: [MovieSeason]?
        var season: MovieSeason?
        var episode: MovieEpisode?
        var movie: MovieVideo
        var quality: String
        /// The quality for the site's streams: a downloaded file has its own.
        var streamQuality: String
        /// The downloaded files in this voice-over (see `OfflineTitle`).
        var offline: OfflineTitle?
        /// What's on is a downloaded file.
        var playsFile: Bool { movie.videos.first?.urls.first?.isFileURL == true }
        /// The subtitles beside the file, and the ones on (the player draws them itself).
        var subtitleFiles: [SubtitleFile] = []
        var subtitleCues: SubtitleCues?

        var isReady = false
        var currentTime = 0.0
        var duration = Double.greatestFiniteMagnitude
        var loadedTimeRanges: [CMTimeRange] = []
        var isPlaying = true
        var isLoading = true
        var isMaskShow = true
        var timer: Int?
        var nextTimer: CGFloat?
        var error: EquatableError?
        var subtitles: String?
        var subtitlesOptions: [SubtitleOption] = []
        /// The ones on here: what was chosen is remembered for the title, but this episode or voice-over may not have them.
        var shownSubtitles: String? { subtitlesOptions.first { $0.tag == subtitles }?.tag }
        var thumbnails: WebVTT?
        var routesDetected = false
        var isPictureInPictureActive = false
        var isPictureInPicturePossible = false
        var isFocused = false
        var isDismissed = false

        var rate = Defaults[.rate]
        var isMuted = Defaults[.isMuted]
        var volume = Defaults[.volume]
        /// The stream's length once the player knows it (nil before: it starts as greatestFiniteMagnitude).
        var knownDuration: Double? {
            duration > 0 && duration < .greatestFiniteMagnitude ? duration : nil
        }

        /// What a key just did, shown for a moment over the picture.
        var hud: HUD?
        var playerFullscreen = Defaults[.playerFullscreen]
        /// A few seconds into a pause with nothing touched: the picture dims and says what's on, Netflix-style.
        var isPauseScreenShown = false
        var pauseReason: PauseReason = .user
        /// «Смотреть титры»: the next-episode card stays away for the rest of this episode.
        var isNextDismissed = false
        /// Episodes played to the end in this window («season-episode»), ticked in «Серии» besides the site's.
        var finishedEpisodes: Set<String> = []
        /// Watched on this Mac before, in any voice-over (see `LocalWatched`).
        var watchedHere = LocalWatched()

        var videoGravity = Defaults[.videoGravity]
        var ambientLight = Defaults[.ambientLight]
        var mediaControlButtonIsSeeking = Defaults[.mediaControlButtonIsSeeking]
        var isMaskLocked = false
        /// A menu is open (the settings, the subtitles, the menu bar): the pause screen waits.
        var isMenuTracking = false
        var pendingSeek: Double?
        /// Where this stream starts is settled (the saved place is read, or it was told where). Until then jumps, play and
        /// pause are only remembered, and the player's own time isn't the place.
        var isPlaced = false
        /// ±10 s pressed before that: added to the saved place once it's read.
        var startSkip = 0.0
        /// Read from the journal while the stream loads: the seek bar shows it until the start is settled, not 00:00.
        var awaitedStart: AwaitedStart?
        /// For the seek bar; nil while it isn't known yet where it starts.
        var shownTime: Double? {
            if isPlaced { return currentTime }
            return pendingSeek ?? awaitedStart.map { max($0.seconds + startSkip, 0) }
        }

        /// For the seek bar: last time's length until the stream tells its own.
        var shownDuration: Double { knownDuration ?? awaitedStart?.duration ?? duration }

        /// The episode whose stream is being fetched: the buttons go on from it.
        var loadingTrack: Track?
        /// A voice-over chosen meanwhile: it follows once the episode is here.
        var queuedVoice: MovieVoiceActing?
        /// Plays, or will as soon as it can: true while the stream loads or buffers too (`isPlaying` isn't then), until it's
        /// paused. The pause button goes by this.
        var wantsPlay = true
        /// «С начала»: the first stream skips the saved position; later episodes resume as usual.
        var startsOver: Bool
        /// Position ticks (about a second of playback each) since the site was last told the time.
        var ticksSinceReport = 0
        /// The episode or film that just played to its end (its `itemKey`), until something plays again: the jump back
        /// to its start isn't saved as where it was left, nor told to the site. Kept through a reload, so a last tick
        /// of the old stream during the switch to the next episode can't undo it either.
        var endedItem: String?
        /// A saved position read before the stream's length came in: it waits for it (a few seconds at most), since
        /// one in the last 90 s (the credits) starts over instead of resuming there.
        var pendingResume: Double?
        /// Another voice-over's stream is loading, under its «Озвучка: …» notice.
        var isVoiceLoading = false

        init(data: PlayerData) {
            let details = data.details

            poster = details.poster
            name = details.nameRussian
            favs = details.favs
            movieId = details.movieId.id ?? data.selectedActing.voiceId
            actings = details.voiceActing ?? []
            LocalWatched.rememberNames(actings + [data.selectedActing])
            popularity = details.voiceActingRating ?? []
            synopsis = Self.synopsis(details.description)
            facts = Self.facts(details, isFilm: data.selectedEpisode == nil)
            schedule = EpisodeSchedule(details.schedule)
            myShowsTitle = MyShowsItem(details: details, season: nil, episode: nil, acting: nil)
            startsOver = data.startOver
            voiceActing = data.selectedActing
            seasons = data.seasons
            season = data.selectedSeason
            episode = data.selectedEpisode
            movie = data.movie
            streamQuality = data.selectedQuality
            quality = data.offline?.file(data.selectedSeason, data.selectedEpisode)?.quality ?? data.selectedQuality
            offline = data.offline

            times = data.seasons != nil && data.selectedSeason != nil && data.selectedEpisode != nil ? [900, 1800, 2700, 3600, -1] : [900, 1800, 2700, 3600]
        }

        /// The episode on screen: the one being fetched, or what's on.
        var shown: Track? {
            loadingTrack ?? season.flatMap { season in episode.map { Track(season: season, episode: $0) } }
        }

        var shownEpisodeTitle: String? {
            shown.flatMap { schedule.entry(season: $0.season.seasonId, episode: $0.episode.episodeId)?.name }
        }

        var isSeries: Bool {
            seasons != nil && season != nil && episode != nil
        }

        /// «voice-over-season-episode»: what's on, for the site's reports and for the end of an episode.
        var itemKey: String {
            "\(voiceActing.translatorId)-\(season?.seasonId ?? "")-\(episode?.episodeId ?? "")"
        }

        /// What's on, for MyShows.
        var myShowsItem: MyShowsItem {
            myShowsTitle.with(
                season: isSeries ? season : nil,
                episode: isSeries ? episode : nil,
                episodeTitle: episodeTitle,
                acting: voiceActing,
                runtime: knownDuration.map { Int(($0 / 60).rounded()) }
            )
        }

        /// The current episode's name from the schedule («Пилот»), when the site lists one.
        var episodeTitle: String? {
            guard let season, let episode else { return nil }
            return schedule.entry(season: season.seasonId, episode: episode.episodeId)?.name
        }

        /// The next episode's name, for its card.
        var nextEpisodeTitle: String? {
            guard let (season, episode) = nextEpisode else { return nil }
            return schedule.entry(season: season.seasonId, episode: episode.episodeId)?.name
        }

        /// The pause screen's kicker: what's on, or that it's over (the last episode, a film, the sleep timer's
        /// «До конца серии»).
        var pauseKicker: String {
            guard pauseReason == .finished else { return "Вы смотрите" }
            return isSeries ? "Серия закончилась" : "Фильм закончился"
        }

        /// Ticked in «Серии» («season-episode»): played to the end now, and by the one rule (`LocalWatched.isWatched`)
        /// in any voice-over.
        var watchedEpisodes: Set<String> {
            var watched = finishedEpisodes
            for season in seasons ?? [] {
                for episode in season.episodes
                    where watchedHere.isWatched(voiceActing.voiceId, EpisodePlace(season: season.seasonId, episode: episode.episodeId))
                {
                    watched.insert(Self.episodeKey(season, episode))
                }
            }
            return watched
        }

        var canShowPauseScreen: Bool {
            isReady && !isPlaying && !isLoading && error == nil && !isPictureInPictureActive && !isMaskLocked && !isMenuTracking
                && duration < .greatestFiniteMagnitude
        }

        var previousEpisode: (MovieSeason, MovieEpisode)? {
            guard let seasons, let season = shown?.season, let episode = shown?.episode else { return nil }

            if let previous = season.episodes.element(before: episode) {
                return (season, previous)
            } else if let previousSeason = seasons.element(before: season), let previous = previousSeason.episodes.last {
                return (previousSeason, previous)
            }

            return nil
        }

        var nextEpisode: (MovieSeason, MovieEpisode)? {
            guard let seasons, let season = shown?.season, let episode = shown?.episode else { return nil }

            if let next = season.episodes.element(after: episode) {
                return follows(season, next) ? (season, next) : nil
            } else if let nextSeason = seasons.element(after: season), let next = nextSeason.episodes.first {
                return follows(nextSeason, next) ? (nextSeason, next) : nil
            }

            return nil
        }

        /// Downloaded files may skip an episode: 7 isn't next after 5 (it can still be picked in «Серии»).
        private func follows(_ nextSeason: MovieSeason, _ next: MovieEpisode) -> Bool {
            guard offline?.isOnlyFiles == true, let season = shown?.season, let episode = shown?.episode else { return true }
            guard let from = EpisodePlace(season: season.seasonId, episode: episode.episodeId),
                  let to = EpisodePlace(season: nextSeason.seasonId, episode: next.episodeId)
            else { return false }
            return from.season == to.season ? to.episode == from.episode + 1 : to.season == from.season + 1 && to.episode == 1
        }

        var hasPreviousEpisode: Bool {
            previousEpisode != nil
        }

        var hasNextEpisode: Bool {
            nextEpisode != nil
        }

        var isAmbientLightVisible: Bool {
            ambientLight && videoGravity == .fit && !isPictureInPictureActive
        }

        /// «1-4»: the schedule's numbers, so «01» and «1» meet.
        static func episodeKey(_ season: MovieSeason, _ episode: MovieEpisode) -> String {
            "\(Int(season.seasonId).map(String.init) ?? season.seasonId)-\(Int(episode.episodeId).map(String.init) ?? episode.episodeId)"
        }

        /// One paragraph: the site's line breaks and runs of spaces become single spaces.
        private static func synopsis(_ text: String) -> String? {
            let text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return text.isEmpty || text == "-" ? nil : text
        }

        /// «2024 · Драма, Триллер · 2 ч 49 мин · 16+» (the length only for a film).
        private static func facts(_ details: MovieDetailed, isFilm: Bool) -> [String] {
            var facts: [String] = []
            // The year, or for a film that has only a release date, the year from it (as on the banners).
            if let year = details.year, !year.isEmpty {
                facts.append(year)
            } else if let date = details.releaseDate, let range = date.range(of: "(19|20)\\d\\d", options: .regularExpression) {
                facts.append(String(date[range]))
            }
            if let genres = details.genres, !genres.isEmpty { facts.append(genres.prefix(2).map(\.name).joined(separator: ", ")) }
            if isFilm, let duration = details.duration, duration > 0 {
                let hours = duration / 60, minutes = duration % 60
                facts.append(hours == 0 ? "\(minutes) мин" : minutes == 0 ? "\(hours) ч" : "\(hours) ч \(minutes) мин")
            }
            if let age = details.ageRestriction, !age.isEmpty { facts.append(age) }
            return facts
        }

        var trackCommandMode: PlayerEngine.TrackCommandMode {
            if mediaControlButtonIsSeeking {
                .seeking
            } else if isSeries {
                .episodes(hasPrevious: hasPreviousEpisode, hasNext: hasNextEpisode)
            } else {
                .none
            }
        }
    }

    struct Track: Equatable {
        let season: MovieSeason
        let episode: MovieEpisode
    }

    /// Why it's paused, for the pause screen: by you, by the sleep timer (it comes sooner and darker), or at the end.
    enum PauseReason: Equatable {
        case user
        case sleepTimer
        case finished
    }

    enum MoveDirection {
        case up
        case down
        case left
        case right
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case task
        case disappeared
        case selectPositionLoaded(subtitles: String?)
        case watchedHereLoaded(LocalWatched)
        case engine(PlayerEvent)
        case thumbnailsLoaded(WebVTT)
        case subtitleOptionsLoaded([SubtitleOption])
        /// The subtitles found beside a downloaded file, then the chosen ones read.
        case subtitleFilesFound([SubtitleFile])
        case subtitleCuesLoaded(SubtitleCues?)
        case playbackPositionLoaded(Double?)
        case startAwaited(AwaitedStart)
        /// The stream's length never came (a few seconds after the saved position): it resumes without it.
        case durationWaitExpired
        case defaultsChanged(DefaultsChange)
        case videoTapped
        case playPauseTapped
        case toggleMuteTapped
        case volumeChanged(Float)
        case seek(Double)
        case skip(Double)
        case moveCommand(MoveDirection)
        case previousTrackTapped
        case nextTrackTapped
        /// An episode picked in the player's «Серии» panel.
        case episodeSelected(MovieSeason, MovieEpisode)
        case trackLoaded(MovieSeason, MovieEpisode, Result<MovieVideo, any Error>)
        case qualitySelected(String)
        case subtitlesSelected(String?)
        case timerSelected(Int?)
        case pictureInPictureTapped
        case userActivity
        case hoverChanged(isActive: Bool)
        case lockMask(Bool)
        case unlockMask(Bool)
        case hideMaskFired
        case sleepTimerFired
        case hudExpired
        case scenePhaseChanged(isActive: Bool)
        case retryTapped
        case pauseScreenFired
        /// A menu opened or closed while the player's window is in front.
        case menuTracking(Bool)
        /// Another voice-over from the settings menu: the same episode at the same spot.
        case voiceSelected(MovieVoiceActing)
        /// Its stream, with (for a series) its seasons and its season and episode, found by the ids of what was on
        /// when it was picked: it is dropped if another episode is on by then.
        case voiceLoaded(MovieVoiceActing, [MovieSeason]?, MovieSeason?, MovieEpisode?, Result<MovieVideo, any Error>)
        case voiceRefused(String)
        /// «Смотреть титры» on the next-episode card.
        case creditsTapped
    }

    /// A jump (several in a row add up) or the volume after a key.
    enum HUD: Equatable {
        case skip(Double)
        case volume(Float)
        /// A short line: where it resumed, the voice-over it switched to, or why it couldn't.
        case notice(icon: String, text: String)
    }

    enum DefaultsChange {
        case rate(Float)
        case isMuted(Bool)
        case volume(Float)
        case spatialAudio(SpatialAudio)
        case playerFullscreen(Bool)
        case videoGravity(VideoGravity)
        case ambientLight(Bool)
        case mediaControlButtonIsSeeking(Bool)
    }

    enum CancelID: Hashable {
        case engine
        case defaults
        case track
        case hideMask
        case sleepTimer
        case hud
        case pauseScreen
        case voice
        /// The wait for the stream's length before resuming.
        case resume
        case awaitedStart
        /// One report in flight per episode: a newer one replaces it.
        case report(String)
    }

    /// Saved instead of a position once an episode or film reaches its last 90 s (the credits) or plays to its end:
    /// the player starts it over next time, and the title's page ticks it and moves on to the next episode.
    static let watchedMark = ViewingRule.watched

    let engine: PlayerEngine

    @Dependency(\.appRouter) var appRouter
    @Dependency(\.movieDetailsRepository) var movieDetailsRepository
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.continuousClock) var clock

    var body: some ReducerOf<Self> {
        BindingReducer()

        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .task:
                // The arrows work from the start, not only once it plays.
                state.isFocused = true

                return .merge(
                    observeDefaults(),
                    .run { [voiceId = state.voiceActing.voiceId] send in
                        let position = try? await database.read { db in
                            try SelectPosition.where { $0.id.eq(voiceId) }.fetchOne(db)
                        }

                        await send(.selectPositionLoaded(subtitles: position?.subtitles))
                    },
                    .run { [voiceId = state.voiceActing.voiceId] send in
                        let watched = (try? await database.read { db in
                            try LocalWatched.read(db, titleIds: [voiceId])
                        }) ?? LocalWatched()

                        await send(.watchedHereLoaded(watched))
                    }
                )

            case .disappeared:
                let report = reportProgress(state, closesViewing: true, outlivesWindow: true)

                resetState(&state)

                return .merge(
                    report,
                    .cancel(id: CancelID.engine),
                    .cancel(id: CancelID.defaults),
                    .cancel(id: CancelID.track),
                    .cancel(id: CancelID.hideMask),
                    .cancel(id: CancelID.sleepTimer),
                    .cancel(id: CancelID.hud),
                    .cancel(id: CancelID.pauseScreen),
                    .cancel(id: CancelID.voice),
                    .cancel(id: CancelID.resume),
                    .cancel(id: CancelID.awaitedStart),
                    perform { $0.reset() }
                )

            case let .watchedHereLoaded(watched):
                state.watchedHere = watched

                return .none

            case let .selectPositionLoaded(subtitles):
                state.subtitles = subtitles

                return setup(&state, seek: nil, isPlaying: state.wantsPlay)

            case let .engine(event):
                return handle(event, &state)

            case let .thumbnailsLoaded(thumbnails):
                state.thumbnails = thumbnails

                return .none

            case let .subtitleOptionsLoaded(options):
                state.subtitlesOptions = options

                return .none

            case let .subtitleFilesFound(files):
                state.subtitleFiles = files
                state.subtitlesOptions = files.map { SubtitleOption(tag: $0.name, displayName: $0.name) }

                return readSubtitles(state)

            case let .subtitleCuesLoaded(cues):
                state.subtitleCues = cues

                return .none

            case var .playbackPositionLoaded(position):
                // Reloading (it's read again then), or the seek bar already said where.
                guard state.isReady, !state.isPlaced else { return .none }

                // «С начала» skips it once.
                if state.startsOver {
                    state.startsOver = false
                    position = nil
                }

                // The stream's length isn't in yet: without it the credits can't be told apart, so a title closed in
                // them would reopen there with «Продолжаем с …». It waits for the length, a few seconds at most.
                if let saved = position, saved >= 10, saved < Self.watchedMark, state.duration == .greatestFiniteMagnitude {
                    state.pendingResume = saved

                    return .run { send in
                        try await clock.sleep(for: .seconds(4))
                        await send(.durationWaitExpired)
                    }
                    .cancellable(id: CancelID.resume, cancelInFlight: true)
                }

                return resume(from: position, &state)

            case let .startAwaited(start):
                state.awaitedStart = start

                return .none

            case .durationWaitExpired:
                guard let saved = state.pendingResume else { return .none }

                state.pendingResume = nil

                return resume(from: saved, &state)

            case let .defaultsChanged(change):
                return handle(change, &state)

            case .videoTapped:
                guard !state.isPictureInPictureActive else { return .none }

                return togglePlayback(&state)

            case .playPauseTapped:
                guard !state.isPictureInPictureActive else { return resetSleepTimer(&state) }

                return togglePlayback(&state)

            case .toggleMuteTapped:
                let resetTimer = resetSleepTimer(&state)

                guard !state.isPictureInPictureActive else { return resetTimer }

                return .merge(resetTimer, noteActivity(&state), perform { $0.toggleMute() })

            case let .volumeChanged(volume):
                return .merge(noteActivity(&state), perform { $0.setVolume(volume) })

            case let .seek(seconds):
                return .merge(noteActivity(&state), seek(to: seconds, &state))

            case let .skip(interval):
                return .merge(noteActivity(&state), skip(by: interval, &state))

            case let .moveCommand(direction):
                let resetTimer = Effect.merge(resetSleepTimer(&state), noteActivity(&state))

                guard !state.isPictureInPictureActive else { return resetTimer }

                switch direction {
                case .up:
                    let volume = min(state.volume + 0.05, 1.0)
                    state.hud = .volume(volume)

                    guard state.volume < 1.0 else { return .merge(resetTimer, hudTimer()) }

                    return .merge(resetTimer, hudTimer(), perform { engine in engine.setVolume(volume) })
                case .down:
                    let volume = max(state.volume - 0.05, 0.0)
                    state.hud = .volume(volume)

                    guard state.volume > 0.0 else { return .merge(resetTimer, hudTimer()) }

                    return .merge(resetTimer, hudTimer(), perform { engine in engine.setVolume(volume) })
                case .left:
                    return .merge(resetTimer, skip(by: -10.0, &state))
                case .right:
                    return .merge(resetTimer, skip(by: 10.0, &state))
                }

            case .previousTrackTapped:
                guard let (season, episode) = state.previousEpisode else { return .none }

                return switchTrack(to: season, episode, &state)

            case .nextTrackTapped:
                guard let (season, episode) = state.nextEpisode else { return .none }

                return switchTrack(to: season, episode, &state)

            case let .episodeSelected(season, episode):
                guard Track(season: season, episode: episode) != state.shown else { return .none }

                return switchTrack(to: season, episode, &state)

            case let .trackLoaded(season, episode, .success(movie)):
                state.loadingTrack = nil

                guard !movie.needPremium else {
                    state.isDismissed = true

                    return .run { _ in appRouter.present(.premium) }
                }

                state.movie = movie
                state.season = season
                state.episode = episode

                let start = setup(&state, seek: state.pendingSeek, isPlaying: state.wantsPlay)

                guard let acting = state.queuedVoice else { return start }

                state.queuedVoice = nil

                return .merge(start, loadVoice(acting, state))

            case let .trackLoaded(_, _, .failure(error)):
                let dropVoice = cancelVoice(&state)

                state.loadingTrack = nil
                state.error = EquatableError(error)

                return dropVoice

            case let .qualitySelected(quality):
                state.quality = quality
                state.streamQuality = quality
                Defaults[.titleQualities][state.movieId] = quality

                // The episode being fetched starts in it.
                guard state.loadingTrack == nil else { return .none }

                return reload(&state)

            case let .subtitlesSelected(language):
                state.subtitles = language

                let isOffline = state.playsFile

                return .merge(noteActivity(&state), isOffline ? readSubtitles(state) : .none, perform { [voiceActing = state.voiceActing, season = state.season, episode = state.episode] engine in
                    if !isOffline {
                        guard await engine.selectSubtitles(language) else { return }
                    }

                    try? await database.write { db in
                        try SelectPosition
                            .upsert {
                                SelectPosition.Draft(
                                    id: voiceActing.voiceId,
                                    acting: voiceActing.translatorId,
                                    season: season?.seasonId,
                                    episode: episode?.episodeId,
                                    subtitles: language
                                )
                            }
                            .execute(db)
                    }
                })

            case let .timerSelected(timer):
                state.timer = timer

                return .merge(resetSleepTimer(&state), noteActivity(&state))

            case .pictureInPictureTapped:
                return .merge(noteActivity(&state), perform { $0.startPictureInPicture() })

            case .userActivity:
                return .merge(resetSleepTimer(&state), noteActivity(&state))

            case let .hoverChanged(isActive):
                // The pointer leaving the window keeps the pause screen up; only coming back wakes it.
                if !isActive, state.isPauseScreenShown { return resetSleepTimer(&state) }

                let isMaskShown = isActive
                    ? !state.isPictureInPictureActive
                    : (state.isLoading || !state.isPlaying) && !state.isPictureInPictureActive

                return .merge(
                    resetSleepTimer(&state),
                    showCursor(),
                    setMask(isMaskShown, &state)
                )

            case let .lockMask(isMaskShown):
                state.isMaskLocked = true
                state.isMaskShow = isMaskShown
                state.isPauseScreenShown = false

                return .merge(.cancel(id: CancelID.hideMask), .cancel(id: CancelID.pauseScreen))

            case let .unlockMask(isMaskShown):
                state.isMaskLocked = false

                return setMask(isMaskShown, &state)

            case .hideMaskFired:
                // Loading meanwhile: the controls stay.
                guard !state.isLoading else { return .none }

                return .merge(showCursor(false), setMask(false, &state))

            case .hudExpired:
                state.hud = nil

                return .none

            case .sleepTimerFired:
                state.pauseReason = .sleepTimer

                return setPlaying(false, &state)

            case let .scenePhaseChanged(isActive):
                guard !isActive, state.isReady, !state.isPictureInPictureActive, state.isPlaying else { return .none }

                return perform { $0.pause() }

            case .retryTapped:
                let dropVoice = cancelVoice(&state)

                resetState(&state)

                return .merge(dropVoice, setup(&state, seek: nil, isPlaying: true))

            case .pauseScreenFired:
                guard state.canShowPauseScreen, !state.isPauseScreenShown else { return .none }

                state.isPauseScreenShown = true
                state.isMaskShow = false

                return .merge(showCursor(false), .cancel(id: CancelID.hideMask))

            case let .menuTracking(isTracking):
                state.isMenuTracking = isTracking

                guard !state.isPictureInPictureActive else { return .none }

                // Over a playing film the controls stay while the menu is open, and hide as usual after it.
                if state.isPlaying { return isTracking ? .cancel(id: CancelID.hideMask) : setMask(true, &state) }

                // Opening one wakes the pause screen and holds it off; closing one counts the pause from there.
                if isTracking {
                    return state.isPauseScreenShown ? setMask(true, &state) : .cancel(id: CancelID.pauseScreen)
                }

                return state.isMaskShow ? setMask(true, &state) : .none

            case let .voiceSelected(acting):
                let wake = noteActivity(&state)

                guard acting.variant != state.voiceActing.variant else { return wake }

                state.hud = .notice(icon: "waveform", text: "Озвучка: \(acting.name)…")
                state.isVoiceLoading = true

                guard state.loadingTrack == nil else {
                    state.queuedVoice = acting

                    return .merge(wake, hudTimer(seconds: 8))
                }

                return .merge(wake, hudTimer(seconds: 8), loadVoice(acting, state))

            case let .voiceLoaded(acting, seasons, season, episode, .success(movie)):
                // Only for what's on: another episode started meanwhile, and this
                // stream would play the wrong one, or save the new episode's place under the old voice-over.
                guard state.loadingTrack == nil, state.error == nil, season?.seasonId == state.season?.seasonId, episode?.episodeId == state.episode?.episodeId else {
                    return cancelVoice(&state)
                }

                state.isVoiceLoading = false

                guard !movie.needPremium else {
                    return refuse("Озвучка «\(acting.name)» — только с Premium", &state)
                }

                let report = reportProgress(state)
                let qualities = movie.getAvailableQualities()

                state.voiceActing = acting
                if let seasons, let season, let episode {
                    state.seasons = seasons
                    state.season = season
                    state.episode = episode
                }
                if !qualities.isEmpty, !qualities.contains(state.streamQuality), let best = qualities.last {
                    state.streamQuality = best
                }
                // Downloaded in this voice-over too: from the file.
                state.offline = OfflineTitle.downloaded(titleId: state.movieId, name: state.name, acting: acting, seasons: state.seasons)
                let file = state.offline?.file(state.season, state.episode)
                state.movie = file?.movie ?? movie
                state.quality = file?.quality ?? state.streamQuality
                state.hud = .notice(icon: "waveform", text: "Озвучка: \(acting.name)")

                return .merge(report, hudTimer(seconds: 2.2), reload(&state))

            case .voiceLoaded(_, _, _, _, .failure):
                state.isVoiceLoading = false

                return refuse("Не получилось переключить озвучку", &state)

            case let .voiceRefused(message):
                state.isVoiceLoading = false

                return refuse(message, &state)

            case .creditsTapped:
                state.isNextDismissed = true
                updateNextTimer(&state)

                return .none
            }
        }
    }
}
