import Foundation

/// How slowly the site is asked for the import: it turns away those who ask too much. All the numbers are here. Only the
/// import's requests go at this pace. Free of the app, so `scripts/tests` can check it.
struct ImportPace: Sendable {
    /// Seconds between any two requests of the check and of the sending.
    static let between = 20.0 ... 40.0
    /// The same, while a person waits for it in a window: the search, a page, the other voice-overs.
    static let betweenByHand = 5.0 ... 10.0
    /// A break after so many requests.
    static let batch = 20
    static let rest = 300.0
    /// Voice-overs looked through by one press.
    static let voices = 5
    /// The site turned the app away: closed for so long, and twice that each next time.
    static let closed = 86400.0
    /// So many answers without a refusal, and it's forgotten.
    static let forgiven = 150
    /// No connection to it, or no answer: so long, and after so many in a row it stops.
    static let hitch = 300.0
    static let mostHitches = 3
    /// So many unreadable pages in a row: asked once more after a hitch, it may have been the site.
    static let doubtful = 3
    /// So many of a kind in a row, and it isn't the titles: better to stop than to give them all up.
    static let mostFailed = 9
    static let mostListless = 5

    private var hitches = 0

    /// The site answered.
    mutating func answered() { hitches = 0 }

    /// No answer. How long to wait; nil: stop.
    mutating func hitched() -> Double? {
        hitches += 1
        return hitches < Self.mostHitches ? Self.hitch : nil
    }

    /// Why the site is left alone.
    enum Reason: Equatable, Sendable {
        case rest
        /// Refused: see `ImportTurns`, `SiteAccess`.
        case closed
        case silent
        case unreadable
        /// It doesn't give the episodes of any series.
        case listless

        var text: String {
            switch self {
            case .rest: "Перерыв, чтобы не перегружать сайт"
            case .closed: "Сайт отказал в доступе"
            case .silent: "Сайт не отвечает"
            case .unreadable: "Ответы сайта не читаются"
            case .listless: "Не удаётся получить с сайта списки серий"
            }
        }
    }

    /// It stopped by itself. `until`: when the site may be asked again, where that's known.
    struct Stop: Error {
        let reason: Reason
        var until: Date?
    }

    /// «Retry-After»: seconds, or a date.
    static func retryAfter(_ header: String?, now: Date) -> Double? {
        guard let header = header?.trimmingCharacters(in: .whitespaces), !header.isEmpty else { return nil }
        if let seconds = Double(header) { return seconds.isFinite && seconds >= 0 ? seconds : nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "GMT")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return format.date(from: header).map { max(0, $0.timeIntervalSince(now)) }
    }

    // MARK: How long it takes

    /// A film: the search and mostly one page. A series: the search, the pages of what's like it, now and then its list.
    static func requests(series: Int, films: Int) -> Int { (series * 7 + films * 4 + 1) / 2 }

    /// With the pauses and the breaks.
    static func minutes(requests: Int) -> Int {
        let one = (between.lowerBound + between.upperBound) / 2 + 1 + rest / Double(batch)
        return max(1, Int(Double(requests) * one / 60))
    }
}

/// What the import has asked of the site, kept between launches: one count for the check, the sending and the windows.
struct ImportTurns: Codable, Equatable, Sendable {
    private(set) var sinceRest = 0
    /// The last request (since 1970).
    private var last: Double = 0
    private(set) var refusals = 0
    private var sinceRefusal = 0
    /// Refused: not before then, and only by a press.
    private(set) var closedUntil: Double?

    enum Turn: Equatable, Sendable {
        case go
        /// `reason`: nil for the usual pause between two.
        case wait(until: Date, reason: ImportPace.Reason?)
        case closed(until: Date)
    }

    var isClosed: Bool { closedUntil != nil }
    var opens: Date? { closedUntil.map(Date.init(timeIntervalSince1970:)) }

    /// `isPressed`: the person asked for it now. `gap`: the pause, picked at random.
    func turn(gap: Double, isPressed: Bool, now: Date) -> Turn {
        if let opens, !isPressed || opens > now { return .closed(until: opens) }
        let before = Date(timeIntervalSince1970: last)
        // The clock was set back.
        guard before <= now else { return .go }
        if sinceRest >= ImportPace.batch, now < before.addingTimeInterval(ImportPace.rest) { return .wait(until: before.addingTimeInterval(ImportPace.rest), reason: .rest) }
        return now < before.addingTimeInterval(gap) ? .wait(until: before.addingTimeInterval(gap), reason: nil) : .go
    }

    /// A request goes out.
    mutating func asked(now: Date) {
        // A pause as long as a break is one.
        if now.timeIntervalSince1970 - last >= ImportPace.rest { sinceRest = 0 }
        (sinceRest, last) = (sinceRest + 1, now.timeIntervalSince1970)
    }

    /// The site did answer: it's open.
    mutating func answered(now: Date) {
        (closedUntil, last) = (nil, now.timeIntervalSince1970)
        sinceRefusal += 1
        if sinceRefusal >= ImportPace.forgiven { refusals = 0 }
    }

    /// `retryAfter`: what it asked for itself, when that's longer.
    mutating func refused(retryAfter: Double?, now: Date) {
        let wait = ImportPace.closed * pow(2, Double(min(refusals, 5)))
        closedUntil = now.timeIntervalSince1970 + max(wait, min(retryAfter ?? 0, 60 * ImportPace.closed))
        (refusals, sinceRefusal, last) = (refusals + 1, 0, now.timeIntervalSince1970)
    }
}

/// The site turned a request away, without its page «Доступ запрещён» (that one is `SiteBan`).
struct SiteRefusal: Error {
    /// To a signed-in account 401 and 405 are a refusal too.
    static let codes: Set<Int> = [401, 403, 405, 429, 451, 503]

    /// nil: a page that isn't the site's, with a good status.
    var code: Int?
    var retryAfter: Double?

    /// A whole page in place of what was asked for, and not one of the site's: a check, a stub.
    static func isStub(_ text: String) -> Bool {
        text.range(of: "<html|<!doctype", options: [.regularExpression, .caseInsensitive]) != nil && !SiteBan.isSitePage(text)
    }
}
