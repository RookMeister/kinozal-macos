import ComposableArchitecture
import Defaults
import SwiftUI

extension Defaults.Keys {
    /// «Новые серии»: only the series you watch (followed on the site or in «Досмотреть»).
    static let seriesUpdatesOnlyMine = Key<Bool>("series_updates_only_mine", default: false)
}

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
        case reload
        case seriesUpdatesLoaded(Result<[SeriesUpdateGroup], any Error>)
        case watchingLoaded(Set<String>)
        case onlyMineChanged(Bool)
        case movieTapped(MovieSimple)
        case delegate(Delegate)

        enum Delegate {
            case openMovie(MovieSimple)
        }
    }

    private enum CancelID { case load }

    @Dependency(\.getSeriesUpdatesUseCase) private var getSeriesUpdatesUseCase
    @Dependency(\.getWatchingLaterMoviesUseCase) private var getWatchingLaterMoviesUseCase
    @Dependency(\.dismiss) private var dismiss

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .reload:
                state.seriesUpdates = .loading

                return .run { send in
                    async let watching: Set<String>? = Defaults[.isLoggedIn]
                        ? (try? await getWatchingLaterMoviesUseCase()).map { Set($0.compactMap(\.watchLaterId.id)) }
                        : nil
                    let result = await Result { try await getSeriesUpdatesUseCase() }

                    if let ids = await watching { await send(.watchingLoaded(ids)) }
                    await send(.seriesUpdatesLoaded(result), animation: .easeInOut)
                }
                .cancellable(id: CancelID.load, cancelInFlight: true)

            case let .watchingLoaded(ids):
                state.watchingIds = ids

                return .none

            case let .onlyMineChanged(onlyMine):
                state.onlyMine = onlyMine
                Defaults[.seriesUpdatesOnlyMine] = onlyMine

                return .none

            case let .seriesUpdatesLoaded(.success(seriesUpdates)):
                state.seriesUpdates = .data(seriesUpdates)

                return .none

            case let .seriesUpdatesLoaded(.failure(error)):
                state.seriesUpdates = .error(error)

                return .none

            case let .movieTapped(movie):
                return .run { send in
                    await send(.delegate(.openMovie(movie)))
                    await dismiss()
                }

            case .delegate:
                return .none
            }
        }
    }
}
