import ComposableArchitecture
import SwiftUI

/// «Каталог» in the sidebar: a page for each kind of title, kept while the app runs, and the site's genres and
/// «лучшие» for all of them (one request).
@Reducer
struct CatalogFeature {
    @ObservableState
    struct State: Equatable {
        var pages = IdentifiedArray(uniqueElements: CatalogSection.allCases.map(CatalogPageFeature.State.init))
        var types: DataState<[MovieType]> = .idle

        /// The genres and «лучшие» of a section; nil until they're in, or when the site gives none.
        func type(for section: CatalogSection) -> MovieType? {
            types.data?.first { $0.typeId.pathParts.first == section.path }
        }
    }

    enum Action {
        case onAppear
        case typesLoaded(Result<[MovieType], any Error>)
        case pages(IdentifiedActionOf<CatalogPageFeature>)
    }

    private enum CancelID { case types }

    @Dependency(\.searchRepository) private var searchRepository

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .onAppear:
                // A failure is asked again on the next visit or ⌘R: the titles themselves show without the genres.
                guard state.types.needsLoad else { return .none }

                return loadTypes(&state)

            case let .typesLoaded(.success(types)):
                state.types = .data(types)

                return .none

            case let .typesLoaded(.failure(error)):
                state.types = .error(error)

                return .none

            case .pages(.element(_, .list(.reload))):
                return state.types.needsLoad ? loadTypes(&state) : .none

            case .pages:
                return .none
            }
        }
        .forEach(\.pages, action: \.pages) { CatalogPageFeature() }
    }

    private func loadTypes(_ state: inout State) -> Effect<Action> {
        state.types = .loading

        return .run { send in
            let result = await Result { try await searchRepository.categories() }

            await send(.typesLoaded(result), animation: .easeInOut)
        }
        .cancellable(id: CancelID.types, cancelInFlight: true)
    }
}

/// One section's titles.
@Reducer
struct CatalogPageFeature {
    @ObservableState
    struct State: Equatable, Identifiable {
        let id: CatalogSection
        var list: ListFeature.State

        init(_ section: CatalogSection) {
            id = section
            list = ListFeature.State(source: .genre(MovieGenre(name: section.title, genreId: section.path)))
        }
    }

    enum Action {
        case list(ListFeature.Action)
    }

    var body: some ReducerOf<Self> {
        Scope(state: \.list, action: \.list) { ListFeature() }
    }
}
