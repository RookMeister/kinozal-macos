import Alamofire
import Defaults
import Foundation

final class CustomInterceptor: RequestInterceptor {
    /// Until the user enters the site's address, a request to the built-in placeholder fails at once (with «Укажите
    /// адрес сайта…») instead of going out.
    /// The rest wait for their turn (see `SitePace`).
    func adapt(_ urlRequest: URLRequest, for session: Session, completion: @escaping @Sendable (Result<URLRequest, any Error>) -> Void) {
        let wait = SitePace.turn()
        guard wait > 0 else { return check(urlRequest, completion) }
        session.rootQueue.asyncAfter(deadline: .now() + wait) { [self] in check(urlRequest, completion) }
    }

    private func check(_ urlRequest: URLRequest, _ completion: (Result<URLRequest, any Error>) -> Void) {
        if SiteAddress.isPlaceholder(host: urlRequest.url?.host()) {
            completion(.failure(VideoLibError.siteNotConfigured))
        } else if let closed = SiteAccess.refusal(to: urlRequest.url) {
            completion(.failure(closed))
        } else {
            completion(.success(urlRequest))
        }
    }

    func retry(_ request: Request, for _: Session, dueTo error: any Error, completion: @escaping (RetryResult) -> Void) {
        if request.retryCount < 1, request.response?.statusCode == 403, VideoLibError.closed(error) == nil {
            Defaults[.useHeaders].toggle()

            completion(.retry)
        } else {
            completion(.doNotRetry)
        }
    }
}
