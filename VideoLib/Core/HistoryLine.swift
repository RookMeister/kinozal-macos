import Foundation

/// A line of «История»: a viewing of the journal, or one from a file.
struct HistoryLine: HistoryItem, Identifiable, Hashable, Sendable {
    let id: String
    let titleId: String
    /// Which episode of the title it is.
    let item: String
    var season = ""
    var episode = ""
    /// The episode's own name.
    var caption = ""
    var voiceName = ""
    let name: String
    let detail: String
    var facts: String
    let poster: String
    /// nil: not found on the site, there's no page to open.
    let movie: MovieSimple?
    let isSeries: Bool
    var end: Date
    /// The time of day is known, not only the day.
    var hasTime = false
    /// Its date was changed by hand.
    var isMoved = false
    /// When it was before that.
    var original: Date?

    /// What an edit of it is kept under.
    var key: String { HistoryEdit.key(titleId, item) }
    var fullName: String { [name, detail].filter { !$0.isEmpty }.joined(separator: " · ") }
}

extension OneViewing.Entry {
    init(_ viewing: Viewing) {
        self.init(key: viewing.key, source: viewing.source == .site ? .site : .here, end: viewing.end, finished: viewing.finished)
    }

    init(_ past: PastViewing) { self.init(key: past.key, source: .file, end: past.end, isOverSite: past.standing == .over) }
}

extension HistoryCounts {
    init(_ lines: [HistoryLine]) { self.init(lines.map { Line(titleId: $0.titleId, isSeries: $0.isSeries, item: $0.item) }) }
}

extension Viewing {
    var key: String { HistoryEdit.key(titleId, itemKey) }

    /// Watched in this app on this Mac, or marked by hand (then the whole of it, at the time of the mark): not the site's
    /// list, where only the day is known.
    var play: Recap.Play? {
        guard source == .player || source == .mac || source == .manual else { return nil }
        return .init(
            titleId: titleId, isSeries: isSeries, item: itemKey, voice: voice.withoutBrackets, end: end,
            seconds: Recap.seconds(position: position, duration: duration, finished: finished), isMark: source == .manual
        )
    }

    var line: HistoryLine {
        HistoryLine(id: "viewing|\(id)", titleId: titleId, item: itemKey, season: season, episode: episode, voiceName: voiceName, name: name, detail: detail, facts: facts, poster: poster, movie: movie, isSeries: isSeries, end: end, hasTime: source != .site)
    }

    /// «14:00 · досмотрено», «14:20 · отмечено вручную», «остановились на 12:34 из 23:39».
    private var facts: String {
        let how = finished ? "досмотрено" : duration > 0 ? "остановились на \(Self.clock(position)) из \(Self.clock(duration))" : "не досмотрено"
        let time = HistoryText.time(end)
        switch source {
        case .site: return "С сайта, время неизвестно"
        case .manual: return "\(time) · отмечено вручную"
        case .mac, .player, .place: return "\(time) · \(how)"
        }
    }

    private static func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}
