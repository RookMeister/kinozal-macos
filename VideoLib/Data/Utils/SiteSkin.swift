import Alamofire
import Defaults
import Foundation

/// The site's own template name. Its comment and rating endpoints check it and answer "Hacking attempt!" to any other
/// (a fixed name doesn't work everywhere). Read from the home page's asset paths: /templates/<name>/…, a whole page for
/// one word: so it's kept between launches, and read again in the background once per launch in case it changed.
actor SiteSkin {
    static let shared = SiteSkin()

    private struct Known: Codable, Defaults.Serializable {
        let mirror: URL
        let skin: String
    }

    private static let key = Defaults.Key<Known?>("site_skin", default: nil)
    private var cached: Known?

    func value(using session: Session) async -> String? {
        let mirror = Defaults[.mirror]
        if let cached, cached.mirror == mirror { return cached.skin }
        guard SiteAddress.isConfigured(mirror) else { return nil }

        if let known = Defaults[Self.key], known.mirror == mirror {
            cached = known
            Task { await read(mirror, using: session) }
            return known.skin
        }
        return await read(mirror, using: session)
    }

    @discardableResult
    private func read(_ mirror: URL, using session: Session) async -> String? {
        guard let html = try? await session.request(mirror).tellingBan().validate(statusCode: 200 ..< 400).serializingString().value,
              let range = html.range(of: "/templates/[A-Za-z0-9_-]+/", options: .regularExpression)
        else { return nil }

        let skin = html[range].dropFirst("/templates/".count).dropLast()
        guard !skin.isEmpty else { return nil }
        let known = Known(mirror: mirror, skin: String(skin))
        cached = known
        Defaults[Self.key] = known
        return String(skin)
    }
}
