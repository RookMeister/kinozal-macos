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
        state.playsAfterSetup = isPlaying

        let configuration = PlayerEngine.Configuration(
            urls: urls,
            subtitles: state.movie.subtitles,
            title: state.name,
            album: state.voiceActing.name,
            artist: state.season.flatMap { season in state.episode.map { "Season \(season.name) Episode \($0.name)" } },
            poster: state.poster,
            videoGravity: state.videoGravity,
            ambientLight: state.isAmbientLightVisible,
            volume: state.volume,
            isMuted: state.isMuted,
            rate: state.rate
        )

        var effects: [Effect<Action>] = [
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
                    guard let thumbnails = try? await getMovieThumbnailsUseCase(path: path) else { return }

                    await send(.thumbnailsLoaded(thumbnails))
                }
            )
        }

        return .merge(effects)
    }

    func startPlayback(_ state: State) -> Effect<Action> {
        if let seek = state.pendingSeek {
            return perform { [rate = state.rate, isPlaying = state.playsAfterSetup] engine in
                _ = await engine.seek(to: seek)

                if isPlaying {
                    engine.play(rate: rate)
                }
            }
        }

        return .run { [voiceActing = state.voiceActing, season = state.season, episode = state.episode] send in
            let position = try? await database.read { db in
                try PlayerPosition
                    .where {
                        $0.id.id.eq(voiceActing.voiceId) &&
                            $0.id.acting.eq(voiceActing.translatorId) &&
                            $0.id.season.eq(season?.seasonId ?? "") &&
                            $0.id.episode.eq(episode?.episodeId ?? "")
                    }
                    .fetchOne(db)
            }

            await send(.playbackPositionLoaded(position?.position))
        }
    }

    /// Resumes past the first 10 s and not in the last 90 (the credits) nor once played to the end: from the start
    /// then. Seeks first, so the picture doesn't flash the start.
    func resume(from position: Double?, _ state: inout State) -> Effect<Action> {
        var position = position
        if let saved = position, saved < 10 || saved >= Self.watchedMark || saved > state.duration - 90 {
            position = nil
        }

        var notice = Effect<Action>.none
        if let position, position >= 30 {
            state.hud = .notice(icon: "arrow.counterclockwise", text: "Продолжаем с \(Self.clock(position))")
            notice = hudTimer(seconds: 2.6)
        }

        return .merge(notice, perform { [rate = state.rate, isPlaying = state.playsAfterSetup] engine in
            if let position {
                let isComplete = await engine.seek(to: position)

                if isPlaying, isComplete {
                    engine.play(rate: rate)
                }
            } else if isPlaying {
                engine.play(rate: rate)
            }
        })
    }

    func switchTrack(to season: MovieSeason, _ episode: MovieEpisode, _ state: inout State) -> Effect<Action> {
        let report = reportProgress(state, closesViewing: true)
        let dropVoice = cancelVoice(&state)

        resetState(&state)

        if let offline = state.offline {
            let result: Result<MovieVideo, any Error> = offline.file(season, episode).map { .success($0.movie) } ?? .failure(CocoaError(.fileNoSuchFile))
            if let quality = offline.file(season, episode)?.quality { state.quality = quality }

            return .merge(report, dropVoice, .run { [engine] send in
                await engine.reset()
                await send(.trackLoaded(season, episode, result))
            }
            .cancellable(id: CancelID.track, cancelInFlight: true))
        }

        return .merge(report, dropVoice, .run { [engine, voiceActing = state.voiceActing, favs = state.favs] send in
            await engine.reset()

            let result = await Result { try await getMovieVideoUseCase(voiceActing: voiceActing, season: season, episode: episode, favs: favs) }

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
                let result = await Result { try await getMovieVideoUseCase(voiceActing: acting, season: nil, episode: nil, favs: favs) }

                await send(.voiceLoaded(acting, nil, nil, nil, result))

                return
            }

            do {
                let seasons = try await getSeriesSeasonsUseCase(movieId: movieId, voiceActing: acting, favs: favs)

                guard let newSeason = seasons.first(where: { $0.seasonId == season.seasonId }),
                      let newEpisode = newSeason.episodes.first(where: { $0.episodeId == episode.episodeId })
                else {
                    await send(.voiceRefused("В озвучке «\(acting.name)» нет этой серии"))

                    return
                }

                let result = await Result { try await getMovieVideoUseCase(voiceActing: acting, season: newSeason, episode: newEpisode, favs: favs) }

                await send(.voiceLoaded(acting, seasons, newSeason, newEpisode, result))
            } catch {
                await send(.voiceLoaded(acting, nil, nil, nil, .failure(error)))
            }
        }
        .cancellable(id: CancelID.voice, cancelInFlight: true)
    }

    /// Drops a voice-over still loading when another episode, quality, a retry or an error comes first: its stream is
    /// for what was on then. Its «Озвучка: …» notice goes with it.
    func cancelVoice(_ state: inout State) -> Effect<Action> {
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
        state.thumbnails = nil
        state.duration = .greatestFiniteMagnitude
        state.currentTime = 0.0
        state.isPauseScreenShown = false
        state.pauseReason = .user
        state.isNextDismissed = false
        state.ticksSinceReport = 0
        state.pendingResume = nil
    }

    func togglePlayback(_ state: State) -> Effect<Action> {
        perform { [isPlaying = state.isPlaying, rate = state.rate] engine in
            if isPlaying {
                engine.pause()
            } else {
                engine.play(rate: rate)
            }
        }
    }

    func skip(by interval: Double, _ state: inout State) -> Effect<Action> {
        let target = min(max(state.currentTime + interval, 0.0), state.duration)

        state.currentTime = target

        if case let .skip(total) = state.hud, (total < 0) == (interval < 0) {
            state.hud = .skip(total + interval)
        } else {
            state.hud = .skip(interval)
        }

        return .merge(
            hudTimer(),
            perform { [isPlaying = state.isPlaying, rate = state.rate] engine in
                if await engine.seek(to: target), isPlaying {
                    engine.play(rate: rate)
                }
            },
        )
    }
}
