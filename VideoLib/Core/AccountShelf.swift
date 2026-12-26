import Foundation

/// Each site account has a history of its own. The tables the app reads (`viewings`, `select_positions`) always hold that
/// of the account signed in last; the others' lie on a shelf beside them, and signing in to another account swaps the
/// two. Free of the database library, so `scripts/tests` can run it.
enum AccountShelf {
    /// One statement; its `?` are account numbers.
    struct Step: Sendable {
        let sql: String
        var accounts: [String] = []
    }

    /// The columns of what's shelved, as in the tables themselves: a column added there is added here and on the shelf.
    private static let tables: [(name: String, columns: String)] = [
        ("viewings", "id, titleId, path, name, poster, acting, voice, season, episode, startedAt, endedAt, position, duration, finished, source, isDeleted"),
        ("select_positions", "id, acting, season, episode, subtitles"),
        ("past_viewings", "id, titleId, path, name, fileName, poster, isSeries, season, episode, caption, endedAt, isSiteDay, minutes, standing"),
        // No longer read, each account's own still.
        ("imported_titles", #"id, isSeries, name, status, rating, minutes, "left", day, titleId, path, poster, sync, sitePlace, keptPlace"#),
        ("imported_episodes", "id, title, season, episode, name, day, rating"),
    ]

    /// The migration «accounts». An earlier version of the app doesn't look at these tables.
    static let schema = """
    CREATE TABLE accounts (
        id TEXT NOT NULL PRIMARY KEY,
        isActive INTEGER NOT NULL,
        settings BLOB
    ) STRICT;
    CREATE TABLE shelved_viewings (
        account TEXT NOT NULL,
        id TEXT NOT NULL,
        titleId TEXT NOT NULL,
        path TEXT NOT NULL,
        name TEXT NOT NULL,
        poster TEXT NOT NULL,
        acting TEXT NOT NULL,
        voice TEXT NOT NULL,
        season TEXT NOT NULL,
        episode TEXT NOT NULL,
        startedAt REAL,
        endedAt REAL NOT NULL,
        position REAL NOT NULL,
        duration REAL NOT NULL,
        finished INTEGER NOT NULL,
        source TEXT NOT NULL,
        isDeleted INTEGER NOT NULL,
        PRIMARY KEY (account, id)
    ) STRICT;
    CREATE TABLE shelved_select_positions (
        account TEXT NOT NULL,
        id TEXT NOT NULL,
        acting TEXT NOT NULL,
        season TEXT,
        episode TEXT,
        subtitles TEXT,
        PRIMARY KEY (account, id)
    ) STRICT;
    """

    /// The migration «imports»: what came from MyShows, how it went with this account's list on the site, and the shelf
    /// for both.
    static let importSchema = """
    CREATE TABLE imported_titles (
        id TEXT NOT NULL PRIMARY KEY,
        isSeries INTEGER NOT NULL,
        name TEXT NOT NULL,
        status TEXT NOT NULL,
        rating REAL,
        minutes REAL NOT NULL,
        "left" INTEGER,
        day TEXT NOT NULL,
        titleId TEXT NOT NULL,
        path TEXT NOT NULL,
        poster TEXT NOT NULL,
        sync TEXT NOT NULL,
        sitePlace TEXT NOT NULL,
        keptPlace TEXT NOT NULL
    ) STRICT;
    CREATE TABLE imported_episodes (
        id TEXT NOT NULL PRIMARY KEY,
        title TEXT NOT NULL,
        season TEXT NOT NULL,
        episode TEXT NOT NULL,
        name TEXT NOT NULL,
        day TEXT NOT NULL,
        rating REAL
    ) STRICT;
    CREATE TABLE shelved_imported_titles (
        account TEXT NOT NULL,
        id TEXT NOT NULL,
        isSeries INTEGER NOT NULL,
        name TEXT NOT NULL,
        status TEXT NOT NULL,
        rating REAL,
        minutes REAL NOT NULL,
        "left" INTEGER,
        day TEXT NOT NULL,
        titleId TEXT NOT NULL,
        path TEXT NOT NULL,
        poster TEXT NOT NULL,
        sync TEXT NOT NULL,
        sitePlace TEXT NOT NULL,
        keptPlace TEXT NOT NULL,
        PRIMARY KEY (account, id)
    ) STRICT;
    CREATE TABLE shelved_imported_episodes (
        account TEXT NOT NULL,
        id TEXT NOT NULL,
        title TEXT NOT NULL,
        season TEXT NOT NULL,
        episode TEXT NOT NULL,
        name TEXT NOT NULL,
        day TEXT NOT NULL,
        rating REAL,
        PRIMARY KEY (account, id)
    ) STRICT;
    """

    /// The migration «past»: the viewings from a file (see `PastViewing`), and their shelf.
    static let pastSchema = ["past_viewings (id TEXT NOT NULL PRIMARY KEY,", "shelved_past_viewings (account TEXT NOT NULL, id TEXT NOT NULL,"].map { start in
        """
        CREATE TABLE \(start)
            titleId TEXT NOT NULL,
            path TEXT NOT NULL,
            name TEXT NOT NULL,
            fileName TEXT NOT NULL,
            poster TEXT NOT NULL,
            isSeries INTEGER NOT NULL,
            season TEXT NOT NULL,
            episode TEXT NOT NULL,
            caption TEXT NOT NULL,
            endedAt REAL NOT NULL,
            isSiteDay INTEGER NOT NULL,
            minutes REAL NOT NULL,
            standing TEXT NOT NULL\(start.hasPrefix("shelved") ? ",\n    PRIMARY KEY (account, id)" : "")
        ) STRICT;
        """
    }.joined(separator: "\n")

    /// The titles other accounts have: «Очистить» leaves what's known of them.
    static let othersTitles = "SELECT titleId FROM shelved_viewings UNION SELECT titleId FROM shelved_past_viewings"

    static let active = "SELECT id FROM accounts WHERE isActive"

    /// The shelf of the history from before accounts were told apart, until one of them takes it.
    static let unclaimed = ""

    /// Whether that history is surely the signed-in account's: at least half its titles are in the account's list on the
    /// site. If not (signed in to another one since, say), it waits on its shelf for the account whose list has them.
    static func isOwn(_ titles: Set<String>, siteList: Set<String>) -> Bool {
        titles.intersection(siteList).count * 2 >= titles.count
    }

    static let titles = "SELECT DISTINCT titleId FROM viewings WHERE NOT isDeleted"
    static let shelvedTitles = "SELECT DISTINCT titleId FROM shelved_viewings WHERE account = '' AND NOT isDeleted AND source != 'place'"
    static let unclaimedTitles = "SELECT COUNT(DISTINCT titleId) FROM shelved_viewings WHERE account = '' AND NOT isDeleted AND source != 'place'"

    /// The signed-in account takes the unclaimed history, beside what it has by now: of the same film or episode, a line
    /// from the site's list gives way.
    static let claim: [Step] = [
        Step(sql: """
        DELETE FROM viewings WHERE source = 'site' AND EXISTS (
            SELECT 1 FROM shelved_viewings old
            WHERE old.account = '' AND old.titleId = viewings.titleId AND old.season = viewings.season AND old.episode = viewings.episode AND old.source != 'place'
        )
        """),
    ] + tables.flatMap { table, columns in
        [
            Step(sql: "INSERT OR IGNORE INTO \(table) (\(columns)) SELECT \(columns) FROM shelved_\(table) WHERE account = ?", accounts: [unclaimed]),
            Step(sql: "DELETE FROM shelved_\(table) WHERE account = ?", accounts: [unclaimed]),
        ]
    } + [Step(sql: "DELETE FROM accounts WHERE id = ?", accounts: [unclaimed])]

    /// Whose the tables are now.
    static func activate(_ account: String) -> [Step] {
        [
            Step(sql: "UPDATE accounts SET isActive = 0"),
            Step(sql: "INSERT INTO accounts (id, isActive) VALUES (?, 1) ON CONFLICT (id) DO UPDATE SET isActive = 1", accounts: [account]),
        ]
    }

    /// One's history goes on the shelf, the other's comes off it (none yet: the tables are left empty). All in one
    /// transaction.
    static func swap(from old: String, to new: String) -> [Step] {
        guard old != new else { return [] }
        return tables.flatMap { table, columns in
            [
                Step(sql: "DELETE FROM shelved_\(table) WHERE account = ?", accounts: [old]),
                Step(sql: "INSERT INTO shelved_\(table) (account, \(columns)) SELECT ?, \(columns) FROM \(table)", accounts: [old]),
                Step(sql: "DELETE FROM \(table)"),
                Step(sql: "INSERT INTO \(table) (\(columns)) SELECT \(columns) FROM shelved_\(table) WHERE account = ?", accounts: [new]),
                Step(sql: "DELETE FROM shelved_\(table) WHERE account = ?", accounts: [new]),
            ]
        } + activate(new)
    }
}
