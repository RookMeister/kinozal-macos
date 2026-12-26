import Defaults
import Foundation

/// Everything the page shows, put together once: it may be thousands of lines.
struct HistoryContent: Sendable {
    /// A title in «Итоги».
    struct Title: Equatable, Sendable {
        let name: String
        let poster: String
        let isSeries: Bool
        let movie: MovieSimple?
    }

    let all: [HistoryLine]
    let counts: HistoryCounts
    /// In order, the earliest first.
    let plays: [Recap.Play]
    private(set) var titles: [String: Title]
    /// What the titles are found by, all their names, and the lines whose episodes have names of their own.
    let names: [String: HistorySearch.Words]
    let captions: [String: HistorySearch.Words]
    let hasPast: Bool

    /// A viewing on its way to the page.
    private struct Row {
        var entry: OneViewing.Entry
        var line: HistoryLine
        /// nil: it's from a file.
        var viewing: Viewing?
        var isOnlyCounted = false

        init(_ viewing: Viewing) { (entry, line, self.viewing) = (.init(viewing), viewing.line, viewing) }
        init(_ past: PastViewing) { (entry, line, isOnlyCounted) = (.init(past), past.line, past.standing == .recap) }

        /// With the date given by hand; nil: deleted.
        func edited(_ edit: HistoryEdit?) -> Row? {
            guard let edit else { return self }
            if edit.hides(entry.source, entry.end) { return nil }
            guard let end = edit.moved(entry.source, entry.end) else { return self }
            var row = self
            if var viewing {
                viewing.endedAt = end.timeIntervalSince1970
                row = Row(viewing)
            }
            (row.entry.end, row.line.end, row.line.isMoved, row.line.original) = (end, end, true, line.end)
            switch edit.pick {
            case .mine: break
            case .file: (row.line.facts, row.line.hasTime) = ("Дата из файла, время неизвестно", false)
            case nil: row.line.facts += " · дата изменена"
            }
            return row
        }
    }

    init(viewings: [Viewing], past: [PastViewing], edits: [String: HistoryEdit] = Defaults[.historyEdits]) {
        func isKept(_ row: Row) -> Bool { edits[row.entry.key]?.hides(row.entry.source, row.entry.end) != true }
        let journal = viewings.filter { $0.source != .place }.map(Row.init).filter(isKept)
        let fromFile = past.filter { $0.standing != .length }
        let shown = fromFile.filter { isKept(Row($0)) }
        let rows = journal + shown.map(Row.init)
        // The dates by hand come after: which line stands doesn't depend on them.
        let standing = OneViewing.once(rows.map(\.entry)).compactMap { rows[$0].edited(edits[rows[$0].entry.key]) }
        hasPast = !shown.isEmpty

        // Within a day of the file the later episodes come first, as in the journal.
        all = standing.filter { !$0.isOnlyCounted }.map(\.line).sorted { a, b in a.end != b.end ? a.end > b.end : a.id.compare(b.id, options: .numeric) == .orderedDescending }
        counts = HistoryCounts(all)

        // A film or an episode is one viewing of the file in «Итоги»; those of this app count each. The site's have no length.
        let here = Dictionary(grouping: journal.compactMap(\.viewing).filter { $0.play != nil }, by: \.key)
        let minutes = Dictionary(shown.map { ($0.key, $0.minutes) }, uniquingKeysWith: max)
        let lengths = Dictionary(past.filter { $0.standing == .length }.map { ($0.key, $0.minutes) }) { $1 }
        let counted = standing.compactMap { row -> Recap.Play? in
            let (key, line) = (row.entry.key, row.line)
            guard let length = minutes[key] ?? (row.entry.source == .site ? lengths[key] : nil),
                  let play = OneViewing.counted(minutes: length, stands: row.entry, plays: (here[key] ?? []).map { ($0.finished, $0.play?.seconds ?? 0) }) else { return nil }
            return .init(titleId: line.titleId, isSeries: line.isSeries, item: line.item, voice: "", end: play.end, seconds: play.seconds)
        }
        let moved = Dictionary(uniqueKeysWithValues: standing.compactMap(\.viewing).map { ($0.id, $0) })
        plays = Recap.joined(journal: journal.compactMap(\.viewing).compactMap { (moved[$0.id] ?? $0).play }, fromFile: counted)

        titles = Dictionary(fromFile.map { ($0.titleId, Title(name: $0.fileName, poster: $0.poster, isSeries: $0.isSeries, movie: $0.movie)) }) { $1 }
        // The latest viewing's: the site may have renamed the title since.
        for viewing in viewings.sorted(by: { $0.endedAt < $1.endedAt }) where viewing.play != nil {
            titles[viewing.titleId] = Title(name: viewing.name, poster: viewing.poster, isSeries: viewing.isSeries, movie: viewing.movie)
        }

        var called = Dictionary(grouping: all, by: \.titleId).mapValues { Set($0.map(\.name)) }
        for viewing in fromFile { called[viewing.titleId]?.insert(viewing.fileName) }
        let originals = Defaults[.originalNames]
        names = Dictionary(uniqueKeysWithValues: called.map { ($0, HistorySearch.Words($1.sorted() + [originals[$0]].compactMap { $0 })) })
        captions = Dictionary(uniqueKeysWithValues: all.filter { !$0.caption.isEmpty }.map { ($0.id, HistorySearch.Words([$0.caption])) })
    }
}
