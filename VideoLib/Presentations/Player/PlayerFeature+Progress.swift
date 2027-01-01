import AVKit
import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI

// Where it was left: the journal of viewings, the site's «Досмотреть» and MyShows.
extension PlayerFeature {
    /// Tells the site how far this episode or film got (logged in only), so its «Досмотреть», the TV and the title's
    /// page pick up here. outlivesWindow: sent from closing, it finishes even though the player is gone.
    func reportProgress(_ state: State, position: Double? = nil, closesViewing: Bool = false, outlivesWindow: Bool = false) -> Effect<Action> {
        guard state.isOwnHistory else { return .none }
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
        let isWatched = Double(position) >= state.duration - ViewingRule.credits
        let duration = state.duration
        // The site takes for watched whatever it hears of: not a video started by accident and closed at once.
        let isForSite = isWatched || Double(state.playedTicks) >= ViewingRule.least

        // MyShows: the credits count as the end there too. Its own task: a newer report cancelling this one must not
        // cut a `/stop` short.
        let percent = isWatched ? 100 : Double(position) / duration * 100
        let myShowsItem = state.myShowsItem
        let scrobble = Effect<Action>.run { _ in
            Task.detached { await MyShowsScrobbler.shared.progress(myShowsItem, percent: percent, final: closesViewing) }
        }

        let viewed = state.viewingItem
        let deliver: @Sendable () async -> Void = {
            let filmEnded = await ViewingLog.record(viewed, position: Double(position), duration: duration, finished: isWatched)
            if closesViewing { ViewingLog.isPlaying(nil) }
            // On disk before anything is sent: the site may not answer before the app quits.
            if filmEnded { WatchLibrary.keepTick(viewed.titleId, true) }
            if isForSite { await SiteMarks.shared.report(SiteMark(acting: voiceActing, season: season, episode: episode, position: position, total: total)) }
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

extension PlayerFeature.State {
    /// What's on, for the journal.
    var viewingItem: ViewingLog.Item {
        .init(path: myShowsTitle.siteId, name: name, poster: poster, acting: voiceActing, season: season, episode: episode)
    }
}
