import Defaults
import Dependencies
import Foundation
import SQLiteData

extension Defaults.Keys {
    /// «Очистить»: what the site has from before that isn't taken into the journal again.
    static let viewingsClearedAt = Key<Date?>("viewings_cleared_at", default: nil)
}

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
            let last = try last(item.titleId, item.season, item.episode, db)
            let step = ViewingRule.step(
                last: last.map { .init(endedAt: $0.end, position: $0.position, finished: $0.finished, isFromSite: $0.source == .site) },
                position: position, duration: duration, finished: finished, now: now
            )
            let started = now.timeIntervalSince1970 - Swift.min(position, ViewingRule.least)
            var viewing: Viewing
            switch step {
            case .ignore: return false
            case .start: viewing = new(item, at: now, source: .player)
            case .resume, .replace: viewing = last ?? new(item, at: now, source: .player)
            }
            if step != .resume { viewing.startedAt = started }
            viewing.path = item.path
            viewing.name = item.name
            viewing.poster = item.poster
            viewing.acting = item.acting
            viewing.voice = item.voice
            viewing.endedAt = now.timeIntervalSince1970
            viewing.position = position
            viewing.duration = duration
            viewing.finished = finished
            viewing.source = .player
            try save(viewing, db)
            return finished && item.episode.isEmpty
        }
        return written ?? false
    }

    /// «Отметить просмотренным», or the mark taken off: then it stays in the journal only if it was played, as not
    /// watched to the end.
    static func mark(_ item: Item, watched: Bool, duration: Double, now: Date = .now) async {
        try? await database.write { db in
            if watched {
                var viewing = try last(item.titleId, item.season, item.episode, db) ?? new(item, at: now, source: .manual)
                guard !viewing.finished else { return }
                viewing.endedAt = now.timeIntervalSince1970
                viewing.position = duration
                viewing.duration = duration
                viewing.finished = true
                viewing.source = .manual
                try save(viewing, db)
            } else {
                for var viewing in try rows(item.titleId, item.season, item.episode, db) where viewing.finished {
                    if viewing.source == .player { viewing.finished = false } else { viewing.isDeleted = true }
                    try save(viewing, db)
                }
            }
        }
    }

    /// A film marked on its card in the lists.
    static func markFilm(_ movie: MovieWatchLater, id: String, watched: Bool) async {
        let acting = MovieVoiceActing(name: "", voiceId: id, translatorId: "", isCamrip: "0", isAds: "0", isDirector: "0", isPremium: false, isSelected: true, url: nil)
        await mark(Item(path: movie.watchLaterId, name: movie.name, poster: movie.cover, acting: acting, season: nil, episode: nil), watched: watched, duration: 0)
        guard !watched else { return }
        // Where it was left says «played to its end» too.
        try? await database.write { db in
            try PlayerPosition.where { $0.id.id.eq(id) && $0.id.season.eq("") && $0.id.episode.eq("") }.delete().execute(db)
            try WatchHistory.where { $0.id.eq(id) && $0.season.eq("") && $0.episode.eq("") }.delete().execute(db)
        }
    }

    /// From the site's list: what this Mac played before there was a journal (its history has no names, the list does),
    /// then what was watched elsewhere. Only what the journal has nothing of, whatever the dates: its own lines stand.
    static func adopt(_ list: [MovieWatchLater], now: Date = .now) async {
        let cleared = Defaults[.viewingsClearedAt]
        let names = Defaults[.actingNames]
        try? await database.write { db in
            var known: Set<[String]> = []
            for viewing in try Viewing.fetchAll(db) { known.insert([viewing.titleId, viewing.season, viewing.episode]) }
            let played = Dictionary(try WatchHistory.fetchAll(db).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

            for movie in list where !movie.isFromBookmarks {
                guard let titleId = movie.watchLaterId.id else { continue }

                if let entry = played[titleId], entry.position >= ViewingRule.least, known.insert([titleId, entry.season, entry.episode]).inserted {
                    let finished = entry.position >= PlayerFeature.watchedMark
                    try save(Viewing(
                        id: UUID().uuidString, titleId: titleId, path: movie.watchLaterId, name: movie.name, poster: movie.cover,
                        acting: entry.acting, voice: names[entry.acting] ?? "", season: entry.season, episode: entry.episode,
                        startedAt: nil, endedAt: entry.updatedAt, position: finished ? entry.duration : entry.position,
                        duration: entry.duration, finished: finished, source: .mac, isDeleted: false
                    ), db)
                }

                let place = movie.place
                // A film only started there says nothing of how far.
                guard place != nil || (movie.watched && !movie.isSeries), let day = movie.day(now: now), cleared.map({ day > $0 }) ?? true else { continue }
                let (season, episode) = (place.map { "\($0.season)" } ?? "", place.map { "\($0.episode)" } ?? "")
                guard known.insert([titleId, season, episode]).inserted else { continue }
                let voice = movie.watchingInfo.firstMatch(of: #/\(([^)]+)\)/#).map { String($0.1) } ?? ""
                try save(Viewing(
                    id: UUID().uuidString, titleId: titleId, path: movie.watchLaterId, name: movie.name, poster: movie.cover,
                    acting: "", voice: voice, season: season, episode: episode, startedAt: nil, endedAt: day.timeIntervalSince1970,
                    position: 0, duration: 0, finished: true, source: .site, isDeleted: false
                ), db)
            }
        }
    }

    /// «Очистить» in the settings.
    static func clear(_ db: Database) throws {
        try Viewing.delete().execute(db)
        Defaults[.viewingsClearedAt] = .now
    }

    // MARK: A copy in a file

    private struct Copy: Codable {
        var version = 1
        let viewings: [Viewing]
    }

    static func copy() async throws -> Data {
        let viewings = try await database.read { db in try Viewing.fetchAll(db) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Copy(viewings: viewings))
    }

    /// Adds what the journal doesn't have; nothing in it is changed. How many were added.
    static func restore(_ data: Data) async throws -> Int {
        let viewings = try JSONDecoder().decode(Copy.self, from: data).viewings
        return try await database.write { db in
            let here = Set(try Viewing.fetchAll(db).map(\.id))
            let new = viewings.filter { !here.contains($0.id) }
            for viewing in new { try save(viewing, db) }
            return new.count { !$0.isDeleted }
        }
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

    private static func last(_ titleId: String, _ season: String, _ episode: String, _ db: Database) throws -> Viewing? {
        try rows(titleId, season, episode, db).max { $0.endedAt < $1.endedAt }
    }

    private static func save(_ viewing: Viewing, _ db: Database) throws {
        try Viewing.upsert { Viewing.Draft(viewing) }.execute(db)
    }
}
