import Alamofire
import Dependencies
import Foundation

private enum SessionKey: DependencyKey {
    static let liveValue = Session(
        configuration: configuration,
        rootQueue: .init(label: "com.kinozal.rootQueue", qos: .userInitiated),
        interceptor: Interceptor(interceptors: [CustomInterceptor(), OfflineRetrier()]),
        redirectHandler: .modify { task, request, _ in
            var newRequest = task.originalRequest ?? task.currentRequest ?? request
            newRequest.url = request.url

            return newRequest
        }
    )

    private static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.af.default
        configuration.httpMaximumConnectionsPerHost = SitePace.connections
        return configuration
    }
}

extension DependencyValues {
    var session: Session {
        get { self[SessionKey.self] }
        set { self[SessionKey.self] = newValue }
    }
}
