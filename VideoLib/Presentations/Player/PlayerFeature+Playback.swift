import AVKit
import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI

// Starting, resuming and switching what plays: episodes, voice-overs, jumps.
extension PlayerFeature {
    func setup(_ state: inout State, seek: Double?, isPlaying: Bool) -> Effect<Action> {
        guard let urls = state.movie.getClosestTo(quality: state.quality)?.compactMap({ $0.isFileURL ? $0 : $0.hls }), !urls.isEmpty else { return .none }

        state.pendingSeek = seek
        state.wantsPlay = isPlaying

        let configuration = PlayerEngine.Configuration(
            urls: urls,
            subtitles: state.movie.subtitles,
            start: startPlace(state, seek: seek),
            title: state.name,
            album: state.voiceActing.name,
            artist: state.season.flatMap { season in state.episode.map { "\(HistoryText.numbered(season.name, "сезон")), \(HistoryText.numbered($0.name, "серия"))" } },
            poster: state.poster,
            videoGravity: state.videoGravity,
            ambientLight: state.isAmbientLightVisible,
            volume: state.volume,
            isMuted: state.isMuted,
            rate: state.rate
        )

        var effects: [Effect<Action>] = [
            seek == nil ? awaitStart(state, state.season, state.episode) : .cancel(id: CancelID.awaitedStart),
            .run { [engine] send in
                let events = await engine.load(configuration)

                for await event in events {
                    await send(.engine(event), animation: event.animation)
                }
            }
            .cancellable(id: CancelID.engine, cancelInFlight: true),
        ]

        if let path = state.movie.thumbnails {
            effects.append(
                .run { send in
                    guard let thumbnails = try? await movieDetailsRepository.getMovieThumbnails(path: path) else { return }

                    await send(.thumbnailsLoaded(thumbnails))
                }
            )
        }

        return .merge(effects)
    }

    /// The same episode or film again, in the quality and voice-over chosen now: from where it is, and playing or paused
    /// as it was. Not started yet: from where it was going to.
    func reload(_ state: inout State) -> Effect<Action> {
        let seek = state.isPlaced ? state.currentTime : state.pendingSeek
        let startSkip = state.startSkip

        resetState(&state)
        state.startSkip = startSkip
        if let seek { state.currentTime = seek }

        return setup(&state, seek: seek, isPlaying: state.wantsPlay)
    }

    /// Where it was left, for the seek bar while the stream is on its way.
    private func awaitStart(_ state: State, _ season: MovieSeason?, _ episode: MovieEpisode?) -> Effect<Action> {
        .run { [voiceId = state.voiceActing.voiceId, startsOver = state.startsOver, key = Viewing.itemKey(season?.seasonId, episode?.episodeId)] send in
            let viewing = Viewing.latest(await ViewingLog.played(voiceId))[key]
            let place = startsOver ? 0 : viewing?.place ?? 0

            // As in `resume`.
            await send(.startAwaited(AwaitedStart(
                seconds: place < ViewingRule.leastPlace || place >= ViewingRule.watched ? 0 : place,
                duration: viewing.flatMap { $0.duration > 0 ? $0.duration : nil }
            )))
        }
        .cancellable(id: CancelID.awaitedStart, cancelInFlight: true)
    }

    /// Where the stream will start, so that it's loaded from there at once. `startPlayback` has the last word: ±10 s or
    /// the seek bar may still change it.
    private func startPlace(_ state: State, seek: Double?) -> @Sendable (_ duration: Double) async -> Double {
        if let seek { return { _ in seek } }
        if state.startsOver { return { _ in 0 } }

        return { [voiceId = state.voiceActing.voiceId, key = Viewing.itemKey(state.season?.seasonId, state.episode?.episodeId)] duration in
            let place = Viewing.latest(await ViewingLog.played(voiceId))[key]?.place ?? 0

            // As in `resume`: in the first seconds, in the credits or watched, from the start.
            return place < ViewingRule.leastPlace || place > duration - ViewingRule.credits ? 0 : place
        }
    }

    func startPlayback(_ state: inout State) -> Effect<Action> {
        if let seek = state.pendingSeek {
            place(at: seek, &state)

            return start(at: seek, state)
        }

        return .run { [voiceActing = state.voiceActing, season = state.season, episode = state.episode] send in
            let played = Viewing.latest(await ViewingLog.played(voiceActing.voiceId))

            await send(.playbackPositionLoaded(played[Viewing.itemKey(season?.seasonId, episode?.episodeId)]?.place))
        }
    }

    /// Where it starts is known: from here on the player's own time counts.
    private func place(at position: Double?, _ state: inout State) {
        state.isPlaced = true
        state.pendingSeek = nil
        state.pendingResume = nil
        state.startSkip = 0
        if let position { state.currentTime = position }
    }

    /// Seeks first, so the picture doesn't flash the start.
    private func start(at position: Double?, _ state: State) -> Effect<Action> {
        perform { [rate = state.rate, isPlaying = state.wantsPlay] engine in
            // The stream may have been loaded from the saved place: the start needs a seek then too.
            let target = position ?? 0
            if !engine.isAt(target) {
                let pauses = engine.pauses
                let isComplete = await engine.seek(to: target)

                // Paused meanwhile: it stays so. Cut short by another jump: that one plays on.
                guard isComplete, engine.pauses == pauses else { return }
            }

            if isPlaying {
                engine.play(rate: rate)
            }
        }
    }

    /// Resumes past the first 10 s and not in the last 90 (the credits) nor once played to the end: from the start
    /// then. ±10 s pressed while it was loading count from there.
    func resume(from position: Double?, _ state: inout State) -> Effect<Action> {
        var position = position
        if let saved = position, saved < 10 || saved >= Self.watchedMark || saved > state.duration - 90 {
            position = nil
        }

        if state.startSkip != 0 {
            let target = min(max((position ?? 0) + state.startSkip, 0), state.duration)
            position = target > 0 ? target : nil
        }

        var notice = Effect<Action>.none
        if let position, position >= 30 {
            state.hud = .notice(icon: "arrow.counterclockwise", text: "Продолжаем с \(Self.clock(position))")
            notice = hudTimer(seconds: 2.6)
        }

        place(at: position, &state)

        return .merge(notice, start(at: position, state))
    }

    func switchTrack(to season: MovieSeason, _ episode: MovieEpisode, _ state: inout State) -> Effect<Action> {
        let report = reportProgress(state, closesViewing: true)
        let dropVoice = cancelVoice(&state)

        resetState(&state)
        state.wantsPlay = true
        state.loadingTrack = .init(season: season, episode: episode)
        let awaited = awaitStart(state, season, episode)

        // Downloaded: from the file. The rest from the site, unless there's nothing but the files.
        let file = state.offline?.file(season, episode)
        state.quality = file?.quality ?? state.streamQuality

        if file != nil || state.offline?.isOnlyFiles == true {
            let result: Result<MovieVideo, any Error> = file.map { .success($0.movie) } ?? .failure(CocoaError(.fileNoSuchFile))

            return .merge(report, dropVoice, awaited, .cancel(id: CancelID.engine), .run { [engine] send in
                await engine.reset()
                await send(.trackLoaded(season, episode, result))
            }
            .cancellable(id: CancelID.track, cancelInFlight: true))
        }

        return .merge(report, dropVoice, awaited, .cancel(id: CancelID.engine), .run { [engine, voiceActing = state.voiceActing, favs = state.favs] send in
            await engine.reset()

            let result = await Result { try await movieDetailsRepository.getMovieVideo(voiceActing: voiceActing, season: season, episode: episode, favs: favs) }

            await send(.trackLoaded(season, episode, result))
        }
        .cancellable(id: CancelID.track, cancelInFlight: true))
    }

    /// The chosen subtitles of a downloaded file, read for the player to draw (none chosen: none).
    func readSubtitles(_ state: State) -> Effect<Action> {
        .run { [url = state.subtitleFiles.first { $0.name == state.subtitles }?.url] send in
            let cues = url.flatMap { try? Data(contentsOf: $0) }.map { SubtitleCues(String(decoding: $0, as: UTF8.self)) }

            await send(.subtitleCuesLoaded(cues))
        }
    }

    /// The other voice-over's stream for what's on. For a series, its seasons first: if it lacks this episode, it
    /// says so and the current one keeps playing.
    func loadVoice(_ acting: MovieVoiceActing, _ state: State) -> Effect<Action> {
        .run { [movieId = state.movieId, favs = state.favs, isSeries = state.isSeries, season = state.season, episode = state.episode] send in
            guard isSeries, let season, let episode else {
                let result = await Result { try await movieDetailsRepository.getMovieVideo(voiceActing: acting, season: nil, episode: nil, favs: favs) }

                await send(.voiceLoaded(acting, nil, nil, nil, result))

                return
            }

            do {
                let seasons = try await movieDetailsRepository.getSeriesSeasons(movieId: movieId, voiceActing: acting, favs: favs)

                guard let newSeason = seasons.first(where: { $0.seasonId == season.seasonId }),
                      let newEpisode = newSeason.episodes.first(where: { $0.episodeId == episode.episodeId })
                else {
                    await send(.voiceRefused("В озвучке «\(acting.name)» нет этой серии"))

                    return
                }

                let result = await Result { try await movieDetailsRepository.getMovieVideo(voiceActing: acting, season: newSeason, episode: newEpisode, favs: favs) }

                await send(.voiceLoaded(acting, seasons, newSeason, newEpisode, result))
            } catch {
                await send(.voiceLoaded(acting, nil, nil, nil, .failure(error)))
            }
        }
        .cancellable(id: CancelID.voice, cancelInFlight: true)
    }

    /// Drops a voice-over still loading when another episode, a retry or an error comes first: its stream is
    /// for what was on then. Its «Озвучка: …» notice goes with it.
    func cancelVoice(_ state: inout State) -> Effect<Action> {
        state.queuedVoice = nil

        if state.isVoiceLoading {
            state.isVoiceLoading = false

            if case .notice(icon: "waveform", text: _) = state.hud {
                state.hud = nil
            }
        }

        return .cancel(id: CancelID.voice)
    }

    /// Says why for a moment; whatever was playing goes on.
    func refuse(_ message: String, _ state: inout State) -> Effect<Action> {
        state.hud = .notice(icon: "exclamationmark.circle", text: message)

        return hudTimer(seconds: 2.8)
    }

    func resetState(_ state: inout State) {
        state.isReady = false
        state.error = nil
        state.nextTimer = nil
        state.subtitlesOptions = []
        state.subtitleFiles = []
        state.subtitleCues = nil
        state.isLoading = true
        state.isPlaying = false
        state.isPlaced = false
        state.pendingSeek = nil
        state.awaitedStart = nil
        state.startSkip = 0
        state.loadingTrack = nil
        if !state.isPictureInPictureActive { state.isMaskShow = true }
        state.thumbnails = nil
        state.duration = .greatestFiniteMagnitude
        state.currentTime = 0.0
        state.isPauseScreenShown = false
        state.pauseReason = .user
        state.isNextDismissed = false
        state.ticksSinceReport = 0
        state.pendingResume = nil
    }

    func togglePlayback(_ state: inout State) -> Effect<Action> {
        setPlaying(!state.wantsPlay, &state)
    }

    /// Before its place is settled it's only remembered: it starts by it, or waits paused.
    func setPlaying(_ isPlaying: Bool, _ state: inout State) -> Effect<Action> {
        state.wantsPlay = isPlaying

        let resetTimer = resetSleepTimer(&state)

        guard state.isPlaced else {
            state.isLoading = isPlaying || !state.isReady
            return .merge(resetTimer, showCursor(), setMask(!state.isPictureInPictureActive, &state))
        }

        if !isPlaying { state.isLoading = false }

        return .merge(resetTimer, perform { [rate = state.rate] engine in
            if isPlaying {
                engine.play(rate: rate)
            } else {
                engine.pause()
            }
        })
    }

    /// To a place on the seek bar. It needs the length, so there's nothing to do before that's known.
    func seek(to seconds: Double, _ state: inout State) -> Effect<Action> {
        guard let duration = state.knownDuration, seconds.isFinite else { return .none }

        let target = min(max(seconds, 0), duration)

        guard state.isReady else {
            state.pendingSeek = target
            state.startSkip = 0
            state.currentTime = target

            return .none
        }

        // It was about to start from the saved place: from this one, then.
        if !state.isPlaced {
            place(at: target, &state)

            return .merge(.cancel(id: CancelID.resume), start(at: target, state))
        }

        state.currentTime = target

        return perform { [isPlaying = state.wantsPlay, rate = state.rate] engine in
            let pauses = engine.pauses
            if await engine.seek(to: target), isPlaying, engine.pauses == pauses {
                engine.keepPlaying(rate: rate)
            }
        }
    }

    func skip(by interval: Double, _ state: inout State) -> Effect<Action> {
        if case let .skip(total) = state.hud, (total < 0) == (interval < 0) {
            state.hud = .skip(total + interval)
        } else {
            state.hud = .skip(interval)
        }

        guard state.isPlaced else {
            if let seek = state.pendingSeek {
                state.pendingSeek = min(max(seek + interval, 0), state.duration)
                state.currentTime = state.pendingSeek ?? 0
            } else {
                state.startSkip += interval
            }

            return hudTimer()
        }

        let target = min(max(state.currentTime + interval, 0.0), state.duration)

        state.currentTime = target

        return .merge(
            hudTimer(),
            perform { [isPlaying = state.wantsPlay, rate = state.rate] engine in
                let pauses = engine.pauses
                if await engine.seek(to: target), isPlaying, engine.pauses == pauses {
                    engine.play(rate: rate)
                }
            },
        )
    }
}
