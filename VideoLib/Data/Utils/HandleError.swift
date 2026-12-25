import Alamofire
import AVFoundation
import Defaults
import Dependencies
import Foundation
import SwiftSoup

func handleError(_ error: Error) -> Error {
    @Dependency(\.appRouter) var appRouter

    if error is CancellationError || error.asAFError?.isExplicitlyCancelledError == true {
        return CancellationError()
    } else if let closed = VideoLibError.closed(error) {
        // Signing in is no way out of it.
        return closed
    } else if let notConfigured = error.asAFError?.underlyingError as? VideoLibError, case .siteNotConfigured = notConfigured {
        return notConfigured
    } else if let refusal = error.asAFError?.underlyingError as? SiteRefusal {
        return refusal
    } else if let avError = error as? AVError {
        logError(avError)

        return avError
    } else if let afError = error.asAFError {
        if afError.responseCode != nil || afError.isSessionTaskError {
            // Refused: 403, or, before signing in, the site turning away what it serves only to accounts (405 to
            // its page requests, 401). «Войти» is the way on, not «Повторить».
            if let code = afError.responseCode, code == 403 || (!Defaults[.isLoggedIn] && [401, 405].contains(code)) {
                appRouter.present(.signIn)

                return VideoLibError.loginRequired(Defaults[.mirror])
            }

            return afError
        }

        logError(afError)

        return afError
    } else if let videolibError = error as? VideoLibError {
        if case .mirrorBanned = videolibError {
            return videolibError
        } else if case .loginRequired = videolibError {
            appRouter.present(.signIn)

            return videolibError
        } else if case .site = videolibError {
            return videolibError
        } else if case .siteNotConfigured = videolibError {
            return videolibError
        }

        logError(videolibError)

        return videolibError
    } else if let exception = error as? Exception, case let .Error(type, message) = exception {
        let videolibError = VideoLibError.swiftsoup("\(type)", message)

        logError(videolibError)

        return videolibError
    }

    return error
}

/// Unexpected errors go to the Xcode console in debug builds; release builds keep them on this Mac only.
private func logError(_ error: Error) {
    #if DEBUG
        print(error)
    #endif
}
