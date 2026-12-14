import AVKit
import ComposableArchitecture
import Defaults
import SQLiteData
import SwiftUI

// The controls, the HUD, the pause screen and the timers around them.
extension PlayerFeature {
    func hudTimer(seconds: Double = 1.1) -> Effect<Action> {
        .run { send in
            try await clock.sleep(for: .seconds(seconds))
            await send(.hudExpired, animation: .easeOut(duration: 0.35))
        }
        .cancellable(id: CancelID.hud, cancelInFlight: true)
    }

    /// Shows or hides the controls. Showing them ends the pause screen and, while paused, counts the pause anew;
    /// during playback they hide again 3 s later.
    func setMask(_ isMaskShown: Bool, _ state: inout State) -> Effect<Action> {
        guard !state.isMaskLocked else { return .cancel(id: CancelID.pauseScreen) }

        state.isMaskShow = isMaskShown

        if isMaskShown {
            state.isPauseScreenShown = false
        }

        guard isMaskShown, !state.isLoading, state.isPlaying else {
            return .merge(.cancel(id: CancelID.hideMask), isMaskShown ? armPauseScreen(state) : .cancel(id: CancelID.pauseScreen))
        }

        return .merge(
            .cancel(id: CancelID.pauseScreen),
            .run { send in
                try await clock.sleep(for: .seconds(3))

                await send(.hideMaskFired, animation: .easeInOut)
            }
            .cancellable(id: CancelID.hideMask, cancelInFlight: true)
        )
    }

    /// The pause screen comes 6 s into a pause with nothing touched (2 s after the sleep timer: you've likely dozed
    /// off). Sent without animation: the view has its own curves.
    func armPauseScreen(_ state: State) -> Effect<Action> {
        guard state.canShowPauseScreen else { return .cancel(id: CancelID.pauseScreen) }

        var delay: Double = state.pauseReason == .sleepTimer ? 2 : 6

        #if DEBUG
        // Test hook: KP_PAUSE_DELAY=1 brings it sooner, for screenshots.
        if let value = ProcessInfo.processInfo.environment["KP_PAUSE_DELAY"].flatMap(Double.init) { delay = value }
        #endif

        return .run { [delay] send in
            try await clock.sleep(for: .seconds(delay))

            await send(.pauseScreenFired)
        }
        .cancellable(id: CancelID.pauseScreen, cancelInFlight: true)
    }

    /// A key, a click or a jump while paused (or under the pause screen) brings the controls back and counts the
    /// pause anew; during playback it changes nothing (an arrow only shows the HUD).
    func noteActivity(_ state: inout State) -> Effect<Action> {
        guard !state.isPlaying || state.isPauseScreenShown else { return .none }

        return .merge(showCursor(), setMask(!state.isPictureInPictureActive, &state))
    }

    func resetSleepTimer(_ state: inout State) -> Effect<Action> {
        updateNextTimer(&state)

        guard let timer = state.timer, timer > 0, state.isPlaying else { return .cancel(id: CancelID.sleepTimer) }

        return .run { send in
            try await clock.sleep(for: .seconds(timer))

            await send(.sleepTimerFired)
        }
        .cancellable(id: CancelID.sleepTimer, cancelInFlight: true)
    }

    func updateNextTimer(_ state: inout State) {
        let remaining = (state.duration - state.currentTime) / 60

        // A jump back out of the last minute brings «Смотреть титры»'s card back next time.
        if remaining > 1, state.isNextDismissed {
            state.isNextDismissed = false
        }

        if remaining > 0, remaining <= 1, Defaults[.autoNextEpisode], state.hasNextEpisode, state.timer != -1, !state.isPictureInPictureActive, !state.isNextDismissed {
            state.nextTimer = min(remaining, 1.0)
        } else if state.nextTimer != nil {
            state.nextTimer = nil
        }
    }

    /// 754 → «12:34», 3754 → «1:02:34».
    static func clock(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    func perform(_ operation: @escaping @MainActor @Sendable (PlayerEngine) async -> Void) -> Effect<Action> {
        .run { [engine] _ in await operation(engine) }
    }

    func showCursor(_ isShowed: Bool = true) -> Effect<Action> {
        perform { $0.showCursor(isShowed) }
    }
}
