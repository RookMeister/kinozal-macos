import ComposableArchitecture

/// The name of a bookmarks folder: a new one's, or a new one for `folder`.
@Reducer
struct FolderNameFeature {
    @ObservableState
    struct State: Equatable {
        let folder: Bookmark?
        var name: String
        var status: EmptyState = .data

        init(renaming folder: Bookmark? = nil) {
            self.folder = folder
            name = folder?.name ?? ""
        }

        var canSubmit: Bool {
            !name.trim().isEmpty && name.trim() != folder?.name
        }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case submit
        /// Stops the request, or goes back to the field after an error.
        case back
        case saved(Result<Bookmark, any Error>)
    }

    private enum CancelID { case request }

    @Dependency(\.accountRepository) private var accountRepository
    @Dependency(\.dismiss) private var dismiss

    var body: some ReducerOf<Self> {
        BindingReducer()

        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .submit:
                guard state.canSubmit else { return .none }

                state.status = .loading

                return .run { [folder = state.folder, name = state.name.trim()] send in
                    let result = await Result {
                        guard let folder else { return try await accountRepository.createBookmarksCategory(name: name) }
                        guard try await accountRepository.changeBookmarksCategoryName(id: folder.bookmarkId, newName: name) else { throw VideoLibError.unknown }
                        return folder
                    }

                    await send(.saved(result), animation: .easeInOut)
                }
                .cancellable(id: CancelID.request)

            case .back:
                state.status = .data

                return .cancel(id: CancelID.request)

            case .saved(.success):
                return .run { _ in await dismiss() }

            case let .saved(.failure(error)):
                state.status = .error(error)

                return .none
            }
        }
    }
}
