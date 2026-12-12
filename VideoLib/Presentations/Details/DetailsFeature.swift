import ComposableArchitecture
import Defaults
import SwiftUI

@Reducer
struct DetailsFeature {
    @Reducer
    enum Destination {
        case createBookmark(CreateBookmarkFeature)
        case watch(MovieSelectionFeature)
        case download(MovieSelectionFeature)
    }

    @ObservableState
    struct State: Equatable {
        let id: String
        let title: String?
        /// The card's poster: the page shows it at once, before the title's own page is in.
        let poster: String?

        var details: DataState<MovieDetailed> = .idle
        /// КиноЗал: SiteRevision when the page came in: shown again after the app changed something on the site, it
        /// asks again for what the site keeps (the bookmarks, the tick, the places).
        var siteRevision = 0
        /// The site's trailer: a YouTube video's id.
        var trailer: String?
        /// The trailer is being looked for: its button keeps its place (dimmed), so the row doesn't shift when it's found.
        var trailerSearching = false

        /// Start playing as soon as the page and its stream are in («Смотреть» on Home's banner).
        var autoWatch: Bool

        /// The voice-over, season and episode chosen on the page itself, with the stream already fetched, so
        /// «Смотреть» and an episode's tile start playback in one press.
        var selection: MovieSelectionFeature.State?

        /// Your bookmark folders (signed in), the ones it's in ticked; nil until they're in.
        var bookmarks: [Bookmark]?
        /// They have answered (or failed, or there's no account).
        var bookmarksReady = false
        /// In any of them: «В закладках» on the button.
        var isBookmarked: Bool { bookmarks?.contains { $0.isChecked == true } == true }

        /// The reviews at the bottom of the page (asked for with it).
        var comments: CommentsFeature.State?

        @Presents var alert: AlertState<Action.Alert>?
        @Presents var destination: Destination.State?

        init(movie: MovieSimple, autoWatch: Bool = false) {
            id = movie.movieId
            title = movie.name
            poster = movie.poster
            self.autoWatch = autoWatch
        }

        /// Everything the banner's buttons say is known: what «Смотреть» starts, the trailer, the folders.
        var actionsReady: Bool {
            details.data != nil && !trailerSearching && bookmarksReady && (selection?.isSettled ?? true)
        }

        var movieId: String {
            details.data?.movieId ?? id
        }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case reload
        case detailsLoaded(Result<MovieDetailed, any Error>)
        case selection(MovieSelectionFeature.Action)
        case autoWatchHandled
        case trailerLoaded(String?)
        case rate(Int)
        case rated(Result<(Float?, String?)?, any Error>)
        case bookmarkStateLoaded(Result<[Bookmark], any Error>)
        /// A folder in «В закладки»: puts the title in it or takes it out.
        case bookmarkToggled(Bookmark)
        case bookmarkSaved(Bookmark, isAdded: Bool, Result<Bool, any Error>)
        case newFolderTapped
        case comments(CommentsFeature.Action)
        case watchTapped
        case downloadTapped
        /// «Напомнить о выходе», on and off.
        case reminderTapped
        case push(Destinations)
        case delegate(Delegate)
        case alert(PresentationAction<Alert>)
        case destination(PresentationAction<Destination.Action>)

        enum Alert: Equatable {}

        enum Delegate {
            case push(Destinations)
        }
    }

    private enum CancelID { case load, trailer, rate, bookmarks }

    @Dependency(\.getMovieDetailsUseCase) private var getMovieDetailsUseCase
    @Dependency(\.getMovieBookmarksUseCase) private var getMovieBookmarksUseCase
    @Dependency(\.addToBookmarksUseCase) private var addToBookmarksUseCase
    @Dependency(\.removeFromBookmarksUseCase) private var removeFromBookmarksUseCase
    @Dependency(\.getMovieTrailerIdUseCase) private var getMovieTrailerIdUseCase
    @Dependency(\.rateUseCase) private var rateUseCase
    @Dependency(\.date.now) private var now

    var body: some ReducerOf<Self> {
        BindingReducer()

        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .onAppear:
                guard state.details.needsLoad else {
                    guard state.details.data != nil, state.siteRevision != SiteRevision.current else { return .none }
                    state.siteRevision = SiteRevision.current
                    return .merge(loadBookmarkState(state), .send(.selection(.refreshSite)))
                }

                return .send(.reload)

            case .reload:
                state.details = .loading
                state.selection = nil
                state.trailerSearching = true
                state.bookmarksReady = !Defaults[.isLoggedIn]

                // The page, the trailer and the folders at once: the banner's buttons come together.
                return .merge(
                    .run { [id = state.id] send in
                        let result = await Result { try await getMovieDetailsUseCase(movieId: id) }

                        await send(.detailsLoaded(result), awaitingAnimation: .smooth(duration: 0.55))
                    }
                    .cancellable(id: CancelID.load, cancelInFlight: true),
                    .run { [number = state.id.id] send in
                        let trailer: String? = if let number { try? await getMovieTrailerIdUseCase(id: number) } else { nil }

                        await send(.trailerLoaded(trailer), animation: .smooth(duration: 0.4))
                    }
                    .cancellable(id: CancelID.trailer, cancelInFlight: true),
                    loadBookmarkState(state)
                )

            case let .detailsLoaded(.success(details)):
                state.details = .data(details)
                state.siteRevision = SiteRevision.current
                state.comments = CommentsFeature.State(details: details)

                guard details.available, details.voiceActing?.isEmpty == false else {
                    state.autoWatch = false
                    return .none
                }

                // It starts from this very page rather than fetching it again.
                state.selection = MovieSelectionFeature.State(id: state.movieId, isEmbedded: true, details: details)

                return .send(.selection(.onAppear))

            case let .bookmarkStateLoaded(.success(bookmarks)):
                state.bookmarks = bookmarks
                state.bookmarksReady = true

                return .none

            case .bookmarkStateLoaded(.failure):
                state.bookmarksReady = true

                return .none

            case .autoWatchHandled:
                state.autoWatch = false

                return .none

            case .selection:
                return .none

            case let .detailsLoaded(.failure(error)):
                state.details = .error(error)

                return .none

            case let .trailerLoaded(trailer):
                // A reload that finds none (the site didn't answer) keeps the one already there.
                state.trailer = trailer ?? state.trailer
                state.trailerSearching = false

                return .none

            case let .rate(rating):
                guard let id = state.id.id else { return .none }

                return .run { send in
                    let result = await Result { try await rateUseCase(id: id, rating: rating) }

                    await send(.rated(result), animation: .easeInOut)
                }
                .cancellable(id: CancelID.rate, cancelInFlight: true)

            case let .rated(.success(rating)):
                guard let rating, case var .data(details) = state.details else {
                    state.alert = .error()

                    return .none
                }

                details.rate(rating.0, rating.1)
                state.details = .data(details)

                return .none

            case let .rated(.failure(error)):
                state.alert = .error(error)

                return .none

            case let .bookmarkToggled(bookmark):
                guard let movieId = state.movieId.id ?? state.id.id else { return .none }
                let isChecked = bookmark.isChecked ?? false

                return .run { send in
                    let result = await Result {
                        if isChecked {
                            try await removeFromBookmarksUseCase(movies: [movieId], bookmarkUserCategory: bookmark.bookmarkId)
                        } else {
                            try await addToBookmarksUseCase(movieId: movieId, bookmarkUserCategory: bookmark.bookmarkId)
                        }
                    }

                    await send(.bookmarkSaved(bookmark, isAdded: !isChecked, result), animation: .smooth(duration: 0.3))
                }

            case let .bookmarkSaved(bookmark, isAdded, .success(success)):
                guard success, let index = state.bookmarks?.firstIndex(where: { $0.bookmarkId == bookmark.bookmarkId }) else { return .none }
                if isAdded { state.bookmarks?[index] += 1 } else { state.bookmarks?[index] -= 1 }

                return .none

            case let .bookmarkSaved(_, _, .failure(error)):
                state.alert = .error(error)

                return .none

            case .newFolderTapped:
                state.destination = .createBookmark(CreateBookmarkFeature.State())

                return .none

            // A folder made from a title's page is for that title.
            case let .destination(.presented(.createBookmark(.created(.success(created))))):
                let folder = Bookmark(bookmarkId: created.bookmarkId, name: created.name, count: 0, isChecked: false)
                state.bookmarks = (state.bookmarks ?? []) + [folder]

                return .send(.bookmarkToggled(folder))

            case let .comments(.delegate(.push(route))):
                return .send(.delegate(.push(route)))

            case .comments:
                return .none

            case .watchTapped:
                state.destination = .watch(MovieSelectionFeature.State(id: state.movieId))

                return .none

            case .reminderTapped:
                guard let details = state.details.data else { return .none }
                if Defaults[.releaseReminders].contains(where: { $0.id == state.id }) {
                    Defaults[.releaseReminders].removeAll { [id = state.id] in $0.id == id }
                    return .none
                }
                Defaults[.releaseReminders].append(ReleaseReminder(details, movieId: state.id, now: now))

                return .run { _ in await ReleaseNotifier.isAllowed() }

            case .downloadTapped:
                state.destination = .download(MovieSelectionFeature.State(id: state.movieId))

                return .none

            case let .push(route):
                return .send(.delegate(.push(route)))

            case .alert, .destination, .delegate:
                return .none
            }
        }
        .ifLet(\.$alert, action: \.alert)
        .ifLet(\.$destination, action: \.destination)
        .ifLet(\.selection, action: \.selection) {
            MovieSelectionFeature()
        }
        .ifLet(\.comments, action: \.comments) {
            CommentsFeature()
        }
    }

    /// Your folders and whether it's in them, asked for once the page is in (and again after a change).
    private func loadBookmarkState(_ state: State) -> Effect<Action> {
        guard Defaults[.isLoggedIn] else { return .none }

        return .run { [id = state.id] send in
            let result = await Result { try await getMovieBookmarksUseCase(movieId: id) }

            await send(.bookmarkStateLoaded(result), animation: .smooth(duration: 0.3))
        }
        .cancellable(id: CancelID.bookmarks, cancelInFlight: true)
    }
}

extension DetailsFeature.Destination.State: Equatable {}
