import AVKit
import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI

// What the player engine and the settings report, and how the state follows.
extension PlayerFeature {
    func handle(_ event: PlayerEvent, _ state: inout State) -> Effect<Action> {
        switch event {
        case let .time(seconds):
            state.currentTime = seconds
            updateNextTimer(&state)

            return .none

        case let .positionTick(seconds):
            // Played to its end: the jump back to the start is neither where it was left nor news for the site.
            guard state.endedItem != state.itemKey else { return .none }

            state.ticksSinceReport += 1

            var report = Effect<Action>.none
            if state.ticksSinceReport >= 15 {
                state.ticksSinceReport = 0
                report = reportProgress(state)
            }

            // In the last 90 s (the credits) it counts as watched, as the player itself treats it next time.
            let position = seconds > state.duration - 90 ? Self.watchedMark : seconds

            return .merge(report, .run { [voiceActing = state.voiceActing, season = state.season, episode = state.episode, duration = state.knownDuration] _ in
                await savePosition(position, duration: duration, voiceActing: voiceActing, season: season, episode: episode)
            })

        case .status(.readyToPlay):
            state.isReady = true
            state.isFocused = true
            updateNextTimer(&state)

            return .merge(
                .run { [voiceActing = state.voiceActing, season = state.season, episode = state.episode] _ in
                    // Not waited for: with no connection it would hold up what follows.
                    Task { await SiteMarks.shared.report(SiteMark(acting: voiceActing, season: season, episode: episode)) }

                    try? await database.write { db in
                        try SelectPosition
                            .upsert {
                                SelectPosition.Draft(
                                    id: voiceActing.voiceId,
                                    acting: voiceActing.translatorId,
                                    season: season?.seasonId,
                                    episode: episode?.episodeId
                                )
                            }
                            .execute(db)
                    }
                },
                .run { [engine, subtitles = state.subtitles, file = state.offline?.file(state.season, state.episode)?.url] send in
                    if let file {
                        await send(.subtitleFilesFound(SubtitleFile.beside(file)), animation: .easeInOut(duration: 0.15))
                        return
                    }

                    let options = await engine.subtitleOptions(selecting: subtitles)

                    await send(.subtitleOptionsLoaded(options), animation: .easeInOut(duration: 0.15))
                },
                perform { [mode = state.trackCommandMode] engine in engine.configureTrackCommands(mode) },
                // Reloaded while paused (another quality or voice-over): the pause counts from here.
                state.playsAfterSetup ? .none : armPauseScreen(state),
                startPlayback(state)
            )

        case .status:
            return .none

        case let .timeControlStatus(status):
            let wasPlaying = state.isPlaying

            switch status {
            case .playing:
                state.isPlaying = true
                state.isLoading = false
                state.pauseReason = .user
                // Played again after its end: where it is from now on is saved again.
                state.endedItem = nil
            case .paused:
                // The same status again under the pause screen: nothing changed, keep it.
                if state.isPauseScreenShown, !state.isPlaying, !state.isLoading { return .none }

                state.isPlaying = false
                state.isLoading = false
                if wasPlaying {
                    state.ticksSinceReport = 0
                }
            default:
                state.isPlaying = false
                state.isLoading = true
            }

            updateNextTimer(&state)

            return .merge(
                status == .paused && wasPlaying ? reportProgress(state) : .none,
                showCursor(),
                setMask(!state.isPictureInPictureActive, &state)
            )

        case let .isMuted(isMuted):
            updateNextTimer(&state)

            return .merge(
                .run { _ in Defaults[.isMuted] = isMuted },
                showCursor(),
                setMask(!state.isPictureInPictureActive, &state)
            )

        case let .volume(volume):
            updateNextTimer(&state)

            return .merge(
                perform { engine in
                    Defaults[.volume] = volume

                    engine.setMuted(Defaults[.isMuted])
                },
                showCursor(),
                setMask(!state.isPictureInPictureActive, &state)
            )

        case let .duration(duration):
            state.duration = duration
            updateNextTimer(&state)

            // The saved position was waiting for it.
            guard let saved = state.pendingResume else { return .none }

            state.pendingResume = nil

            return .merge(.cancel(id: CancelID.resume), resume(from: saved, &state))

        case let .loadedTimeRanges(ranges):
            state.loadedTimeRanges = ranges

            return .none

        case let .failed(error):
            let dropVoice = cancelVoice(&state)

            resetState(&state)
            state.error = EquatableError(error)

            return .merge(dropVoice, perform { $0.reset() })

        case .didPlayToEnd:
            let isPictureInPictureActive = state.isPictureInPictureActive
            let advances: Bool = Defaults[.autoNextEpisode] && state.timer != -1 && state.hasNextEpisode
            let report = reportProgress(state, position: state.duration, closesViewing: true)

            if let season = state.season, let episode = state.episode {
                state.finishedEpisodes.insert(State.episodeKey(season, episode))
            }

            if !advances, !isPictureInPictureActive {
                state.pauseReason = .finished
            }

            state.endedItem = state.itemKey

            return .merge(report, .run { [engine, voiceActing = state.voiceActing, season = state.season, episode = state.episode, duration = state.knownDuration] send in
                // The player stays at the end (Play starts it over). Watched: the title's page ticks it and the
                // player starts it over next time.
                await savePosition(Self.watchedMark, duration: duration, voiceActing: voiceActing, season: season, episode: episode)

                if isPictureInPictureActive {
                    await engine.stopPictureInPicture()
                } else if advances {
                    await send(.nextTrackTapped, animation: .easeInOut(duration: 0.15))
                }
            })

        case let .routesDetected(routesDetected):
            state.routesDetected = routesDetected

            return .none

        case let .pictureInPictureActive(isActive):
            state.isPictureInPictureActive = isActive
            if isActive { state.isPauseScreenShown = false }
            updateNextTimer(&state)

            return .merge(
                showCursor(),
                setMask(!isActive, &state),
                perform { [isVisible = state.isAmbientLightVisible] engine in engine.setAmbientLight(isVisible) }
            )

        case let .pictureInPicturePossible(isPossible):
            state.isPictureInPicturePossible = isPossible

            return .none

        case let .remote(command):
            switch command {
            case .play:
                return perform { [rate = state.rate] engine in engine.play(rate: rate) }
            case .pause:
                return perform { $0.pause() }
            case .togglePlayPause:
                return togglePlayback(state)
            case let .changePosition(position):
                return .merge(noteActivity(&state), perform { _ = await $0.seek(to: position) })
            case let .changeRate(rate):
                return .run { _ in Defaults[.rate] = rate }
            case let .skip(interval):
                return .merge(noteActivity(&state), skip(by: interval, &state))
            case .previousTrack:
                return .run { send in await send(.previousTrackTapped, animation: .easeInOut(duration: 0.15)) }
            case .nextTrack:
                return .run { send in await send(.nextTrackTapped, animation: .easeInOut(duration: 0.15)) }
            }
        }
    }

    func handle(_ change: DefaultsChange, _ state: inout State) -> Effect<Action> {
        switch change {
        case let .rate(rate):
            state.rate = rate

            return perform { [isPlaying = state.isPlaying] engine in engine.setRate(rate, isPlaying: isPlaying) }

        case let .isMuted(isMuted):
            state.isMuted = isMuted

            return .none

        case let .volume(volume):
            state.volume = volume

            return .none

        case let .spatialAudio(spatialAudio):
            return perform { $0.setSpatialAudio(spatialAudio) }

        case let .playerFullscreen(playerFullscreen):
            state.playerFullscreen = playerFullscreen

            return .none

        case let .videoGravity(videoGravity):
            state.videoGravity = videoGravity

            return perform { [isVisible = state.isAmbientLightVisible] engine in
                engine.setAmbientLight(isVisible)
                engine.setVideoGravity(videoGravity)
            }

        case let .ambientLight(ambientLight):
            state.ambientLight = ambientLight

            return perform { [isVisible = state.isAmbientLightVisible] engine in engine.setAmbientLight(isVisible) }

        case let .mediaControlButtonIsSeeking(isSeeking):
            state.mediaControlButtonIsSeeking = isSeeking

            guard state.isReady else { return .none }

            return perform { [mode = state.trackCommandMode] engine in engine.configureTrackCommands(mode) }
        }
    }

    func observeDefaults() -> Effect<Action> {
        .run { send in
            await withTaskGroup(of: Void.self) { group in
                group.addTask { for await value in Defaults.updates(.rate, initial: false) { await send(.defaultsChanged(.rate(value))) } }
                group.addTask { for await value in Defaults.updates(.isMuted, initial: false) { await send(.defaultsChanged(.isMuted(value)), animation: .easeInOut(duration: 0.15)) } }
                group.addTask { for await value in Defaults.updates(.volume, initial: false) { await send(.defaultsChanged(.volume(value)), animation: .easeInOut(duration: 0.15)) } }
                group.addTask { for await value in Defaults.updates(.spatialAudio, initial: false) { await send(.defaultsChanged(.spatialAudio(value))) } }
                group.addTask { for await value in Defaults.updates(.playerFullscreen, initial: false) { await send(.defaultsChanged(.playerFullscreen(value))) } }
                group.addTask { for await value in Defaults.updates(.videoGravity, initial: false) { await send(.defaultsChanged(.videoGravity(value))) } }
                group.addTask { for await value in Defaults.updates(.ambientLight, initial: false) { await send(.defaultsChanged(.ambientLight(value))) } }
                group.addTask { for await value in Defaults.updates(.mediaControlButtonIsSeeking, initial: false) { await send(.defaultsChanged(.mediaControlButtonIsSeeking(value))) } }
            }
        }
        .cancellable(id: CancelID.defaults, cancelInFlight: true)
    }
}

extension PlayerEvent {
    var animation: Animation? {
        switch self {
        case .time, .positionTick, .loadedTimeRanges, .duration, .status, .isMuted, .volume, .remote, .didPlayToEnd:
            nil
        case .timeControlStatus, .routesDetected, .pictureInPicturePossible:
            .easeInOut(duration: 0.15)
        case .failed, .pictureInPictureActive:
            .easeInOut
        }
    }
}
