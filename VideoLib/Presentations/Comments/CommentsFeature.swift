import ComposableArchitecture
import SwiftUI

@Reducer
struct CommentsFeature {
    @ObservableState
    struct State: Equatable {
        let id: String
        /// How many the site counts (all the answers too).
        let count: Int

        var comments: DataState<[Comment]> = .idle
        var paginationState: DataPaginationState = .idle

        var comment: Comment?
        var isCommentPresented = false
        var likes: [String: Likes] = [:]

        @Presents var alert: AlertState<Action.Alert>?

        fileprivate var page = 1
        /// How many are on the page: the site's own pages are of its size, «Показать ещё» adds this many.
        static let step = 10
        fileprivate var shownCount = step
        /// The site has no more.
        fileprivate var isComplete = false

        var shown: ArraySlice<Comment> { (comments.data ?? []).prefix(shownCount) }
        var hasMore: Bool { comments.data.map { !$0.isEmpty && ($0.count > shownCount || !isComplete) } ?? false }
        fileprivate var needsPage: Bool { !isComplete && (comments.data?.count ?? 0) < shownCount }

        init(details: MovieDetailed) {
            id = details.movieId
            count = details.commentsCount
        }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case reload
        case showMoreTapped
        case commentsLoaded(isInitial: Bool, Result<[Comment], any Error>)
        case linkedCommentTapped(movieId: String, commentId: String)
        case linkedCommentLoaded(Result<Comment, any Error>)
        case likeTapped(Comment)
        case likeToggled(Comment, Result<(Int, Bool), any Error>)
        case likesHovered(Comment)
        case likesLoaded(commentId: String, Result<[Like], any Error>)
        case movieLinkTapped(MovieSimple)
        case signInRequired
        case alert(PresentationAction<Alert>)

        case delegate(Delegate)

        enum Alert: Equatable {}

        enum Delegate {
            case push(Destinations)
        }
    }

    private enum CancelID: Hashable {
        case load
        case likes(String)
    }

    @Dependency(\.getCommentsPageUseCase) private var getCommentsPageUseCase
    @Dependency(\.getCommentUseCase) private var getCommentUseCase
    @Dependency(\.toggleLikeCommentUseCase) private var toggleLikeCommentUseCase
    @Dependency(\.getLikesUseCase) private var getLikesUseCase
    @Dependency(\.appRouter) private var appRouter

    var body: some ReducerOf<Self> {
        BindingReducer()

        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .onAppear:
                guard state.comments.needsLoad else { return .none }

                return .send(.reload)

            case .reload:
                state.paginationState = .idle
                state.comments = .loading
                state.page = 1
                state.shownCount = State.step
                state.isComplete = false

                guard let movieId = state.id.id else {
                    state.comments = .error(VideoLibError.unknown)

                    return .cancel(id: CancelID.load)
                }

                return load(movieId: movieId, page: state.page, isInitial: true)

            case .showMoreTapped:
                guard state.paginationState != .loading else { return .none }

                // From what's on the page now: pressed again after a failure, it's the same ten.
                state.shownCount = state.shown.count + State.step

                return loadMissing(&state)

            case let .commentsLoaded(isInitial, .success(comments)):
                state.page += 1
                state.paginationState = .idle
                // Past the last page the site sends nothing, or the same ones again.
                let known = isInitial ? [] : Set((state.comments.data ?? []).map(\.commentId))
                let new = comments.filter { !known.contains($0.commentId) }
                state.isComplete = new.isEmpty
                state.comments = .data((isInitial ? [] : state.comments.data ?? []) + new)

                return loadMissing(&state)

            case let .commentsLoaded(isInitial, .failure(error)):
                state.paginationState = .idle
                if isInitial { state.comments = .error(error) } else { state.alert = .error(error) }

                return .none

            case let .linkedCommentTapped(movieId, commentId):
                state.comment = nil
                state.isCommentPresented = true

                guard let movieId = movieId.id else {
                    state.isCommentPresented = false
                    state.alert = .error()

                    return .none
                }

                return .run { send in
                    let result = await Result { try await getCommentUseCase(movieId: movieId, commentId: commentId) }

                    await send(.linkedCommentLoaded(result), animation: .easeInOut)
                }

            case let .linkedCommentLoaded(.success(comment)):
                state.comment = comment

                return .none

            case let .linkedCommentLoaded(.failure(error)):
                state.isCommentPresented = false
                state.alert = .error(error)

                return .none

            case let .likeTapped(comment):
                return .run { send in
                    let result = await Result { try await toggleLikeCommentUseCase(id: comment.commentId) }

                    await send(.likeToggled(comment, result), animation: .easeInOut)
                }

            case let .likeToggled(comment, .success((count, isLiked))):
                if var comments = state.comments.data {
                    for index in comments.indices {
                        comments[index].like(count, isLiked, comment)
                    }

                    state.comments = .data(comments)
                }

                state.comment?.like(count, isLiked, comment)

                return .none

            case let .likeToggled(_, .failure(error)):
                state.alert = .error(error)

                return .none

            case let .likesHovered(comment):
                guard comment.likesCount > 0 else {
                    state.likes[comment.commentId] = nil

                    return .none
                }

                if let likes = state.likes[comment.commentId], likes.likes.isEmpty || likes.likes.count == comment.likesCount {
                    return .none
                }

                state.likes[comment.commentId] = .init()

                return .run { send in
                    let result = await Result { try await getLikesUseCase(id: comment.commentId) }

                    await send(.likesLoaded(commentId: comment.commentId, result))
                }
                .cancellable(id: CancelID.likes(comment.commentId), cancelInFlight: true)

            case let .likesLoaded(commentId, result):
                guard state.likes[commentId] != nil else { return .none }

                switch result {
                case let .success(likes) where !likes.isEmpty:
                    state.likes[commentId] = .init(likes: likes)
                case .success:
                    state.likes[commentId] = nil
                    state.alert = .error()
                case let .failure(error):
                    state.likes[commentId] = nil
                    state.alert = .error(error)
                }

                return .none

            case let .movieLinkTapped(movie):
                return .send(.delegate(.push(.details(movie))))

            case .signInRequired:
                return .run { _ in appRouter.present(.signIn) }

            case .alert, .delegate:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
    }

    /// The site's next page while there are fewer than should be shown.
    private func loadMissing(_ state: inout State) -> Effect<Action> {
        guard state.needsPage, let movieId = state.id.id else { return .none }
        state.paginationState = .loading

        return load(movieId: movieId, page: state.page, isInitial: false)
    }

    private func load(movieId: String, page: Int, isInitial: Bool) -> Effect<Action> {
        .run { send in
            let result = await Result { try await getCommentsPageUseCase(movieId: movieId, page: page) }

            // Not animated: they come while the page is being scrolled, and it would run through the whole list.
            await send(.commentsLoaded(isInitial: isInitial, result))
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }
}
