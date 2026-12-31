import ComposableArchitecture
import SQLiteData

// What's chosen, one thing after another: the voice-over, its season and episode, then their video.
extension MovieSelectionFeature {
    func actingChanged(_ state: inout State) -> Effect<Action> {
        state.selectedSeason = nil
        state.selectedEpisode = nil
        state.selectedQuality = nil
        state.seasons = nil
        state.movie = nil
        state.positions = [:]
        state.durations = [:]

        let cancel = Effect<Action>.merge(.cancel(id: CancelID.seasons), .cancel(id: CancelID.video), .cancel(id: CancelID.positions))

        guard let details = state.details, let selectedActing = state.selectedActing else { return cancel }

        guard details.series != nil else {
            return .concatenate(cancel, .merge(
                loadVideo(details: details, acting: selectedActing, season: nil, episode: nil),
                .run { send in
                    await send(.positionsLoaded(readPositions(selectedActing)), animation: .smooth(duration: 0.3))
                }
                .cancellable(id: CancelID.positions, cancelInFlight: true)
            ))
        }

        guard let movieId = details.movieId.id else {
            state.isErrorPresented = true

            return cancel
        }

        return .concatenate(
            cancel,
            .run { [known = state.readSeasons[selectedActing.translatorId]] send in
                // Where the episodes were left first (a local read): which one opens depends on it.
                await send(.positionsLoaded(readPositions(selectedActing)))

                let result = await Result {
                    if let known { known } else { try await movieDetailsRepository.getSeriesSeasons(movieId: movieId, voiceActing: selectedActing, favs: details.favs) }
                }

                await send(.seasonsLoaded(result), animation: .easeInOut)
            }
            .cancellable(id: CancelID.seasons, cancelInFlight: true)
        )
    }

    func seasonChanged(_ state: inout State) -> Effect<Action> {
        state.selectedQuality = nil
        state.movie = nil

        let episodes = state.selectedSeason?.episodes

        // Where you'd go on in this season, if it's that one; otherwise its first episode.
        state.selectedEpisode = if let target = openingTarget(state), target.season == state.selectedSeason {
            target.episode
        } else {
            episodes?.first
        }

        return episodeChanged(&state)
    }

    /// Where to go on in the chosen voice-over: the episode you stopped at, or once its card is ticked, the next one (the
    /// next season's first after a season's last). Left partway on this Mac, it's still that one, ticked or not.
    func resumeTarget(_ state: State) -> (season: MovieSeason, episode: MovieEpisode)? {
        guard let point = state.stop, let seasons = state.seasons,
              let seasonIndex = seasons.firstIndex(where: { $0.seasonId == point.season }),
              let index = seasons[seasonIndex].episodes.firstIndex(where: { $0.episodeId == point.episode })
        else { return nil }

        let season = seasons[seasonIndex]
        let episode = season.episodes[index]

        let position = state.positions[State.positionKey(season, episode)] ?? 0
        let isPartway = position >= 10 && !State.isPlayedToEnd(position)
        guard !isPartway, state.isWatched(season, episode) else { return (season, episode) }

        if index + 1 < season.episodes.count {
            return (season, season.episodes[index + 1])
        }
        if seasonIndex + 1 < seasons.count, let first = seasons[seasonIndex + 1].episodes.first {
            return (seasons[seasonIndex + 1], first)
        }
        return (season, episode)
    }

    /// Where a series opens: where to go on; in a voice-over without that episode, its nearest one before. nil: nothing of
    /// it in «История», so it starts from the first.
    func openingTarget(_ state: State) -> (season: MovieSeason, episode: MovieEpisode)? {
        if let target = resumeTarget(state) { return target }
        guard let stop = state.stop, let place = EpisodePlace(season: stop.season, episode: stop.episode) else { return nil }

        return (state.seasons ?? []).flatMap { season in season.episodes.map { (season: season, episode: $0) } }
            .last { EpisodePlace(season: $0.season.seasonId, episode: $0.episode.episodeId).map { $0 <= place } ?? false }
    }

    /// This Mac's saved places in one voice-over (all its episodes, or the film), and their lengths, by
    /// `State.positionKey`.
    func readPositions(_ acting: MovieVoiceActing) async -> SavedPlaces {
        let last = Viewing.latest(await ViewingLog.played(acting.voiceId), acting: acting.translatorId)
        let watchedHere = (try? await database.read { db in
            try LocalWatched.read(db, titleIds: [acting.voiceId])
        }) ?? LocalWatched()

        return SavedPlaces(
            watchedHere: watchedHere,
            positions: last.compactMapValues(\.place),
            durations: last.compactMapValues { $0.duration > 0 ? $0.duration : nil }
        )
    }

    func episodeChanged(_ state: inout State) -> Effect<Action> {
        state.selectedQuality = nil
        state.movie = nil

        guard let details = state.details,
              let selectedSeason = state.selectedSeason,
              let selectedEpisode = state.selectedEpisode,
              let selectedActing = state.selectedActing
        else {
            return .cancel(id: CancelID.video)
        }

        return loadVideo(details: details, acting: selectedActing, season: selectedSeason, episode: selectedEpisode)
    }

    func loadVideo(details: MovieDetailed, acting: MovieVoiceActing, season: MovieSeason?, episode: MovieEpisode?) -> Effect<Action> {
        .run { send in
            let result = await Result { try await movieDetailsRepository.getMovieVideo(voiceActing: acting, season: season, episode: episode, favs: details.favs) }

            await send(.videoLoaded(result), animation: .easeInOut)
        }
        .cancellable(id: CancelID.video, cancelInFlight: true)
    }
}

/// Saved places and lengths read from this Mac's database (see `MovieSelectionFeature.readPositions`).
struct SavedPlaces: Equatable, Sendable {
    var watchedHere = LocalWatched()
    var positions: [String: Double]
    var durations: [String: Double]
}

