import ComposableArchitecture
import Foundation

// Which seasons each voice-over has, for the voice-overs' window. The site is asked only while it's open, one voice-over
// after another, and not again for a week.
extension MovieSelectionFeature {
    /// At most this many voice-overs asked about each time the window opens, the most watched first.
    private static let voicesAtOnce = 10

    /// What the title's page came with is its own voice-over's seasons: nothing to ask for.
    func takePageSeasons(_ details: MovieDetailed, _ state: inout State) {
        guard let series = details.series, let seasons = series.seasons, !seasons.isEmpty,
              let acting = details.voiceActing?.first(where: { $0.translatorId == series.acting }),
              // The site's answer is such a page too, or neither has the episodes' addresses.
              acting.url != nil || seasons.allSatisfy({ $0.episodes.allSatisfy { $0.url == nil } })
        else { return }
        keep(seasons, of: series.acting, &state)
    }

    func keep(_ seasons: [MovieSeason], of acting: String, _ state: inout State) {
        guard !seasons.isEmpty else { return }
        state.readSeasons[acting] = seasons
        state.voiceSeasons[acting] = VoiceSeasons(seasons)
        if let titleId = state.details?.movieId.id { VoiceSeasons.keep(state.voiceSeasons, titleId: titleId) }
    }

    func readVoices(_ state: inout State) -> Effect<Action> {
        guard let details = state.details, details.series != nil, let titleId = details.movieId.id else { return .none }

        let shares = Dictionary((details.voiceActingRating ?? []).map { ($0.name, $0.percent) }, uniquingKeysWith: max)
        let actings = (details.voiceActing ?? [])
            .filter { !state.failedVoices.contains($0.translatorId) }
            .sorted { (shares[$0.name] ?? 0) > (shares[$1.name] ?? 0) }
        let unread = VoiceSeasons.unread(actings.map(\.translatorId), known: state.voiceSeasons, limit: Self.voicesAtOnce, now: .now)
            .compactMap { id in actings.first { $0.translatorId == id } }
        guard !unread.isEmpty else { return .none }

        state.isReadingVoices = true

        return .run { [favs = details.favs] send in
            var failures = 0
            for (index, acting) in unread.enumerated() {
                // Never a burst: the site closes itself to those.
                if index > 0 { try await clock.sleep(for: .seconds(1)) }
                do {
                    let seasons = try await movieDetailsRepository.getSeriesSeasons(movieId: titleId, voiceActing: acting, favs: favs)
                    await send(.voiceRead(acting.translatorId, seasons))
                } catch {
                    try Task.checkCancellation()
                    await send(.voiceRead(acting.translatorId, nil))
                    failures += 1
                    // Not this voice-over's trouble but the site's.
                    if failures == 2 { break }
                }
            }
            await send(.voicesRead, animation: .smooth(duration: 0.25))
        }
        .cancellable(id: CancelID.voices, cancelInFlight: true)
    }
}
