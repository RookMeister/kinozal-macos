import Defaults
import Dependencies
import Foundation
import SQLiteData
import Synchronization

extension Defaults.Keys {
    /// «Очистить»: what the site has from before that isn't taken into the journal again.
    /// By title number, when it was taken off the lists (or a film's tick, on the site): where it was left before
    /// that doesn't count, though the journal keeps the viewings.
    static let placesForgottenAt = Key<[String: Double]>("places_forgotten_at", default: [:])
    static let viewingsClearedAt = Key<Date?>("viewings_cleared_at", default: nil)
    /// By title number: which day the episodes ticked late in MyShows go by (see `LateMarks`).
    static let lateMarks = Key<[String: [LateMarks.Rule]]>("late_marks", default: [:])
    /// What was put right in «История» by hand, by `HistoryEdit.key`.
    static let historyEdits = Key<[String: HistoryEdit]>("history_edits", default: [:])
}

extension HistoryEdit: Defaults.Serializable {}
extension LateMarks.Rule: Defaults.Serializable {}

/// Writes the journal of viewings (see `Viewing`).
enum ViewingLog {
    /// What's being watched.
    struct Item: Sendable {
        let titleId: String
        let path: String
        let name: String
        let poster: String
        let acting: String
        let voice: String
        let season: String
        let episode: String

        init(path: String, name: String, poster: String, acting: MovieVoiceActing, season: MovieSeason?, episode: MovieEpisode?) {
            titleId = acting.voiceId
            self.path = path
            self.name = name
            self.poster = poster
            self.acting = acting.translatorId
            voice = acting.name
            self.season = season?.seasonId ?? ""
            self.episode = episode?.episodeId ?? ""
        }
    }

    private static var database: any DatabaseWriter {
        @Dependency(\.defaultDatabase) var database
        return database
    }

    /// How far the player is, as often as the history hears (~15 s, on pause, at the end and on closing).
    /// Whether a film has just been watched to its end (the site gets its tick then).
    @discardableResult
    static func record(_ item: Item, position: Double, duration: Double, finished: Bool, now: Date = .now) async -> Bool {
        let written = try? await database.write { db -> Bool in
            let last = try last(item, db)
            let step = ViewingRule.step(
                last: last.map { .init(endedAt: $0.end, position: $0.position, finished: $0.finished, isFromSite: $0.source == .site) },
                position: position, duration: duration, finished: finished, now: now
            )
            let started = now.timeIntervalSince1970 - Swift.min(position, ViewingRule.least)
            var viewing: Viewing
            switch step {
            case .ignore: return false
            case .look:
                guard var viewing = last, abs(viewing.position - position) >= 2 else { return false }
                viewing.position = position
                viewing.duration = duration
                try save(viewing, db)
                return false
            case .start, .glance: viewing = new(item, at: now, source: .player)
            case .resume, .replace: viewing = last ?? new(item, at: now, source: .player)
            }
            // Gone on with another day: from when it was this time.
            if step != .resume || last?.source == .place || now.timeIntervalSince(viewing.end) > 6 * 3600 { viewing.startedAt = started }
            viewing.path = item.path
            viewing.name = item.name
            viewing.poster = item.poster
            viewing.acting = item.acting
            viewing.voice = item.voice
            viewing.endedAt = now.timeIntervalSince1970
            viewing.position = position
            viewing.duration = duration
            viewing.finished = finished
            viewing.source = step == .glance || (last?.source == .place && position < ViewingRule.least && !finished) ? .place : .player
            try save(viewing, db)
            return finished && item.episode.isEmpty
        }
        return written ?? false
    }

    /// What's on and where, every second: the journal hears every ~15 s, and the app may quit in between.
    struct Playing: Sendable {
        let item: Item
        let position: Double
        let duration: Double
    }

    private static let playing = Mutex<Playing?>(nil)

    static func isPlaying(_ now: Playing?) { playing.withLock { $0 = now } }

    /// The app quits with the player open.
    static func recordPlaying() async {
        guard let last = playing.withLock({ $0 }) else { return }
        await record(last.item, position: last.position, duration: last.duration, finished: last.position >= last.duration - ViewingRule.credits)
    }

    /// «Отметить просмотренным», or the mark taken off: then it stays in the journal only if it was played, as not
    /// watched to the end. An episode's is remembered as taken off (`Viewing.isUntick`): else it would be ticked again as
    /// one before the last played.
    static func mark(_ item: Item, watched: Bool, duration: Double, now: Date = .now) async {
        try? await database.write { db in
            if watched {
                if var last = try last(item, db), last.finished, last.source != .site {
                    // Looked back into since: it starts over again next time.
                    last.position = last.duration
                    return try save(last, db)
                }
                // A line of its own: the mark taken off, what was really played is as it was.
                var viewing = new(item, at: now, source: .manual)
                viewing.position = duration
                viewing.duration = duration
                viewing.finished = true
                try save(viewing, db)
            } else {
                for var viewing in try rows(item.titleId, item.season, item.episode, db) where viewing.finished {
                    if viewing.source == .player || viewing.source == .mac { viewing.finished = false } else { viewing.isDeleted = true }
                    try save(viewing, db)
                }
                guard !item.episode.isEmpty else { return }
                let all = try Viewing.where { $0.titleId.eq(item.titleId) && $0.season.eq(item.season) && $0.episode.eq(item.episode) }.fetchAll(db)
                guard !all.contains(where: \.isUntick) else { return }
                var untick = new(item, at: now, source: .manual)
                untick.isDeleted = true
                try save(untick, db)
            }
        }
    }

    /// A film marked on its card in the lists.
    static func markFilm(_ movie: MovieWatchLater, id: String, watched: Bool) async {
        let acting = MovieVoiceActing(name: "", voiceId: id, translatorId: "", isCamrip: "0", isAds: "0", isDirector: "0", isPremium: false, isSelected: true, url: nil)
        await mark(Item(path: movie.watchLaterId, name: movie.name, poster: movie.cover, acting: acting, season: nil, episode: nil), watched: watched, duration: 0)
    }

    // MARK: Where things were left

    /// The title starts over: where it was left is forgotten, its viewings stay.
    static func forgetPlaces(_ id: String, now: Date = .now) {
        Defaults[.placesForgottenAt][id] = now.timeIntervalSince1970
    }

    /// What was played of a title here, for where it was left.
    static func played(_ titleId: String) async -> [Viewing] {
        let forgotten = Defaults[.placesForgottenAt]
        let viewings = (try? await database.read { db in try Viewing.where { $0.titleId.eq(titleId) }.fetchAll(db) }) ?? []
        return viewings.filter { $0.isPlayed(forgotten) }
    }

    // MARK: From the site

    /// From the site's list: the names of what this Mac last played before there was a journal (it kept none),
    /// then what was watched elsewhere. Only what the journal has nothing of, whatever the dates: its own lines stand.
    /// `account`: whose list it is; with another's journal here by now, it takes nothing.
    static func adopt(_ list: [MovieWatchLater], of account: String?, now: Date = .now) async {
        let cleared = Defaults[.viewingsClearedAt]
        let names = Defaults[.actingNames]
        let synced = Defaults[.syncedImports]
        try? await database.write { db in
            guard try SiteAccount.active(db) == account else { return }
            var known: Set<[String]> = []
            var lastHere: [String: Date] = [:]
            var unnamed: [String: Viewing] = [:]
            for viewing in try Viewing.fetchAll(db) {
                if viewing.source == .place {
                    if viewing.endedAt > 0, viewing.finished || viewing.position >= ViewingRule.least { unnamed[viewing.titleId] = viewing }
                    continue
                }
                known.insert([viewing.titleId, viewing.season, viewing.episode])
                if viewing.source != .site, !viewing.isDeleted { lastHere[viewing.titleId] = max(viewing.end, lastHere[viewing.titleId] ?? .distantPast) }
            }

            for movie in list where !movie.isFromBookmarks {
                guard let titleId = movie.watchLaterId.id else { continue }

                if var viewing = unnamed[titleId], known.insert([titleId, viewing.season, viewing.episode]).inserted {
                    viewing.path = movie.watchLaterId
                    viewing.name = movie.name
                    viewing.poster = movie.cover
                    viewing.voice = names[viewing.acting] ?? ""
                    viewing.source = .mac
                    try save(viewing, db)
                }

                let place = movie.place
                // A film only started there says nothing of how far.
                guard place != nil || (movie.watched && !movie.isSeries), let day = movie.day(now: now), cleared.map({ day > $0 }) ?? true else { continue }
                let (season, episode) = (place.map { "\($0.season)" } ?? "", place.map { "\($0.episode)" } ?? "")
                // Sent there from an import: watched long ago, not on the site's day.
                guard !synced.contains(ImportSync.key(titleId, season, episode)), known.insert([titleId, season, episode]).inserted else { continue }
                // Watched elsewhere later the same day: after what was watched here.
                let after = lastHere[titleId].flatMap { $0 > day && Calendar.current.isDate($0, inSameDayAs: day) && !WatchLibrary.isAhead(titleId) ? $0 : nil }
                try save(Viewing(
                    id: UUID().uuidString, titleId: titleId, path: movie.watchLaterId, name: movie.name, poster: movie.cover,
                    acting: "", voice: movie.voice ?? "", season: season, episode: episode, startedAt: nil, endedAt: after.map { $0.timeIntervalSince1970 + 1 } ?? day.timeIntervalSince1970,
                    position: 0, duration: 0, finished: true, source: .site, isDeleted: false
                ), db)
            }
        }
    }

    /// «Очистить» in the settings.
    static func clear(_ db: Database) throws {
        try Viewing.delete().execute(db)
        // What it was before the journal, kept since the move (see the migration «v4»).
        try db.execute(sql: "DELETE FROM player_positions; DELETE FROM watch_history")
        Defaults[.viewingsClearedAt] = .now
        Defaults[.placesForgottenAt] = [:]
        Defaults[.historyEdits] = [:]
        Defaults[.lateMarks] = [:]
        try ImportedHistory.clear(db)
        // Known of the site's titles, whoever watched them: other accounts' stay.
        let others = try Set(String.fetchAll(db, sql: AccountShelf.othersTitles))
        Defaults[.titleGenres] = Defaults[.titleGenres].filter { others.contains($0.key) }
        Defaults[.originalNames] = Defaults[.originalNames].filter { others.contains($0.key) }
    }

    // MARK: A copy in a file

    private struct Copy: Codable {
        var version = 1
        let viewings: [Viewing]
        /// Not in the copies of 1.3.0 and before.
        var edits: [String: HistoryEdit]?
        var lateMarks: [String: [LateMarks.Rule]]?
    }

    static func copy() async throws -> Data {
        let viewings = try await database.read { db in try Viewing.fetchAll(db) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Copy(viewings: viewings, edits: Defaults[.historyEdits], lateMarks: Defaults[.lateMarks]))
    }

    /// Adds what the journal doesn't have; nothing in it is changed. How many were added.
    static func restore(_ data: Data) async throws -> Int {
        let copy = try JSONDecoder().decode(Copy.self, from: data)
        let viewings = copy.viewings
        let added = try await database.write { db in
            let here = Set(try Viewing.fetchAll(db).map(\.id))
            let new = viewings.filter { !here.contains($0.id) }
            for viewing in new { try save(viewing, db) }
            return new.count { !$0.isDeleted && $0.source != .place }
        }
        Defaults[.historyEdits].merge(copy.edits ?? [:]) { here, _ in here }
        Defaults[.lateMarks].merge(copy.lateMarks ?? [:]) { here, _ in here }
        return added
    }

    // MARK: Rows

    private static func new(_ item: Item, at now: Date, source: Viewing.Source) -> Viewing {
        Viewing(
            id: UUID().uuidString, titleId: item.titleId, path: item.path, name: item.name, poster: item.poster,
            acting: item.acting, voice: item.voice, season: item.season, episode: item.episode,
            startedAt: nil, endedAt: now.timeIntervalSince1970, position: 0, duration: 0, finished: false, source: source, isDeleted: false
        )
    }

    private static func rows(_ titleId: String, _ season: String, _ episode: String, _ db: Database) throws -> [Viewing] {
        try Viewing
            .where { $0.titleId.eq(titleId) && $0.season.eq(season) && $0.episode.eq(episode) && !$0.isDeleted }
            .fetchAll(db)
    }

    /// In the same voice-over, or where it isn't known which (the site's lines, a card's mark): each has its own place.
    private static func last(_ item: Item, _ db: Database) throws -> Viewing? {
        try rows(item.titleId, item.season, item.episode, db)
            .filter { item.acting.isEmpty || $0.acting.isEmpty || $0.acting == item.acting }
            .max { $0.endedAt < $1.endedAt }
    }

    private static func save(_ viewing: Viewing, _ db: Database) throws {
        try Viewing.upsert { Viewing.Draft(viewing) }.execute(db)
    }
}
