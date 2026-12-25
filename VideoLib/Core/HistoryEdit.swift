import Foundation

/// A line of «История» put right by hand: deleted, or given another date. It lies over the journal, the site's lines and
/// the imported, which all stay as they are: the ticks, where things were left, the lists and what the site is told don't
/// change, and the line doesn't come back from any of them. Free of the app, so `scripts/tests` can check it.
struct HistoryEdit: Codable, Equatable, Sendable {
    /// Which of two days was chosen (see `DateChoice`).
    enum Pick: Int, Codable, Sendable { case mine, file }

    /// When it was done (since 1970): what's watched here later is a viewing of its own.
    var madeAt: Double
    /// The date given; nil: as it was.
    var end: Double?
    /// Deleted then. It stays so once a later viewing of the same is given a date.
    var deletedAt: Double?
    /// nil: another date altogether.
    var pick: Pick?

    /// By `SameViewing.Entry.key`: the title's number and which episode.
    static func key(_ titleId: String, _ item: String) -> String { "\(titleId)|\(item)" }

    private func covers(_ source: SameViewing.Source, _ end: Date) -> Bool { source != .here || end.timeIntervalSince1970 <= madeAt }

    /// Nothing of the line shows or counts, whichever source it would come from next.
    func hides(_ source: SameViewing.Source, _ end: Date) -> Bool { deletedAt.map { source != .here || end.timeIntervalSince1970 <= $0 } ?? false }

    /// The date it was given.
    func moved(_ source: SameViewing.Source, _ end: Date) -> Date? { hides(source, end) || !covers(source, end) ? nil : self.end.map(Date.init(timeIntervalSince1970:)) }

    /// Another date, over what was done before; nil: the date is as it was.
    static func dated(_ end: Date?, after old: HistoryEdit?, now: Date) -> HistoryEdit? {
        guard end != nil || old?.deletedAt != nil else { return nil }
        return HistoryEdit(madeAt: now.timeIntervalSince1970, end: end?.timeIntervalSince1970, deletedAt: old?.deletedAt)
    }

    static func deleted(now: Date) -> HistoryEdit { HistoryEdit(madeAt: now.timeIntervalSince1970, deletedAt: now.timeIntervalSince1970) }

    /// What's picked in the calendar. Not the future; only a day (`hasTime`: false) is kept as its noon, as the file's are,
    /// so that another time zone doesn't move it.
    static func date(_ picked: Date, hasTime: Bool, now: Date, calendar: Calendar = .current) -> Date {
        guard !hasTime else { return min(picked, now) }
        let day = min(picked, now)
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    /// Another day for one of several: the time it's known by stays.
    static func date(_ end: Date, on day: Date, hasTime: Bool, now: Date, calendar: Calendar = .current) -> Date {
        let time = calendar.dateComponents([.hour, .minute, .second], from: end)
        let moved = hasTime ? calendar.date(bySettingHour: time.hour ?? 12, minute: time.minute ?? 0, second: time.second ?? 0, of: day) : nil
        return date(moved ?? day, hasTime: hasTime, now: now, calendar: calendar)
    }
}
