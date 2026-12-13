import Foundation

/// The site's address as the user types it: cleaned up to `https://host/` and asked once whether it answers, before
/// it's saved (the first-run screen and Settings → «Основное»).
enum SiteAddressCheck {
    enum Outcome: Equatable, Sendable {
        case reachable
        /// Why it didn't answer, in Russian, with what to try.
        case failed(String)
    }

    /// «site.example», «https://site.example/films/» → «https://site.example/»; nil when it isn't a web address (or
    /// is the built-in placeholder). The scheme the user typed stays; https when there was none.
    static func normalize(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if !text.contains("://") {
            text = "https://" + text
        }

        guard let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = components.host?.lowercased(), host.isValidHost,
              !SiteAddress.isPlaceholder(host: host)
        else { return nil }

        var clean = URLComponents()
        clean.scheme = scheme
        clean.host = host
        clean.port = components.port
        clean.path = "/"

        return clean.url
    }

    /// How much of the main page is read for the marks (it's a few hundred kilobytes).
    private static let pageLimit = 3_000_000

    /// Opens the address's main page (nothing is remembered) and checks it is the site the app works with, not just
    /// that something answers: a redirect to another host, an error page or someone else's site fail with a message
    /// the user can act on (or save anyway).
    static func check(_ url: URL, userAgent: String) async -> Outcome {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }

        do {
            let (bytes, response) = try await session.bytes(for: request)

            // Another host after redirects, a server error, a block page or someone else's site: all the same to
            // the user, the address doesn't open the site.
            guard let http = response as? HTTPURLResponse, http.statusCode < 500, !redirectsElsewhere(from: url, to: http.url) else {
                bytes.task.cancel()
                return .failed(notTheSite)
            }

            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count >= pageLimit { break }
            }
            bytes.task.cancel()

            return SitePage.isTheSite(html: String(decoding: data, as: UTF8.self)) ? .reachable : .failed(notTheSite)
        } catch let error as URLError {
            return .failed(message(for: error))
        } catch {
            return .failed(notTheSite)
        }
    }

    /// What the user reads when the address doesn't lead to the site, whatever is there instead.
    static let notTheSite = "По этому адресу открывается другой сайт: КиноЗал с ним не работает. Проверьте адрес."

    /// Whether the answer came from another site than the address's (its own subdomains count as its own).
    private static func redirectsElsewhere(from url: URL, to final: URL?) -> Bool {
        guard let host = url.host()?.lowercased(), let finalHost = final?.host()?.lowercased() else { return false }
        return finalHost != host && !finalHost.hasSuffix("." + host) && !host.hasSuffix("." + finalHost)
    }

    /// Only a Mac without internet is said as such: every other failure means the address doesn't open the site.
    private static func message(for error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed:
            "Нет подключения к интернету."
        default:
            notTheSite
        }
    }
}
