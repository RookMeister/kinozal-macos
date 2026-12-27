import Foundation

/// What the history sends to the other devices and takes from them, as SQL. Each viewing (and each thing put right by hand)
/// is a record of its own: it has a time of its last change, and of two changes the later one stands. Free of the database
/// library, so `scripts/tests` can run it.
enum SyncJournal {
    /// One statement; its `?` are `values`.
    struct Step: Sendable {
        let sql: String
        var values: [String] = []
    }

    /// The migration «sync». `sync_records`: every record as it was when last looked at, so whatever changed since is seen,
    /// whoever changed it. Each account's are kept apart by its number, so they need no shelf.
    static let schema = """
    CREATE TABLE sync_records (
        account TEXT NOT NULL,
        kind TEXT NOT NULL,
        id TEXT NOT NULL,
        stamp INTEGER NOT NULL,
        content TEXT,
        waiting INTEGER NOT NULL,
        PRIMARY KEY (account, kind, id)
    ) STRICT;
    CREATE TABLE sync_places (
        account TEXT NOT NULL PRIMARY KEY,
        epoch TEXT NOT NULL,
        cursor INTEGER NOT NULL
    ) STRICT;
    """

    /// The settings that are a part of the history, each kept by a title or a line.
    enum Setting: String, CaseIterable, Sendable {
        /// `historyEdits`
        case edit
        /// `placesForgottenAt`
        case forgotten
        /// `removedTitles`
        case removed
        /// `untickedFilms`
        case unticked
    }

    private struct Table {
        let kind: String
        let name: String
        let columns: [String]
        /// When a record not seen before was made, in ms.
        let made: String
        /// Another version's words this one can't read would keep the whole history from opening: such a record isn't taken.
        var known: (column: String, words: [String])?

        /// A row as the record's content.
        var content: String { "json_object(\(columns.map { "'\($0)', t.\($0)" }.joined(separator: ", ")))" }
    }

    private static let tables = [
        Table(
            kind: "viewing", name: "viewings",
            columns: ["titleId", "path", "name", "poster", "acting", "voice", "season", "episode", "startedAt", "endedAt", "position", "duration", "finished", "source", "isDeleted"],
            made: "CAST(t.endedAt * 1000 AS INTEGER)", known: ("source", ["player", "manual", "site", "mac", "place"])
        ),
        Table(
            kind: "past", name: "past_viewings",
            columns: ["titleId", "path", "name", "fileName", "poster", "isSeries", "season", "episode", "caption", "endedAt", "isSiteDay", "minutes", "standing"],
            made: "1", known: ("standing", ["under", "over", "recap", "length"])
        ),
        // They have no time of their own: those from before the first exchange give way to any other.
        Table(
            kind: "choice", name: "select_positions", columns: ["acting", "season", "episode", "subtitles"],
            made: "CASE WHEN EXISTS (SELECT 1 FROM sync_places p WHERE p.account = a.id) THEN i.now ELSE 1 END"
        ),
    ]

    private static let active = "(SELECT id FROM accounts WHERE isActive)"

    // MARK: What changed here

    /// Notes what has changed since the last look, to be sent. A row that's gone isn't sent as deleted: the app itself
    /// never removes one, and a lost database must not take the other devices' history with it.
    /// `settings`: `{"key": {…}}`, each one's as they are now.
    static func look(settings: [Setting: String], now: Int64) -> [Step] {
        tables.map { table in
            Step(sql: """
            WITH i AS (SELECT CAST(? AS INTEGER) AS now)
            INSERT INTO sync_records (account, kind, id, stamp, content, waiting)
            SELECT a.id, '\(table.kind)', t.id,
                CASE WHEN s.id IS NULL THEN MAX(1, MIN(i.now, \(table.made))) ELSE MAX(i.now, s.stamp + 1) END,
                \(table.content), 1
            FROM \(table.name) t CROSS JOIN i CROSS JOIN \(active) a
            LEFT JOIN sync_records s ON s.account = a.id AND s.kind = '\(table.kind)' AND s.id = t.id
            WHERE s.content IS NOT \(table.content)
            ON CONFLICT (account, kind, id) DO UPDATE SET stamp = excluded.stamp, content = excluded.content, waiting = 1
            """, values: ["\(now)"])
        } + settings.sorted { $0.key.rawValue < $1.key.rawValue }.flatMap { setting, values in
            [
                Step(sql: """
                WITH i AS (SELECT CAST(? AS INTEGER) AS now, ? AS settings)
                INSERT INTO sync_records (account, kind, id, stamp, content, waiting)
                SELECT a.id, '\(setting.rawValue)', t.key,
                    CASE WHEN s.id IS NULL
                        THEN MAX(1, MIN(i.now, CAST(COALESCE(json_extract(t.value, '$.madeAt'), json_extract(t.value, '$.at'), 0) * 1000 AS INTEGER)))
                        ELSE MAX(i.now, s.stamp + 1) END,
                    t.value, 1
                FROM i CROSS JOIN json_each(i.settings) t CROSS JOIN \(active) a
                LEFT JOIN sync_records s ON s.account = a.id AND s.kind = '\(setting.rawValue)' AND s.id = t.key
                WHERE s.content IS NOT t.value
                ON CONFLICT (account, kind, id) DO UPDATE SET stamp = excluded.stamp, content = excluded.content, waiting = 1
                """, values: ["\(now)", values]),
                // Only what's put right by hand is ever taken back; the others go by their times.
                setting == .edit ? Step(sql: """
                UPDATE sync_records SET content = NULL, stamp = MAX(CAST(? AS INTEGER), stamp + 1), waiting = 1
                WHERE account = \(active) AND kind = 'edit' AND content IS NOT NULL AND id NOT IN (SELECT key FROM json_each(?))
                """, values: ["\(now)", values]) : nil,
            ].compactMap { $0 }
        }
    }

    // MARK: The exchange

    /// How many records go in one request; the server takes no more.
    static let page = 200

    /// The request, whole. The oldest go first.
    static let request = """
    SELECT json_object(
        'account', a.id,
        'after', COALESCE((SELECT cursor FROM sync_places p WHERE p.account = a.id), 0),
        'changes', (
            SELECT json_group_array(json_object('kind', kind, 'id', id, 'stamp', stamp, 'data', json(content)))
            FROM (SELECT * FROM sync_records w WHERE w.account = a.id AND waiting AND length(id) <= 250 ORDER BY stamp, kind, id LIMIT \(page))
        )
    ) FROM \(active) a
    """

    static let waiting = "SELECT COUNT(*) FROM sync_records WHERE account = \(active) AND waiting AND length(id) <= 250"

    /// The server has them, unless they have changed since.
    static func sent(_ request: String) -> Step {
        Step(sql: """
        UPDATE sync_records SET waiting = 0
        WHERE account = \(active) AND waiting AND (kind, id, stamp) IN (
            SELECT json_extract(value, '$.kind'), json_extract(value, '$.id'), json_extract(value, '$.stamp') FROM json_each(?, '$.changes')
        )
        """, values: [request])
    }

    /// The answer is taken: the next one goes on from it. If the server's database isn't the one this device last spoke to,
    /// everything is exchanged again.
    static func reached(_ cursor: String, epoch: String) -> [Step] {
        [
            Step(sql: """
            UPDATE sync_records SET waiting = 1 WHERE account = \(active)
                AND EXISTS (SELECT 1 FROM sync_places WHERE account = \(active) AND epoch != ?)
            """, values: [epoch]),
            Step(sql: """
            INSERT INTO sync_places (account, epoch, cursor) SELECT id, ?, CAST(? AS INTEGER) FROM accounts WHERE isActive
            ON CONFLICT (account) DO UPDATE SET cursor = CASE WHEN epoch = excluded.epoch THEN excluded.cursor ELSE 0 END, epoch = excluded.epoch
            """, values: [epoch, cursor]),
        ]
    }

    /// Connected to another server, or anew.
    static let forget = [Step(sql: "DELETE FROM sync_places"), Step(sql: "UPDATE sync_records SET waiting = 1")]

    /// Which records of the answer are news here, as JSON of their own: not those older than what's here, nor this
    /// device's own coming back. Two made at the same moment: the server's stands, on every device.
    static func news(_ answer: String, device: String) -> Step {
        Step(sql: """
        WITH c AS (
            SELECT key AS place, value AS record, json_extract(value, '$.kind') AS kind, json_extract(value, '$.id') AS id,
                json_extract(value, '$.stamp') AS stamp, json_extract(value, '$.device') AS device
            FROM json_each(?, '$.changes')
        )
        SELECT c.record FROM c
        LEFT JOIN sync_records s ON s.account = \(active) AND s.kind = c.kind AND s.id = c.id
        WHERE s.id IS NULL OR c.stamp > s.stamp OR (c.stamp = s.stamp AND c.device != ?)
        ORDER BY c.place
        """, values: [answer, device])
    }

    /// One of them into its table; nil: it's of a setting, or a kind this version doesn't know.
    static func take(_ record: String, kind: String) -> Step? {
        guard let table = tables.first(where: { $0.kind == kind }) else { return nil }
        let known = table.known.map { " AND json_extract(r.data, '$.\($0.column)') IN (\($0.words.map { "'\($0)'" }.joined(separator: ", ")))" } ?? ""
        return Step(sql: """
        WITH r AS (SELECT json_extract(record, '$.id') AS id, json_extract(record, '$.data') AS data FROM (SELECT ? AS record))
        INSERT INTO \(table.name) (id, \(table.columns.joined(separator: ", ")))
        SELECT r.id, \(table.columns.map { "json_extract(r.data, '$.\($0)')" }.joined(separator: ", ")) FROM r
        WHERE r.data IS NOT NULL\(known)
        ON CONFLICT (id) DO UPDATE SET \(table.columns.map { "\($0) = excluded.\($0)" }.joined(separator: ", "))
        """, values: [record])
    }

    /// Taken: noted as it is here now, so it isn't sent back. `settings`: as in `look`, after the record got there.
    static func taken(_ record: String, kind: String, settings: String?) -> Step {
        let table = tables.first { $0.kind == kind }
        let content = table.map { "(SELECT \($0.content) FROM \($0.name) t WHERE t.id = r.id)" } ?? "(SELECT t.value FROM json_each(r.settings) t WHERE t.key = r.id)"
        return Step(sql: """
        WITH r AS (
            SELECT json_extract(record, '$.kind') AS kind, json_extract(record, '$.id') AS id, json_extract(record, '$.stamp') AS stamp, settings
            FROM (SELECT ? AS record, ? AS settings)
        )
        INSERT INTO sync_records (account, kind, id, stamp, content, waiting)
        SELECT a.id, r.kind, r.id, r.stamp, \(content), 0 FROM r CROSS JOIN \(active) a WHERE true
        ON CONFLICT (account, kind, id) DO UPDATE SET stamp = excluded.stamp, content = excluded.content, waiting = 0
        """, values: [record, settings ?? "{}"])
    }

    // MARK: The server

    /// «name.pages.dev», with or without https:// and what follows the name. Only https: the history and the key go there.
    static func server(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.hasPrefix("http://"), !text.contains(where: \.isWhitespace),
              let host = URLComponents(string: text.hasPrefix("https://") ? text : "https://" + text)?.host,
              host.contains("."), !host.hasPrefix("."), !host.hasSuffix("."), host.allSatisfy({ $0.isASCII })
        else { return nil }
        return URL(string: "https://\(host)")
    }
}
