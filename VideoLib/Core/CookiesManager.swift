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
                guard HTTPCookieStorage.shared.cookies(for: Defaults[.mirror]) != nil else { continue }

                if Self.hasAccountCookies(for: Defaults[.mirror]) {
                    if !Defaults[.isLoggedIn] {
                        // Closed before it's signed in: the site's sections don't show for a moment before the check.
                        Defaults[.premiumPaidUntil] = nil
                        Defaults[.premiumGate] = .unchecked
                    }
                    Defaults[.isLoggedIn] = true
                } else {
                    Defaults[.isLoggedIn] = false
                    Defaults[.isUserPremium] = nil
                }
            }
        }
    }

    /// Whether the site has signed an account in at this address: it leaves the account's two cookies.
    nonisolated static func hasAccountCookies(for mirror: URL) -> Bool {
        let cookies = HTTPCookieStorage.shared.cookies(for: mirror) ?? []
        return cookies.contains { $0.name == "dle_user_id" } && cookies.contains { $0.name == "dle_password" }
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
