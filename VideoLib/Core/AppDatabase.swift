import Foundation
import SQLiteData

/// Where the history is kept, and every change its tables have been through.
enum AppDatabase {
    @MainActor
    static func open() -> any DatabaseWriter {
        #if DEBUG
            // A file of its own: eraseDatabaseOnSchemaChange below must never touch the installed app's places (it
            // lives in the same container).
            let path = try? Const.dbPath.replacingOccurrences(of: ".db", with: "-debug.db")
        #else
            let path = try? Const.dbPath
        #endif

        if let path {
            do {
                return try migrated(at: path)
            } catch {
                if HistoryTrouble.needsNew((error as? DatabaseError)?.resultCode.rawValue),
                   let file = URL(string: path), let aside = HistoryTrouble.putAside(file)
                {
                    AppUI.shared.historyTrouble = .replaced(aside)
                    if let fresh = try? migrated(at: path) { return fresh }
                }
            }
        }

        if AppUI.shared.historyTrouble == nil { AppUI.shared.historyTrouble = .unavailable }
        let temporary = FileManager.default.temporaryDirectory.appending(path: "KinoZal-\(UUID().uuidString).db")
        return try! migrated(at: temporary.absoluteString)
    }

    static func migrated(at path: String) throws -> any DatabaseWriter {
        let database = try defaultDatabase(path: path)

        var migrator = DatabaseMigrator()

        #if DEBUG
            migrator.eraseDatabaseOnSchemaChange = true
        #endif

        migrator.registerMigration("v1") { db in
            try db.create(table: "player_positions", options: [.ifNotExists, .strict]) { t in
                t.column("id", .text).notNull()
                t.column("acting", .text).notNull()
                t.column("season", .text).notNull()
                t.column("episode", .text).notNull()
                t.column("position", .real).notNull()
                t.primaryKey(["id", "acting", "season", "episode"])
            }

            try db.create(table: "select_positions", options: [.ifNotExists, .strict]) { t in
                t.column("id", .text).notNull()
                t.column("acting", .text).notNull()
                t.column("season", .text)
                t.column("episode", .text)
                t.column("subtitles", .text)
                t.primaryKey(["id"])
            }
        }

        // Each title's and episode's real length (for progress bars and «Осталось N мин»), and what was last played.
        migrator.registerMigration("v2") { db in
            try db.alter(table: "player_positions") { t in
                t.add(column: "duration", .real)
            }

            try db.create(table: "watch_history", options: [.ifNotExists, .strict]) { t in
                t.column("id", .text).notNull().primaryKey()
                t.column("acting", .text).notNull()
                t.column("season", .text).notNull()
                t.column("episode", .text).notNull()
                t.column("position", .real).notNull()
                t.column("duration", .real).notNull()
                t.column("updatedAt", .real).notNull()
            }
        }

        // The journal of viewings («История»).
        migrator.registerMigration("v3") { db in
            try db.create(table: "viewings", options: [.ifNotExists, .strict]) { t in
                t.column("id", .text).notNull().primaryKey()
                t.column("titleId", .text).notNull()
                t.column("path", .text).notNull()
                t.column("name", .text).notNull()
                t.column("poster", .text).notNull()
                t.column("acting", .text).notNull()
                t.column("voice", .text).notNull()
                t.column("season", .text).notNull()
                t.column("episode", .text).notNull()
                t.column("startedAt", .real)
                t.column("endedAt", .real).notNull()
                t.column("position", .real).notNull()
                t.column("duration", .real).notNull()
                t.column("finished", .integer).notNull()
                t.column("source", .text).notNull()
                t.column("isDeleted", .integer).notNull()
            }
            try db.create(index: "viewings_item", on: "viewings", columns: ["titleId", "season", "episode"], ifNotExists: true)
        }

        // Where things were left and what was played last come from the journal: the two former tables move into it. They
        // stay as they were, unused, in case of going back to an earlier version.
        migrator.registerMigration("v4") { db in
            let columns = "(id, titleId, path, name, poster, acting, voice, season, episode, startedAt, endedAt, position, duration, finished, source, isDeleted)"
            func move(_ table: String, id: String, endedAt: String) throws {
                try db.execute(sql: """
                INSERT OR IGNORE INTO viewings \(columns)
                SELECT \(id), old.id, '', '', '', old.acting, '', old.season, old.episode, NULL, \(endedAt),
                    CASE WHEN old.position >= 1e300 THEN COALESCE(old.duration, 0.0) ELSE old.position END,
                    COALESCE(old.duration, 0.0), old.position >= 1e300, 'place', 0
                FROM \(table) old
                WHERE NOT EXISTS (
                    SELECT 1 FROM viewings v
                    WHERE v.titleId = old.id AND v.season = old.season AND v.episode = old.episode AND v.acting = old.acting AND v.source != 'site'
                )
                """)
            }
            try move("watch_history", id: "'last|' || old.id", endedAt: "old.updatedAt")
            try move("player_positions", id: "'place|' || old.id || '|' || old.acting || '|' || old.season || '|' || old.episode", endedAt: "0.0")
        }

        // A history for each of the site's accounts (see `AccountShelf`).
        migrator.registerMigration("accounts") { db in
            try db.execute(sql: AccountShelf.schema)
        }

        // What was imported from MyShows, apart from the journal, and its shelf.
        migrator.registerMigration("imports") { db in
            try db.execute(sql: AccountShelf.importSchema)
        }

        // The import is gone; what was added by it is in «История» as it is, and the tables above are no longer read.
        migrator.registerMigration("past") { db in
            try db.execute(sql: AccountShelf.pastSchema)
        }

        // What the other devices have and what they haven't yet (see `HistorySync`).
        migrator.registerMigration("sync") { db in
            try db.execute(sql: SyncJournal.schema)
        }

        try migrator.migrate(database)

        return database
    }
}
