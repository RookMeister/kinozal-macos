import ComposableArchitecture
import Foundation

enum AppRoute: Equatable, Sendable {
    case signIn
    /// «Выйти» in Settings: the main window asks to confirm.
    case signOut
    case premium
    /// A title's page, from a notification.
    case title(MovieSimple)
    /// «История», from a notification.
    case history
}

struct AppRouter: Sendable {
    var present: @Sendable (AppRoute) -> Void
    var routes: @Sendable () -> AsyncStream<AppRoute>
}

extension AppRouter: DependencyKey {
    static let liveValue: Self = {
        let (stream, continuation) = AsyncStream.makeStream(of: AppRoute.self)

        return Self(
            present: { continuation.yield($0) },
            routes: { stream }
        )
    }()

    static let testValue = Self(
        present: unimplemented("AppRouter.present"),
        routes: unimplemented("AppRouter.routes", placeholder: .finished)
    )
}

extension DependencyValues {
    var appRouter: AppRouter {
        get { self[AppRouter.self] }
        set { self[AppRouter.self] = newValue }
    }
}
