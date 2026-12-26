import Defaults
import Dependencies
import Foundation
import GRDB
import SQLiteData

extension Defaults.Keys {
    /// The site account the history on this Mac is of now, by its number: the one signed in, or the last one that was.
    static let historyAccount = Key<String?>("history_account", default: nil)
    /// The first one there was: its MyShows token stays in the file it has always been in.
    static let firstAccount = Key<String?>("first_account", default: nil)
}

/// Keeps the site's accounts apart (see `AccountShelf`): signing in to another one puts the last one's history, lists and
/// unsent marks away, and they're back once it signs in again. Signing out changes nothing here.
enum SiteAccount {
    /// What goes with the history. The rest (the downloaded files, how the app is set up) is this Mac's.
    private static let kept: [Defaults.Keys] = [
        .siteList, .siteListAt, .waitingTicks, .tickTries, .sentMarks, .untickedFilms, .removedTitles,
        .placesForgottenAt, .viewingsClearedAt, .historyEdits, .waitingSiteMarks, .waitingMyShowsMarks, .watchingOverrides,
        .releaseReminders, .recentSearches,
    ] + formerOfSiteList + ["import_links", "import_parts", "import_period", "import_excluded", "opened_pages", "late_marks"].map { Defaults.Key<Bool?>($0) }
    /// Those of them that are about the site's own list: of no use to another account.
    private static let ofSiteList: [Defaults.Keys] = [
        .siteList, .siteListAt, .waitingTicks, .tickTries, .sentMarks, .untickedFilms, .waitingSiteMarks,
    ] + formerOfSiteList
    /// Of the import earlier builds had: nothing reads them, they only stay with their account.
    private static let formerOfSiteList: [Defaults.Keys] = ["synced_imports", "sent_imports", "added_imports", "import_pageless", "import_sending_ended", "import_answers"].map { Defaults.Key<Bool?>($0) }
    /// Asked for or worked out again.
    private static let passing: [Defaults.Keys] = [.titleMarks, .seenReleases, .siteProfile, .siteProfileCheckedAt, .isUserPremium]

    /// The account the site's cookies are of.
    static var signedIn: String? { signedIn(at: Defaults[.mirror]) }

    static func signedIn(at mirror: URL) -> String? {
        let id = HTTPCookieStorage.shared.cookies(for: mirror)?.first { $0.name == "dle_user_id" }?.value
        return id.flatMap { ["", "0", "deleted"].contains($0) ? nil : $0 }
    }

    /// The site still answers for this account, and the history here is its own: otherwise what it says isn't kept, and
    /// nothing is sent to it.
    static func isCurrent(_ account: String?) -> Bool {
        account != nil && account == signedIn && account == Defaults[.historyAccount]
    }

    static func active(_ db: Database) throws -> String? {
        try String.fetchOne(db, sql: AccountShelf.active)
    }

    /// At launch, before anything reads the history.
    static func start(_ database: any DatabaseWriter) {
        // Quit between the two halves of a change: the settings follow the history.
        if let known = Defaults[.historyAccount],
           let owner = try? database.read({ db in try active(db) }), owner != known
        {
            apply(try? database.read { db in try settings(of: owner, db) }, of: owner)
        }
        // A new database in place of a damaged one is the same account's: else what the site knows wouldn't get into it.
        if let known = Defaults[.historyAccount] {
            try? database.write { db in
                if try active(db) == nil { try run(AccountShelf.activate(known), db) }
            }
        }
        guard Defaults[.isLoggedIn], let account = signedIn, account != Defaults[.historyAccount] else { return }
        guard let outcome = try? database.write({ db in try change(to: account, siteList: ids(Defaults[.siteList]), db) }) else { return }
        finish(outcome, account)
    }

    private static func ids(_ list: [MovieWatchLater]) -> Set<String> { Set(list.compactMap(\.watchLaterId.id)) }

    /// Signed in: before the app hears of it, so nothing of this account gets into another's history.
    @MainActor
    static func enter(_ account: String) async {
        guard account != Defaults[.historyAccount] else { return }
        if Defaults[.historyAccount] != nil {
            await ViewingLog.recordPlaying()
            await MyShowsScrobbler.shared.leaveAccount()
        }
        @Dependency(\.defaultDatabase) var database
        // The kept list is of the one signed in before: whose the history is will be seen by this one's own.
        guard let outcome = try? await database.write({ db in try change(to: account, siteList: [], db) }) else { return }
        finish(outcome, account)
        switch outcome {
        // Nothing was watched here before; the kept list is another's.
        case .claimed:
            for key in ofSiteList { key.suite.removeObject(forKey: key.name) }
        // What it plays was the last account's; where it stopped is kept there.
        case .swapped:
            ViewingLog.isPlaying(nil)
            Windows.player.window?.close()
        }
    }

    private enum Change: Sendable {
        /// What's here is its own.
        case claimed
        /// The settings it left with, if it has been here.
        case swapped(Data?)
    }

    private static func change(to account: String, siteList: Set<String>, _ db: Database) throws -> Change {
        // A new database in place of a damaged one doesn't know whose the settings are.
        var old: String? = try active(db)
        if old == nil { old = Defaults[.historyAccount] }
        // From before accounts were told apart, and maybe not this one's: put away until its owner's list comes.
        if old == nil {
            let titles = try Set(String.fetchAll(db, sql: AccountShelf.titles))
            if !AccountShelf.isOwn(titles, siteList: siteList) { old = AccountShelf.unclaimed }
        }
        guard let old, old != account else {
            try run(AccountShelf.activate(account), db)
            return .claimed
        }
        try run(AccountShelf.activate(old), db)
        try db.execute(sql: "UPDATE accounts SET settings = ? WHERE id = ?", arguments: [saved(), old])
        try run(AccountShelf.swap(from: old, to: account), db)
        return .swapped(try settings(of: account, db))
    }

    private static func settings(of account: String, _ db: Database) throws -> Data? {
        try Data.fetchOne(db, sql: "SELECT settings FROM accounts WHERE id = ? AND settings IS NOT NULL", arguments: [account])
    }

    private static func finish(_ change: Change, _ account: String) {
        switch change {
        case .claimed:
            Defaults[.historyAccount] = account
            if Defaults[.firstAccount] == nil { Defaults[.firstAccount] = account }
        case let .swapped(settings): apply(settings, of: account)
        }
    }

    // MARK: The history from before accounts

    /// How many titles it has, while no account has taken it.
    static func unclaimed() async -> Int {
        @Dependency(\.defaultDatabase) var database
        return (try? await database.read { db in try Int.fetchOne(db, sql: AccountShelf.unclaimedTitles) }) ?? 0
    }

    /// The account's list has just come from the site: it takes that history if it's its own, and nothing is asked.
    static func claim(by list: [MovieWatchLater], of account: String?) async {
        let siteList = ids(list)
        await claim(of: account) { db in
            let titles = try Set(String.fetchAll(db, sql: AccountShelf.shelvedTitles))
            return !titles.isEmpty && AccountShelf.isOwn(titles, siteList: siteList)
        }
    }

    /// The signed-in account says it's its own (in the settings, when its list doesn't tell).
    static func claim() async {
        await claim(of: Defaults[.historyAccount]) { _ in true }
    }

    private static func claim(of account: String?, if isOwn: @escaping @Sendable (Database) throws -> Bool) async {
        @Dependency(\.defaultDatabase) var database
        guard let account else { return }
        let old = try? await database.write { db -> Data? in
            guard try active(db) == account, try isOwn(db) else { return nil }
            let old = try settings(of: AccountShelf.unclaimed, db)
            try run(AccountShelf.claim, db)
            return old
        }
        guard let old, let values = try? PropertyListSerialization.propertyList(from: old, format: nil) as? [String: Any] else { return }
        for key in kept where !ofSiteList.contains(key) {
            guard let value = values[key.name] else { continue }
            key.suite.set(joined(key.suite.object(forKey: key.name), value), forKey: key.name)
        }
        if Defaults[.firstAccount] == nil { Defaults[.firstAccount] = account }
    }

    /// The account's own, and what the other has besides.
    private static func joined(_ own: Any?, _ other: Any) -> Any {
        switch (own, other) {
        case let (own as [String: Any], other as [String: Any]): own.merging(other) { own, _ in own }
        case let (own as [Any], other as [Any]): own + other.filter { !(own as NSArray).contains($0) }
        default: own ?? other
        }
    }

    // MARK: Settings

    private static func run(_ steps: [AccountShelf.Step], _ db: Database) throws {
        for step in steps { try db.execute(sql: step.sql, arguments: StatementArguments(step.accounts)) }
    }

    private static func saved() throws -> Data {
        var values: [String: Any] = [:]
        for key in kept { values[key.name] = key.suite.object(forKey: key.name) }
        return try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
    }

    /// The number goes last: until it's there, the next launch does this again.
    private static func apply(_ data: Data?, of account: String) {
        let values = data.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:]
        for key in kept {
            if let value = values[key.name] { key.suite.set(value, forKey: key.name) } else { key.suite.removeObject(forKey: key.name) }
        }
        for key in passing { key.suite.removeObject(forKey: key.name) }
        SiteList.forget()
        Defaults[.historyAccount] = account
    }
}
