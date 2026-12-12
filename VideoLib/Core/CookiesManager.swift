import Defaults
import Dependencies
import Foundation

@Observable
@MainActor
class CookiesManager {
    @ObservationIgnored static let shared = CookiesManager()

    @ObservationIgnored private var observation: Task<Void, Never>?

    @ObservationIgnored @Dependency(\.notificationCenter) private var notificationCenter

    init() {
        observe()
    }

    private func observe() {
        observation = Task { [notificationCenter] in
            for await _ in notificationCenter.notifications(named: .NSHTTPCookieManagerCookiesChanged, object: HTTPCookieStorage.shared) {
                guard let cookies = HTTPCookieStorage.shared.cookies(for: Defaults[.mirror]) else { continue }

                if cookies.contains(where: { $0.name == "dle_user_id" }),
                   cookies.contains(where: { $0.name == "dle_password" })
                {
                    Defaults[.isLoggedIn] = true
                } else {
                    Defaults[.isLoggedIn] = false
                    Defaults[.isUserPremium] = nil
                }
            }
        }
    }

    func setMirror(_ mirror: URL) {
        observation?.cancel()

        defer { observe() }

        if Defaults[.isLoggedIn],
           let cookies = HTTPCookieStorage.shared.cookies(for: Defaults[.mirror]),
           !cookies.isEmpty,
           let host = mirror.host(),
           !host.isEmpty
        {
            let newDomain = ".\(host)"

            let newCookies: [HTTPCookie] = cookies.compactMap { cookie in
                guard var properties = cookie.properties else { return nil }

                properties[.domain] = newDomain

                return HTTPCookie(properties: properties)
            }

            cookies.forEach(HTTPCookieStorage.shared.deleteCookie)
            newCookies.forEach(HTTPCookieStorage.shared.setCookie)
        }

        Defaults[.mirror] = mirror
    }
}
