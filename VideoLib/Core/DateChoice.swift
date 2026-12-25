import Foundation

/// A film or an episode whose day in the imported file isn't the one «История» goes by: which is right, only the person
/// knows. What's chosen is kept as a `HistoryEdit`. Free of the app, so `scripts/tests` can check it.
struct DateChoice: Equatable, Sendable {
    /// `HistoryEdit.key`.
    let key: String
    /// Watched in this app, or known from the site.
    let isHere: Bool
    let mine: Date
    let file: Date

    /// Midnight or another time zone is no difference.
    private static func differ(_ a: Date, _ b: Date, _ calendar: Calendar) -> Bool {
        abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day ?? 0) > 1
    }

    /// Of all there is of them, chosen to be added or not. What was sent from the file has the day of the sending on the
    /// site, which says nothing.
    static func all(_ entries: [SameViewing.Entry], calendar: Calendar = .current) -> [DateChoice] {
        func standing(_ entries: [SameViewing.Entry]) -> [SameViewing.Entry] { SameViewing.once(entries).map { entries[$0] } }
        let file = Dictionary(standing(entries.filter { $0.source == .file }).map { ($0.key, $0.end) }) { first, _ in first }
        return standing(entries.filter { $0.source != .file && !$0.isSent }).compactMap { mine in
            guard let day = file[mine.key], differ(mine.end, day, calendar) else { return nil }
            return DateChoice(key: mine.key, isHere: mine.source == .here, mine: mine.end, file: day)
        }
    }

    /// `edit`: what's been done to the line; nil: it's deleted from «История», there's nothing to decide.
    func state(_ edit: HistoryEdit?) -> State? {
        guard let edit else { return .open }
        if edit.deletedAt != nil { return nil }
        // Once decided it isn't asked again, whatever the sources say later.
        return edit.end == nil ? .open : .decided(edit.pick)
    }

    enum State: Equatable, Sendable {
        case open
        /// nil: a date of the person's own.
        case decided(HistoryEdit.Pick?)
    }

    func edit(_ pick: HistoryEdit.Pick, now: Date) -> HistoryEdit {
        HistoryEdit(madeAt: now.timeIntervalSince1970, end: (pick == .file ? file : mine).timeIntervalSince1970, pick: pick)
    }
}
