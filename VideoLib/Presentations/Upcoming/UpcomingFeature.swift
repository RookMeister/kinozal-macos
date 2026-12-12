import ComposableArchitecture
import Defaults
import Foundation

/// КиноЗал: «Скоро выйдет» behind the scenes: while the app is open it looks at the site's «Новые серии» every half an
/// hour and at the pages of awaited titles («Напомнить о выходе»), and tells what came out.
@Reducer
struct UpcomingFeature {
    @ObservableState
    struct State: Equatable {}

    enum Action {
        case start
        case tick(isFirst: Bool)
        /// The site's «Новые серии», asked for again (Home and the library take them from here).
        case feedLoaded([SeriesUpdateGroup])
        case episodesMatched([HomeFeature.NewEpisode], groups: [SeriesUpdateGroup])
        case reminderChecked(String, MovieDetailed)
        /// A title's page was opened: an awaited one that's out has done its job.
        case pageOpened(String, MovieDetailed)
        case planAiringDays([SeriesReleases])
    }

    private enum CancelID { case plan }

    private static let period: Duration = .seconds(30 * 60)
    /// Leaves the first moments after launch to Home's own requests.
    private static let launchDelay: Duration = .seconds(25)

    @Dependency(\.getSeriesUpdatesUseCase) private var getSeriesUpdatesUseCase
    @Dependency(\.getMovieDetailsUseCase) private var getMovieDetailsUseCase
    @Dependency(\.date.now) private var now

    var body: some ReducerOf<Self> {
        Reduce { _, action in
            switch action {
            case .start:
                return .run { send in
                    try await Task.sleep(for: Self.launchDelay)
                    await send(.tick(isFirst: true))
                    while true {
                        try await Task.sleep(for: Self.period)
                        await send(.tick(isFirst: false))
                    }
                }

            case let .tick(isFirst):
                guard SiteAddress.isConfigured else { return .none }
                let due = Defaults[.releaseReminders].filter { $0.isDue(now: now) }
                // At launch Home asks for the feed itself.
                let asksFeed = !isFirst && Defaults[.isLoggedIn]

                return .run { send in
                    if asksFeed, let groups = try? await getSeriesUpdatesUseCase() {
                        await send(.feedLoaded(groups))
                    }
                    for reminder in due {
                        try await BrowsePace.next()
                        guard let details = try? await getMovieDetailsUseCase(movieId: reminder.id) else { continue }
                        await send(.reminderChecked(reminder.id, details))
                    }
                }

            case let .episodesMatched(episodes, groups):
                let released = groups.flatMap(\.releasedEpisodes).map(\.releaseKey)
                let seen = Defaults[.seenReleases]
                Defaults[.seenReleases] = released
                // The first look only remembers what's there.
                guard let seen else { return .none }
                let new = episodes.filter { !seen.contains($0.releaseKey) }
                guard !new.isEmpty else { return .none }

                return .run { _ in await ReleaseNotifier.episodesOut(new) }

            case let .reminderChecked(id, details):
                guard let index = Defaults[.releaseReminders].firstIndex(where: { $0.id == id }) else { return .none }
                var reminder = Defaults[.releaseReminders][index]
                reminder.releaseDate = details.releaseDate ?? reminder.releaseDate
                reminder.checkedAt = now
                let isOutNow = details.isOut && reminder.availableSince == nil
                if isOutNow { reminder.availableSince = now }
                Defaults[.releaseReminders][index] = reminder
                guard isOutNow else { return .none }

                return .run { [reminder] _ in await ReleaseNotifier.titleOut(reminder) }

            case let .pageOpened(id, details):
                if details.isOut, Defaults[.releaseReminders].contains(where: { $0.id == id }) {
                    Defaults[.releaseReminders].removeAll { $0.id == id }
                }
                return .none

            case let .planAiringDays(series):
                return .run { [now] _ in await ReleaseNotifier.planAiringDays(series, now: now) }
                    .cancellable(id: CancelID.plan, cancelInFlight: true)

            case .feedLoaded:
                return .none
            }
        }
    }
}

extension SeriesUpdateItem {
    /// One episode in the feed: the series' number and «(2 сезон)5 серия».
    var releaseKey: String { HomeFeature.NewEpisode.releaseKey(id: seriesId.id ?? seriesId, place: HomeFeature.NewEpisode.place(of: self)) }
}

extension HomeFeature.NewEpisode {
    var releaseKey: String { Self.releaseKey(id: id, place: place) }

    static func releaseKey(id: String, place: String) -> String { "\(id)|\(place)" }

    /// «5 сезон, 8 серия».
    static func place(of item: SeriesUpdateItem) -> String {
        [item.season.trimmingCharacters(in: CharacterSet(charactersIn: "() ")), item.releasedEpisode.trimmingCharacters(in: .whitespacesAndNewlines)]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
