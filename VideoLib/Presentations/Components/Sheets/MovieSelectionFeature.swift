import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI

@Reducer
struct MovieSelectionFeature {
    @ObservableState
    struct State: Equatable {
        let id: String

        var details: MovieDetailed?
        /// Its release schedule, read once: a long series has hundreds of lines.
        var schedule = EpisodeSchedule(nil)
        var seasons: [MovieSeason]?
        var selectedActing: MovieVoiceActing?
        var selectedSeason: MovieSeason?
        var selectedEpisode: MovieEpisode?
        var selectedQuality: String?
        var selectedSubtitles: MovieSubtitles?
        var movie: MovieVideo?

        var error: EquatableError?
        var isErrorPresented = false

        /// On a title's page rather than in the sheet: it loads as soon as the page opens, so a premium-only title
        /// just says so on the button instead of putting up the «buy premium» dialog unasked.
        let isEmbedded: Bool

        /// Where each episode (or the film) of the chosen voice-over was left on this Mac, in seconds (or the player's
        /// `watchedMark`), by `positionKey`: «Продолжить с 12:34», the ticks and the progress bar on the episodes.
        var positions: [String: Double] = [:]
        /// Watched on this Mac in any voice-over (see `LocalWatched`): for a series played here, the only source of ticks.
        var watchedHere = LocalWatched()
        /// КиноЗал: the title's «Просмотрен» tick as the site has it (nil: not signed in, or the title isn't in the
        /// site's list): the watched button on the page shows this before this Mac's own marks.
        var siteWatched: Bool?
        /// The season's last episode, when the site has you on it with nothing more to offer: watched, as the library has
        /// it (see TitleMark).
        var finishedPlace: EpisodePlace?
        var positionsReady = false
        /// What «Смотреть» would start is decided (or won't be).
        var isSettled: Bool {
            error != nil || (positionsReady && (details?.series == nil || selectedEpisode != nil))
        }

        /// Each one's real length where the player saved it (by the same key), for the progress bars.
        var durations: [String: Double] = [:]

        /// This Mac's last choice when the page opened, and the latest one read since (the player writes it
        /// whenever a stream starts): when they differ, something was played here meanwhile.
        var selectPosition: SelectPosition?
        var latestPosition: SelectPosition?
        /// Where the series was last watched, by «История» (see `LastEpisode`); nil: there's nothing of it there.
        var lastStop: Stop?
        /// The seasons each voice-over has, by its number (see `VoiceSeasons`), for the voice-overs' window.
        var voiceSeasons: [String: VoiceSeasons] = [:]
        /// The window is open and asks the site for those not known yet.
        var isReadingVoices = false
        /// The site didn't say: not asked again on this page.
        var failedVoices: Set<String> = []
        /// The whole seasons of the voice-overs already read on this page: going back to one asks for nothing.
        var readSeasons: [String: [MovieSeason]] = [:]
        /// The title's page, already in: the selection starts from it instead of fetching the same page again.
        var preloaded: MovieDetailed?

        init(id: String, isEmbedded: Bool = false, details: MovieDetailed? = nil) {
            self.id = id
            self.isEmbedded = isEmbedded
            preloaded = details
            // As the site's list last had it: the button is right from the first frame, then the site is asked.
            if Defaults[.isLoggedIn] {
                let mark = id.id.flatMap { Defaults[.titleMarks][$0] }
                siteWatched = mark?.ticked
                finishedPlace = mark?.finishedPlace
            }
        }
    }

    /// A voice-over (empty: not known), season and episode where you stopped.
    struct Stop: Equatable {
        let acting: String
        let season: String
        let episode: String

        init(acting: String, season: String, episode: String) {
            self.acting = acting
            self.season = season
            self.episode = episode
        }

        init?(_ position: SelectPosition) {
            guard let season = position.season, let episode = position.episode else { return nil }
            acting = position.acting
            self.season = season
            self.episode = episode
        }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case detailsLoaded(Result<(MovieDetailed, SelectPosition?, Stop?), any Error>)
        case seasonsLoaded(Result<[MovieSeason], any Error>)
        case videoLoaded(Result<MovieVideo, any Error>)
        case positionsLoaded(SavedPlaces)
        /// The window is in front again (the player was closed, say): where things were left, read again.
        case refreshPositions
        case positionsRefreshed(SavedPlaces, SelectPosition?)
        /// КиноЗал: marks an episode (nil, nil: the film) watched without playing it, or takes the mark back — on this
        /// Mac and on the site.
        case setWatched(Bool, MovieSeason?, MovieEpisode?)
        /// The page's watched button (see isTitleWatched): a film as setWatched; a series in the site's list only ticked
        /// there, as a whole; one that isn't, by the chosen episode.
        case setTitleWatched(Bool)
        /// The title's tick on the site, read when the page opens and after each press.
        case siteWatchedLoaded(Bool?)
        /// Back on the page after the app changed something on the site: the tick and the places read again.
        case refreshSite
        /// The voice-overs' window: opened, and closed.
        case voicesOpened
        case voicesClosed
        /// A voice-over's seasons, for that window; nil: the site didn't say.
        case voiceRead(String, [MovieSeason]?)
        case voicesRead
        case showError(any Error)
    }

    enum CancelID {
        case details
        case seasons
        case video
        case positions
        case voices
    }

    @Dependency(\.getMovieDetailsUseCase) private var getMovieDetailsUseCase
    @Dependency(\.movieDetailsRepository) var movieDetailsRepository
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.continuousClock) var clock
    @Dependency(\.appRouter) private var appRouter
    @Dependency(\.dismiss) private var dismiss

    var body: some ReducerOf<Self> {
        BindingReducer()

        Reduce { state, action in
            switch action {
            case .binding(\.selectedActing):
                return actingChanged(&state)

            case .binding(\.selectedSeason):
                return seasonChanged(&state)

            case .binding(\.selectedEpisode):
                return episodeChanged(&state)

            case .binding(\.selectedQuality):
                if let id = state.details?.movieId.id, let quality = state.selectedQuality {
                    Defaults[.titleQualities][id] = quality
                }
                return .none

            case .binding:
                return .none

            case .onAppear:
                guard state.details == nil else { return .none }

                return .run { [id = state.id, preloaded = state.preloaded] send in
                    let result = await Result {
                        let details = if let preloaded { preloaded } else { try await getMovieDetailsUseCase(movieId: id) }

                        let selectPosition: SelectPosition? = if let movieId = details.movieId.id {
                            try? await database.read { db in
                                try SelectPosition.where { $0.id.eq(movieId) }.fetchOne(db)
                            }
                        } else {
                            nil
                        }

                        let last: LastEpisode? = if let movieId = details.movieId.id { await ViewingLog.lastEpisode(movieId) } else { nil }

                        return (details, selectPosition, last.map { Stop(acting: $0.acting, season: $0.season, episode: $0.episode) })
                    }

                    await send(.detailsLoaded(result), animation: .easeInOut)

                    if case let .success((details, _, _)) = result, let titleId = details.movieId.id {
                        await send(.siteWatchedLoaded(await Self.readSiteWatched(titleId)))
                    }
                }
                .cancellable(id: CancelID.details, cancelInFlight: true)

            case let .setTitleWatched(watched):
                return setTitleWatched(watched, &state)

            case .refreshSite:
                guard let titleId = state.details?.movieId.id else { return .none }
                return .merge(
                    .send(.refreshPositions),
                    .run { send in await send(.siteWatchedLoaded(await Self.readSiteWatched(titleId))) }
                )

            case let .siteWatchedLoaded(watched):
                // No answer (or not in the list): what's known stays.
                state.siteWatched = watched ?? state.siteWatched
                if watched != nil { state.finishedPlace = state.id.id.flatMap { Defaults[.titleMarks][$0]?.finishedPlace } }
                return .none

            case let .detailsLoaded(.success((details, selectPosition, lastStop))):
                state.details = details
                state.schedule = EpisodeSchedule(details.schedule)
                state.preloaded = nil
                state.selectPosition = selectPosition
                state.lastStop = lastStop
                LocalWatched.rememberNames(details.voiceActing ?? [])
                state.voiceSeasons = details.movieId.id.flatMap { Defaults[.voiceSeasons][$0] } ?? [:]
                takePageSeasons(details, &state)

                guard let acting = details.voiceActing else { return .none }

                let available = acting.filter { Defaults[.isUserPremium] != nil || !$0.isPremium }

                state.selectedActing = if !Defaults[.isLoggedIn],
                                          let position = selectPosition,
                                          let first = available.first(where: { $0.translatorId == position.acting })
                {
                    first
                } else if let lastStop, let first = available.first(where: { $0.translatorId == lastStop.acting }) {
                    first
                } else if let series = details.series,
                          let first = available.first(where: { $0.translatorId == series.acting })
                {
                    first
                } else if let first = available.first(where: { $0.isSelected }) {
                    first
                } else if let first = available.first {
                    first
                } else {
                    acting.first
                }

                return actingChanged(&state)

            case let .seasonsLoaded(.success(seasons)):
                state.seasons = seasons
                if let acting = state.selectedActing { keep(seasons, of: acting.translatorId, &state) }

                state.selectedSeason = openingTarget(state)?.season ?? seasons.first

                return seasonChanged(&state)

            case let .positionsLoaded(saved):
                state.positionsReady = true
                state.positions = saved.positions
                state.durations = saved.durations
                state.watchedHere = saved.watchedHere

                return .none

            case .refreshPositions:
                guard let details = state.details, let acting = state.selectedActing else { return .none }

                return .run { [movieId = details.movieId.id] send in
                    let positions = await readPositions(acting)
                    let latest: SelectPosition? = if let movieId {
                        try? await database.read { db in
                            try SelectPosition.where { $0.id.eq(movieId) }.fetchOne(db)
                        }
                    } else {
                        nil
                    }

                    await send(.positionsRefreshed(positions, latest), animation: .smooth(duration: 0.35))
                }
                .cancellable(id: CancelID.positions, cancelInFlight: true)

            case let .positionsRefreshed(saved, latest):
                state.positions = saved.positions
                state.durations = saved.durations
                state.watchedHere = saved.watchedHere

                let previous = state.latestPosition ?? state.selectPosition
                state.latestPosition = latest

                guard let latest, latest != previous else { return .none }

                // Switched to another voice-over in the player: the page follows (when it's one you can pick here), so
                // its seasons, episode, ticks and «Продолжить» are that voice-over's, not the old one's.
                if latest.acting != state.selectedActing?.translatorId {
                    guard let acting = state.details?.voiceActing?.first(where: { $0.translatorId == latest.acting }),
                          Defaults[.isUserPremium] != nil || !acting.isPremium
                    else { return .none }

                    state.selectedActing = acting

                    return actingChanged(&state)
                }

                // Played here meanwhile: the page moves on to where you are now (the next episode once that one's
                // finished), as when it opens.
                guard let target = resumeTarget(state) else { return .none }

                if target.season != state.selectedSeason {
                    state.selectedSeason = target.season
                    return seasonChanged(&state)
                }
                guard target.episode != state.selectedEpisode else { return .none }

                state.selectedEpisode = target.episode
                return episodeChanged(&state)

            case let .videoLoaded(.success(movie)):
                guard !movie.needPremium || state.isEmbedded else {
                    return .run { _ in
                        await dismiss()

                        appRouter.present(.premium)
                    }
                }

                state.movie = movie

                let qualities = movie.getAvailableQualities()
                let defaultQuality = Defaults[.defaultQuality]
                let lastPicked = state.details?.movieId.id.flatMap { Defaults[.titleQualities][$0] }

                if let lastPicked, qualities.contains(lastPicked) {
                    state.selectedQuality = lastPicked
                } else if defaultQuality != .ask,
                   defaultQuality != .highest,
                   qualities.contains(defaultQuality.rawValue)
                {
                    state.selectedQuality = defaultQuality.rawValue
                } else if defaultQuality == .highest,
                          let highest = qualities.last
                {
                    state.selectedQuality = highest
                }

                state.selectedSubtitles = movie.subtitles.first(where: { $0.lang == state.selectPosition?.subtitles?.replacingOccurrences(of: "uk", with: "ua") })

                return .none

            case let .detailsLoaded(.failure(error)),
                 let .seasonsLoaded(.failure(error)),
                 let .videoLoaded(.failure(error)),
                 let .showError(error):
                state.error = EquatableError(error)
                state.isErrorPresented = true

                return .none

            case .voicesOpened:
                return readVoices(&state)

            case .voicesClosed:
                state.isReadingVoices = false
                return .cancel(id: CancelID.voices)

            case let .voiceRead(acting, seasons):
                if let seasons, !seasons.isEmpty {
                    keep(seasons, of: acting, &state)
                } else {
                    state.failedVoices.insert(acting)
                }
                return .none

            case .voicesRead:
                state.isReadingVoices = false
                return .none

            case let .setWatched(watched, season, episode):
                return setWatched(watched, season, episode, state: &state)
            }
        }
    }
}
