import ComposableArchitecture
import Defaults
import SwiftUI

extension Defaults.Keys {
    /// «Новые серии»: only the series you watch (followed on the site or in «Досмотреть»).
    static let seriesUpdatesOnlyMine = Key<Bool>("series_updates_only_mine", default: false)
}

/// «Новые серии»: the site's feed, day by day.
@Reducer
struct SeriesUpdatesFeature {
    @ObservableState
    struct State: Equatable {
        var seriesUpdates: DataState<[SeriesUpdateGroup]> = .idle
        var onlyMine = Defaults[.seriesUpdatesOnlyMine]
        /// The series in «Досмотреть» (by their number on the site), for «Мои».
        var watchingIds: Set<String> = []

        func isMine(_ item: SeriesUpdateItem) -> Bool {
            item.tracked || item.seriesId.id.map(watchingIds.contains) == true
        }

        /// The days as shown: with «Мои», only your series, and days left empty dropped.
        func visibleGroups(_ groups: [SeriesUpdateGroup]) -> [SeriesUpdateGroup] {
            guard onlyMine else { return groups }
            return groups.compactMap { group in
                let mine = group.releasedEpisodes.filter(isMine)
                return mine.isEmpty ? nil : SeriesUpdateGroup(date: group.date, releasedEpisodes: mine, id: group.id)
            }
        }
    }

    enum Action {
        case onAppear
        case reload
        case seriesUpdatesLoaded(Result<[SeriesUpdateGroup], any Error>)
        case onlyMineChanged(Bool)
    }

    private enum CancelID { case load }

    @Dependency(\.getSeriesUpdatesUseCase) private var getSeriesUpdatesUseCase

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                // What's there stays while it's asked for again.
                return state.seriesUpdates.data == nil ? .send(.reload) : load()

            case .reload:
                state.seriesUpdates = .loading

                return load()

            case let .onlyMineChanged(onlyMine):
                state.onlyMine = onlyMine
                Defaults[.seriesUpdatesOnlyMine] = onlyMine

                return .none

            case let .seriesUpdatesLoaded(.success(seriesUpdates)):
                state.seriesUpdates = .data(seriesUpdates)

                return .none

            case let .seriesUpdatesLoaded(.failure(error)):
                if state.seriesUpdates.data == nil { state.seriesUpdates = .error(error) }

                return .none
            }
        }
    }

    private func load() -> Effect<Action> {
        .run { send in
            let result = await Result { try await getSeriesUpdatesUseCase() }

            await send(.seriesUpdatesLoaded(result), animation: .easeInOut)
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }
}
