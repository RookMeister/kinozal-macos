import Alamofire
import Defaults
import Dependencies
import Foundation
import Synchronization

extension SiteBan: Defaults.Serializable {}

extension Defaults.Keys {
    /// The site has closed itself to this Mac or account: nothing is asked of it until the person tries again.
    static let siteBan = Key<SiteBan?>("site_ban", default: nil)
    /// When it was closed before: from, to.
    static let siteClosures = Key<[[Double]]>("site_closures", default: [])
}

/// The one place that knows the site's page «Доступ запрещён» and what follows: every request to the site passes here,
/// and once that page has come, none leaves this Mac, after a restart either. `retry` sends one.
enum SiteAccess {
    private static let lock = Mutex(SiteLock())

    static var isOpen: Bool { Defaults[.siteBan] == nil }

    /// Why the request isn't sent.
    static func refusal(to url: URL?) -> VideoLibError? {
        let ban = Defaults[.siteBan]
        let isSite = SiteLock.isSite(url?.host(), mirror: Defaults[.mirror].host())
        guard !lock.withLock({ $0.allows(isSite: isSite, isBanned: ban != nil) }), let ban else { return nil }
        return .accessClosed(ban)
    }

    /// An answer, whatever its status.
    static func refusal(in data: Data?) -> VideoLibError? {
        guard let data, var ban = SiteBan.read(data, now: .now) else { return nil }
        ban.at = Defaults[.siteBan]?.at ?? ban.at
        if Defaults[.siteBan] != ban { Defaults[.siteBan] = ban }
        return .accessClosed(ban)
    }

    /// «Повторить»: one request, for the main page. True: the site is open again.
    @discardableResult
    static func retry() async -> Bool {
        guard !isOpen else { return true }
        guard lock.withLock({ $0.begin() }) else { return false }
        defer { lock.withLock { $0.end() } }
        @Dependency(\.session) var session
        // A 403 without the page isn't tried again with other headers either: the pass is spent.
        guard let html = try? await session.request(AccountService.getPremium).tellingBan().validate(statusCode: 200 ..< 400).serializingString().value,
              SiteBan.isSitePage(html), let ban = Defaults[.siteBan] else { return false }
        Defaults[.siteClosures] = Defaults[.siteClosures].suffix(49) + [[ban.at, Date.now.timeIntervalSince1970]]
        Defaults[.siteBan] = nil
        return true
    }

    /// How long the site has been closed since then.
    static func closed(since date: Date) -> Double {
        SiteLock.closed(Defaults[.siteClosures] + (Defaults[.siteBan].map { [[$0.at, Date.now.timeIntervalSince1970]] } ?? []), since: date, now: .now)
    }
}

extension DataRequest {
    /// Before the status is looked at: the page comes with any.
    func tellingBan() -> Self {
        validate { _, _, data in SiteAccess.refusal(in: data).map { .failure($0) } ?? .success(()) }
    }
}

extension VideoLibError {
    /// The site's refusal, as itself or inside Alamofire's error.
    static func closed(_ error: any Error) -> VideoLibError? {
        guard let error = error as? VideoLibError ?? error.asAFError?.underlyingError as? VideoLibError, case .accessClosed = error else { return nil }
        return error
    }
}
