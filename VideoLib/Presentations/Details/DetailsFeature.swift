import ComposableArchitecture
import Defaults
import SwiftUI

@Reducer
struct DetailsFeature {
    @Reducer
    enum Destination {
        case bookmarks(BookmarksSheetFeature)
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
        /// From Rutube (see RutubeTrailers); its stream once «Трейлер» is pressed.
        var trailer: RutubeTrailers.Trailer?
        /// The trailer is being looked for: its button keeps its place (dimmed), so the row doesn't shift when it's found.
        var trailerSearching = false
        var trailerStream: URL?
        /// The trailer's stream for the banner (the setting on and a trailer found).
        var bannerTrailer: URL?

        /// Start playing as soon as the page and its stream are in («Смотреть» on Home's banner).
        var autoWatch: Bool

        /// The voice-over, season and episode chosen on the page itself, with the stream already fetched, so
        /// «Смотреть» and an episode's tile start playback in one press.
        var selection: MovieSelectionFeature.State?

        /// In any of your bookmark folders (signed in): «В закладках» on the button. nil until it's known.
        var isBookmarked: Bool?

        @Presents var alert: AlertState<Action.Alert>?
        @Presents var destination: Destination.State?

        init(movie: MovieSimple, autoWatch: Bool = false) {
            id = movie.movieId
            title = movie.name
            poster = movie.poster
            self.autoWatch = autoWatch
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
        case trailerLoaded(RutubeTrailers.Trailer?)
        case trailerTapped
        case trailerStreamLoaded(Result<URL, any Error>)
        case bannerTrailerLoaded(URL?)
        case rate(Int)
        case rated(Result<(Float?, String?)?, any Error>)
        case bookmarkStateLoaded(Result<[Bookmark], any Error>)
        case bookmarksTapped
        case watchTapped
        case downloadTapped
        case push(Destinations)
        case delegate(Delegate)
        case alert(PresentationAction<Alert>)
        case destination(PresentationAction<Destination.Action>)

        enum Alert: Equatable {}

        enum Delegate {
            case push(Destinations)
        }
    }

    private enum CancelID { case load, rate, trailer, bookmarks, bannerTrailer }

    @Dependency(\.getMovieDetailsUseCase) private var getMovieDetailsUseCase
    @Dependency(\.getMovieBookmarksUseCase) private var getMovieBookmarksUseCase
    @Dependency(\.rateUseCase) private var rateUseCase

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
                state.trailerSearching = false

                return .run { [id = state.id] send in
                    let result = await Result { try await getMovieDetailsUseCase(movieId: id) }

                    await send(.detailsLoaded(result), awaitingAnimation: .smooth(duration: 0.55))

                    guard case let .success(details) = result else { return }

                    let names = [details.nameRussian] + (details.nameOriginal.map { [$0] } ?? [])
                    let trailer = await RutubeTrailers.find(names: names, year: details.displayYear, series: details.series != nil)
                    await send(.trailerLoaded(trailer), animation: .smooth(duration: 0.4))
                }
                .cancellable(id: CancelID.load, cancelInFlight: true)

            case let .detailsLoaded(.success(details)):
                state.details = .data(details)
                state.siteRevision = SiteRevision.current
                state.trailerSearching = state.trailer == nil

                let bookmarks = loadBookmarkState(state)

                guard details.available, details.voiceActing?.isEmpty == false else {
                    state.autoWatch = false
                    return bookmarks
                }

                // It starts from this very page rather than fetching it again.
                state.selection = MovieSelectionFeature.State(id: state.movieId, isEmbedded: true, details: details)

                return .merge(.send(.selection(.onAppear)), bookmarks)

            case let .bookmarkStateLoaded(.success(bookmarks)):
                state.isBookmarked = bookmarks.contains { $0.isChecked == true }

                return .none

            case .bookmarkStateLoaded(.failure):
                // Only the label depends on it: it stays «В закладки».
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
                // A reload's search that finds nothing (Rutube down for a moment) keeps the trailer already found.
                state.trailer = trailer ?? state.trailer
                state.trailerSearching = false

                guard let found = state.trailer, state.bannerTrailer == nil, Defaults[.bannerTrailers] else { return .none }

                return .run { send in
                    await send(.bannerTrailerLoaded(try? await RutubeTrailers.streamURL(id: found.id)))
                }
                .cancellable(id: CancelID.bannerTrailer, cancelInFlight: true)

            case let .bannerTrailerLoaded(url):
                state.bannerTrailer = url

                return .none

            case .trailerTapped:
                guard let trailer = state.trailer else { return .none }
                // The banner's stream is the same trailer: no second request.
                if let stream = state.bannerTrailer {
                    state.trailerStream = stream
                    return .none
                }

                return .run { send in
                    let result = await Result { try await RutubeTrailers.streamURL(id: trailer.id) }

                    await send(.trailerStreamLoaded(result))
                }
                .cancellable(id: CancelID.trailer, cancelInFlight: true)

            case let .trailerStreamLoaded(.success(url)):
                state.trailerStream = url

                return .none

            case let .trailerStreamLoaded(.failure(error)):
                state.alert = .error(error)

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

            case .bookmarksTapped:
                state.destination = .bookmarks(BookmarksSheetFeature.State(id: state.id))

                return .none

            case .watchTapped:
                state.destination = .watch(MovieSelectionFeature.State(id: state.movieId))

                return .none

            case .downloadTapped:
                state.destination = .download(MovieSelectionFeature.State(id: state.movieId))

                return .none

            case let .destination(.presented(.bookmarks(.bookmarksLoaded(.success(bookmarks))))):
                state.isBookmarked = bookmarks.contains { $0.isChecked == true }

                return .none

            case .destination(.presented(.bookmarks(.toggled(_, _, .success(true))))):
                // The sheet has already counted it in (its reducer runs first).
                if let bookmarks = state.destination?.bookmarks?.bookmarks.data {
                    state.isBookmarked = bookmarks.contains { $0.isChecked == true }
                }

                return .none

            case .destination(.presented(.bookmarks(.delegate(.createBookmark)))):
                state.destination = .createBookmark(CreateBookmarkFeature.State())

                return .none

            case .destination(.dismiss):
                if case .createBookmark = state.destination {
                    state.destination = .bookmarks(BookmarksSheetFeature.State(id: state.id))
                }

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
    }

    /// Whether it's bookmarked: the folders come with the page, asked for once it's in (and again after a change).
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
