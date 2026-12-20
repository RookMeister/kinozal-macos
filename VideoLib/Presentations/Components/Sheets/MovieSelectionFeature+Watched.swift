import ComposableArchitecture
import Defaults
import Foundation

// «Просмотрено» without playing: set or taken back, here and on the site.
extension MovieSelectionFeature {
    /// The title's tick as the site has it now (in turn with any being set).
    static func readSiteWatched(_ titleId: String) async -> Bool? {
        await SiteWatchedQueue.shared.run { () async -> Bool? in await SiteWatchedQueue.tick(titleId: titleId, to: nil) }.value
    }

    /// Watched or not, without playing: this Mac's saved place (and «Продолжить просмотр»), MyShows, and the site — the
    /// position it keeps and, for a film, its «Просмотрен» tick (see SiteWatchedQueue).
    func setWatched(_ watched: Bool, _ season: MovieSeason?, _ episode: MovieEpisode?, state: inout State) -> Effect<Action> {
        guard let acting = state.selectedActing else { return .none }
        let key = State.positionKey(season, episode)
        let isFilm = season == nil && episode == nil
        let filmId = isFilm ? state.details?.movieId.id : nil
        // The player's real length where it saved one, else the site's; a guess when neither is known.
        let duration = state.durations[key] ?? state.nominalDuration ?? 45 * 60
        let viewed = state.details.map { ViewingLog.Item(path: $0.movieId, name: $0.nameRussian, poster: $0.poster, acting: acting, season: season, episode: episode) }
        let unmarkedKey = state.details.map { MyShowsItem(details: $0, season: season, episode: episode, acting: acting).sessionKey }
        let myShowsItem = watched ? state.details.map { MyShowsItem(details: $0, season: season, episode: episode, acting: acting) } : nil

        state.positions[key] = watched ? PlayerFeature.watchedMark : nil
        if let season, let episode, let place = EpisodePlace(season: season.seasonId, episode: episode.episodeId) {
            state.watchedHere.set(watched, acting.voiceId, place, acting: acting.translatorId)
        }
        if !watched, let season, let episode, EpisodePlace(season: season.seasonId, episode: episode.episodeId) == state.finishedPlace { state.finishedPlace = nil }
        if isFilm, state.siteWatched != nil { state.siteWatched = watched }

        return .run { send in
            if let myShowsItem {
                Task.detached { await MyShowsScrobbler.shared.markWatched(myShowsItem) }
            }
            if let viewed { await ViewingLog.mark(viewed, watched: watched, duration: duration) }
            if !watched {
                // Watched offline and not sent yet: it isn't watched any more.
                if let unmarkedKey { await MyShowsScrobbler.shared.forget(sessionKey: unmarkedKey) }
                await SiteMarks.shared.forget(titleId: acting.voiceId, season: season?.seasonId, episode: episode?.episodeId)
            }

            // Marking: the site counts it watched the way it does when the player reaches the end (position = length).
            let total = Int(duration.rounded())
            let site = await SiteWatchedQueue.shared.run { () async -> Bool? in
                guard Defaults[.isLoggedIn] else { return nil }
                if watched {
                    await SiteMarks.shared.report(SiteMark(acting: acting, season: season, episode: episode, position: total, total: total))
                }
                guard let filmId else { return nil }
                return await SiteWatchedQueue.tick(titleId: filmId, to: watched)
            }
            if filmId != nil { await send(.siteWatchedLoaded(await site.value)) }

            await send(.refreshPositions)
        }
    }

    func setTitleWatched(_ watched: Bool, _ state: inout State) -> Effect<Action> {
        guard state.details?.series != nil else { return setWatched(watched, nil, nil, state: &state) }
        guard state.siteWatched != nil, let titleId = state.details?.movieId.id else {
            return setWatched(watched, state.selectedSeason, state.selectedEpisode, state: &state)
        }
        state.siteWatched = watched
        // Taken back: its last episode too (counted watched without the site's tick).
        let place = watched ? nil : state.finishedPlace
        let last = place.flatMap { place in state.seasons?.first { Int($0.seasonId) == place.season }.flatMap { season in
            season.episodes.first { Int($0.episodeId) == place.episode }.map { (season, $0) }
        } }
        return .merge(
            last.map { .send(.setWatched(false, $0.0, $0.1)) } ?? .none,
            .run { send in
                let site = await SiteWatchedQueue.shared.run { () async -> Bool? in await SiteWatchedQueue.tick(titleId: titleId, to: watched) }
                await send(.siteWatchedLoaded(await site.value))
            }
        )
    }
}
