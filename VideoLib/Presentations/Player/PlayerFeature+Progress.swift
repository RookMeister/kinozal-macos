import AVKit
import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI

// Where it was left: this Mac's history, the site's «Досмотреть» and MyShows.
extension PlayerFeature {
    /// Where this episode or film was left (or `watchedMark`), for this Mac: the player resumes there, and the title's
    /// page offers «Продолжить» and ticks the episodes.
    func savePosition(_ position: Double, duration: Double?, voiceActing: MovieVoiceActing, season: MovieSeason?, episode: MovieEpisode?) async {
        try? await database.write { db in
            try PlayerPosition
                .upsert {
                    PlayerPosition.Draft(
                        id: PlayerPosition.ID(
                            id: voiceActing.voiceId,
                            acting: voiceActing.translatorId,
                            season: season?.seasonId,
                            episode: episode?.episodeId
                        ),
                        position: position,
                        duration: duration
                    )
                }
                .execute(db)
        }
    }

    /// The title's row in this Mac's history (what was last played of it, how far, how long it runs): posters and
    /// «Продолжить просмотр» show it. Written as often as the site hears, not every second.
    static func saveHistory(_ position: Double, duration: Double, voiceActing: MovieVoiceActing, season: MovieSeason?, episode: MovieEpisode?) async {
        @Dependency(\.defaultDatabase) var database
        try? await database.write { db in
            try WatchHistory
                .upsert {
                    WatchHistory.Draft(
                        id: voiceActing.voiceId,
                        acting: voiceActing.translatorId,
                        season: season?.seasonId ?? "",
                        episode: episode?.episodeId ?? "",
                        position: position,
                        duration: duration,
                        updatedAt: Date().timeIntervalSince1970
                    )
                }
                .execute(db)
        }
    }

    /// Tells the site how far this episode or film got (logged in only), so its «Досмотреть», the TV and the title's
    /// page pick up here. outlivesWindow: sent from closing, it finishes even though the player is gone.
    func reportProgress(_ state: State, position: Double? = nil, closesViewing: Bool = false, outlivesWindow: Bool = false) -> Effect<Action> {
        guard state.isReady, state.duration > 0, state.duration < .greatestFiniteMagnitude else { return .none }
        // Played to its end and back at the start: the site already heard it was watched.
        guard position != nil || state.endedItem != state.itemKey else { return .none }

        let position = Int(min(position ?? state.currentTime, state.duration).rounded())
        let total = Int(state.duration.rounded())

        guard position > 0 else { return .none }

        let voiceActing = state.voiceActing
        let season = state.season
        let episode = state.episode
        let key = state.itemKey

        // The credits count as watched, as the player itself treats them next time.
        let historyPosition = Double(position) >= state.duration - 90 ? Self.watchedMark : Double(position)
        let duration = state.duration

        // MyShows: the credits count as the end there too. Its own task: a newer report cancelling this one must not
        // cut a `/stop` short.
        let percent = historyPosition == Self.watchedMark ? 100 : Double(position) / duration * 100
        let myShowsItem = state.myShowsItem
        let scrobble = Effect<Action>.run { _ in
            Task.detached { await MyShowsScrobbler.shared.progress(myShowsItem, percent: percent, final: closesViewing) }
        }

        let viewed = ViewingLog.Item(path: state.myShowsTitle.siteId, name: state.name, poster: state.poster, acting: voiceActing, season: season, episode: episode)
        let deliver: @Sendable () async -> Void = {
            let filmEnded = await ViewingLog.record(viewed, position: Double(position), duration: duration, finished: historyPosition == Self.watchedMark)
            // On disk before anything is sent: the site may not answer before the app quits.
            if filmEnded { WatchLibrary.keepTick(viewed.titleId, true) }
            await Self.saveHistory(historyPosition, duration: duration, voiceActing: voiceActing, season: season, episode: episode)

            await SiteMarks.shared.report(SiteMark(acting: voiceActing, season: season, episode: episode, position: position, total: total))
            if filmEnded { _ = await SiteWatchedQueue.shared.run { await WatchLibrary.tick(viewed.titleId, true) } }
        }

        if outlivesWindow {
            return .merge(scrobble, .run { _ in Task { await deliver() } })
        }

        return .merge(
            scrobble,
            .run { _ in await deliver() }
                .cancellable(id: CancelID.report(key), cancelInFlight: true)
        )
    }
}
