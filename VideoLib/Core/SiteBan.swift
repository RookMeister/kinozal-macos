import Foundation

/// The site's page «Доступ запрещён», shown in place of whatever was asked for, with any status. On its own (Foundation
/// only) so scripts/tests can check it.
struct SiteBan: Codable, Equatable, Sendable {
    /// As the page has them, when they can be read.
    var number: Int?
    var reason: String?
    /// Since 1970: when it was first seen.
    var at: Double

    /// nil: some other answer. A page of the site's own, a title's with these words in its description among them, has the
    /// site's markup.
    static func read(_ html: String, now: Date) -> SiteBan? {
        guard !hasFrame(html), !isJSON(html) else { return nil }
        // A piece of a page: comments, a card.
        let isWhole = html.range(of: "<html|<body|<title", options: [.regularExpression, .caseInsensitive]) != nil
        if !isWhole, html.range(of: "class\\s*=\\s*[\"']?b-", options: [.regularExpression, .caseInsensitive]) != nil { return nil }
        let text = plain(html)
        guard found("доступ запрещен", in: text) != nil, found("ошибка доступа", in: text) != nil else { return nil }
        return SiteBan(number: (found("ошибка доступа\\D{0,20}(\\d{1,5})\\b", in: text) ?? found("\\b(\\d{1,5})\\D{0,20}ошибка доступа", in: text)).flatMap { Int($0) }, reason: found("причина:?\\s*([^).<]{1,60})", in: text), at: now.timeIntervalSince1970)
    }

    static func read(_ data: Data, now: Date) -> SiteBan? {
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1251) else { return nil }
        return read(html, now: now)
    }

    /// A page the site's parsers read, or its sign-in form.
    static func isSitePage(_ html: String) -> Bool {
        hasFrame(html) || html.range(of: "id\\s*=\\s*[\"']?(check-form|loginForm)\\b", options: .regularExpression) != nil || html.contains("/ajax/login/\"")
    }

    /// Around every page of the site.
    private static func hasFrame(_ html: String) -> Bool {
        html.range(of: "id\\s*=\\s*[\"']?wrapper\\b", options: .regularExpression) != nil
    }

    private static func isJSON(_ text: String) -> Bool {
        guard let first = text.first(where: { !$0.isWhitespace && $0 != "\u{FEFF}" }), first == "{" || first == "[" else { return false }
        return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil
    }

    /// What's read on it, without «ё».
    private static func plain(_ html: String) -> String {
        [("(?is)<(script|style)\\b.*?</\\1>", " "), ("(?s)<!--.*?-->", " "), ("<[^>]*>", " "), ("(?i)&nbsp;|\u{A0}", " "), ("[ёЁ]", "е"), ("\\s+", " ")]
            .reduce(html) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
    }

    /// The first group of the pattern, or all of it.
    private static func found(_ pattern: String, in text: String) -> String? {
        guard let pattern = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: match.numberOfRanges - 1), in: text) else { return nil }
        let found = text[range].trimmingCharacters(in: .whitespaces)
        return found.isEmpty ? nil : found
    }

    /// «Сайт закрыл вам доступ (ошибка 101, причина: Breakdown)».
    var text: String {
        let why = [number.map { "ошибка \($0)" }, reason.map { "причина: \($0)" }].compactMap { $0 }
        return "Сайт закрыл вам доступ" + (why.isEmpty ? "" : " (\(why.joined(separator: ", ")))")
    }
}

/// Whether the site may be asked. After its refusal nothing goes to it until the person presses «Повторить»: that lets
/// one request through.
struct SiteLock: Equatable, Sendable {
    private(set) var isTrying = false
    private var hasPass = false

    /// false: it's being tried already.
    mutating func begin() -> Bool {
        guard !isTrying else { return false }
        (isTrying, hasPass) = (true, true)
        return true
    }

    /// `isSite`: a request to the site, not to the pictures' servers or to this Mac.
    mutating func allows(isSite: Bool, isBanned: Bool) -> Bool {
        guard isSite, isBanned else { return true }
        defer { hasPass = false }
        return hasPass
    }

    mutating func end() { (isTrying, hasPass) = (false, false) }

    static func isSite(_ host: String?, mirror: String?) -> Bool {
        guard let host = host?.lowercased(), let mirror = mirror?.lowercased(), !mirror.isEmpty else { return false }
        return host == mirror || host == "www." + mirror || "www." + host == mirror
    }

    /// Seconds since `date` that the site was closed: what waits for it doesn't grow old meanwhile. `closures`: from, to.
    static func closed(_ closures: [[Double]], since date: Date, now: Date) -> Double {
        closures.filter { $0.count == 2 }.reduce(0) { $0 + max(0, min($1[1], now.timeIntervalSince1970) - max($1[0], date.timeIntervalSince1970)) }
    }
}
