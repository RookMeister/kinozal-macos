import Defaults
import Dependencies
import Foundation
import GRDB
import Observation

extension Defaults.Keys {
    /// This device's part of its files' names on the disk (see `HistoryFiles`).
    static let syncDevice = Key<String?>("sync_device", default: nil)
}

/// How the exchange is going, for the settings.
@Observable
@MainActor
final class SyncState {
    static let shared = SyncState()

    /// The disk the history goes through.
    struct Connection: Equatable {
        /// Until when Yandex lets the app in.
        let ends: Date
        /// For another device.
        let key: String

        fileprivate init(_ disk: YandexDisk) {
            ends = disk.ends
            key = HistoryFiles.Key(disk.code)?.shown ?? disk.code
        }
    }

    /// One that has written its history to the disk.
    struct Peer: Identifiable, Equatable {
        let id: String
        let name: String
        let changed: Date?
        let isThis: Bool
    }

    fileprivate(set) var connection = YandexDisk.saved.read().map(Connection.init)
    fileprivate(set) var peers: [Peer] = []
    /// Yandex doesn't let the app in any more: the user has to sign in again.
    fileprivate(set) var isRefused = false
    fileprivate(set) var isRunning = false
    fileprivate(set) var lastAt: Date?
    fileprivate(set) var trouble: String?
}

/// Keeps «История» and where things were left the same on the user's devices, through a disk of their own.
/// With no connection the journal is as it always was; what's missed goes later. It only writes the journal: nothing it
/// brings is told to the site or MyShows, the device it was watched on has done that.
actor HistorySync {
    static let shared = HistorySync()

    @Dependency(\.defaultDatabase) private var database

    private var disk = YandexDisk.saved.read()
    /// The files on the disk as last read or written here: each one's md5 by its name. Not kept between launches: they are
    /// few, and read anew they bring back what a lost database had.
    private var seen: [String: String] = [:]
    /// What this device's «new» file has, by the account's part of the name.
    private var gathered: [String: [String]] = [:]
    private var running: Task<Void, Never>?
    private var again = false
    private var isRefused = false

    /// Called once, at launch, after `SiteAccount.start`.
    nonisolated func start() {
        // What's changed here goes soon after; the player's place comes every ~15 s, so not at each.
        let changes = AsyncStream<Void>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            @Dependency(\.defaultDatabase) var database
            let tables = ["viewings", "past_viewings", "select_positions"].map { Table($0) as any DatabaseRegionConvertible }
            let watching = DatabaseRegionObservation(tracking: tables).start(in: database, onError: { _ in }, onChange: { _ in continuation.yield() })
            let settings = Task {
                for await _ in Defaults.updates([.historyEdits, .placesForgottenAt, .removedTitles, .untickedFilms, .releaseReminders, .watchingOverrides], initial: false) { continuation.yield() }
            }
            continuation.onTermination = { _ in
                watching.cancel()
                settings.cancel()
            }
        }
        Task.detached(priority: .utility) { [self] in
            for await _ in changes {
                try? await Task.sleep(for: .seconds(3))
                if await hasNews() { await sync() }
                try? await Task.sleep(for: .seconds(12))
            }
        }
        // What the others have.
        Task.detached(priority: .utility) { [self] in
            while !Task.isCancelled {
                await sync()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    // MARK: The exchange

    /// One at a time; asked for meanwhile, it runs once more after.
    func sync() async {
        if let running {
            again = true
            return await running.value
        }
        let task = Task {
            repeat {
                again = false
                await exchange()
            } while again
            running = nil
        }
        running = task
        await task.value
    }

    private func exchange() async {
        guard let disk, !isRefused, Defaults[.isLoggedIn], let account = Defaults[.historyAccount], !Connectivity.shared.isOffline else { return }
        show { $0.isRunning = true }
        var trouble: String?
        do {
            try await exchange(disk, account)
        } catch let failure as YandexDisk.Failure {
            trouble = failure.text
            if case .unauthorized = failure { isRefused = true }
        } catch {
            trouble = "Не удалось записать историю: \(error.localizedDescription)"
        }
        let (result, refused) = (trouble, isRefused)
        show { state in
            state.isRunning = false
            state.trouble = result
            state.isRefused = refused
            if result == nil { state.lastAt = .now }
        }
    }

    /// For the settings, in the order it's asked for. The exchange doesn't wait for it: while the app quits, the main
    /// thread itself waits for the exchange.
    private nonisolated func show(_ change: @escaping @MainActor @Sendable (SyncState) -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { change(.shared) }
        }
    }

    /// The app quits: what's new here goes to the disk now. With nothing new there's nothing to wait for.
    func finish() async {
        if await hasNews() { await sync() }
    }

    /// Reads what's new in the others' files, then writes this device's own.
    private func exchange(_ disk: YandexDisk, _ account: String) async throws {
        guard let key = HistoryFiles.Key(disk.code) else { throw YandexDisk.Failure.badKey }
        // Disconnected or signed in anew meanwhile: what's read then isn't of this connection.
        func isCurrent() -> Bool { self.disk?.token == disk.token }

        let (prefix, device) = (key.name(of: account), Self.device)
        let (all, new) = (HistoryFiles.all(prefix, device), HistoryFiles.new(prefix, device))
        let files = try await YandexDisk.files(disk.token).filter { $0.name.hasPrefix("\(prefix)-") }
        guard isCurrent() else { return }

        // Its own too: that's how a lost database gets its history back.
        var unread: YandexDisk.Failure?
        for file in files where file.md5 == nil || seen[file.name] != file.md5 {
            guard let data = try await YandexDisk.read(disk.token, file.name) else { continue }
            guard isCurrent() else { return }
            let contents: HistoryFiles.Contents
            do {
                contents = try key.open(data, name: file.name)
            } catch {
                // One that can't be read doesn't hold up the others.
                unread = error == .otherKey ? .badKey : .newerVersion
                continue
            }
            guard try await take(contents.records, account), isCurrent() else { return }
            // The list may be late: what was written since stands.
            if file.name == new { gathered[prefix] = HistoryFiles.merged(contents.records, adding: gathered[prefix] ?? []) }
            seen[file.name] = data.md5
            note(contents, changed: file.changed)
        }

        guard let waiting = try await records(account, onlyWaiting: true), isCurrent() else { return }
        let isFirst = seen[all] == nil && !files.contains { $0.name == all }
        if !waiting.isEmpty || isFirst {
            let changes = HistoryFiles.merged(gathered[prefix] ?? [], adding: waiting)
            // While another's file is unread, the whole isn't written: it would be without what's there.
            if unread == nil, isFirst || changes.count > HistoryFiles.few {
                guard let whole = try await records(account, onlyWaiting: false), isCurrent() else { return }
                // Nothing watched yet: no file.
                if !whole.isEmpty {
                    try await write(whole, all)
                    // The changes are in it now.
                    try await write([], new)
                }
            } else if !changes.isEmpty {
                try await write(changes, new)
            }
        }
        if let unread { throw unread }

        func write(_ records: [String], _ name: String) async throws {
            let contents = HistoryFiles.Contents(device: device, name: Host.current().localizedName ?? "Mac", records: records)
            let data = try key.seal(contents, name: name)
            try await disk.write(data, name)
            guard isCurrent() else { return }
            seen[name] = data.md5
            gathered[prefix] = name == new ? records : []
            try await database.write { db in
                if try SiteAccount.active(db) == account { try Self.run(SyncJournal.sent(records), db) }
            }
            note(contents, changed: .now)
        }
    }

    /// Made once, and the same for every disk: a file by another name would be another device's.
    private static var device: String {
        if let device = Defaults[.syncDevice] { return device }
        let device = UUID().uuidString.lowercased().replacing("-", with: "")
        Defaults[.syncDevice] = device
        return device
    }

    private nonisolated func note(_ contents: HistoryFiles.Contents, changed: Date?) {
        let (id, name) = (contents.device, contents.name)
        show { state in
            let known = state.peers.first { $0.id == id }
            let peer = SyncState.Peer(id: id, name: name, changed: [known?.changed, changed].compactMap { $0 }.max(), isThis: id == Defaults[.syncDevice])
            state.peers = (state.peers.filter { $0.id != id } + [peer]).sorted { ($0.isThis ? 0 : 1, $0.name) < ($1.isThis ? 0 : 1, $1.name) }
        }
    }

    /// nil: the history here is being changed for another account's.
    private func records(_ account: String, onlyWaiting: Bool) async throws -> [String]? {
        try await database.write { db in
            guard try Self.look(account, db) else { return nil }
            // What was here before the first exchange is noted by now.
            try Self.run(SyncJournal.met, db)
            return try String.fetchAll(db, sql: SyncJournal.records(onlyWaiting: onlyWaiting))
        }
    }

    /// false: the history here is being changed for another account's.
    private func take(_ records: [String], _ account: String) async throws -> Bool {
        try await database.write { db in
            guard try Self.look(account, db) else { return false }
            try Self.take(SyncJournal.news(records), db)
            return true
        }
    }

    /// Something here that the disk hasn't.
    private func hasNews() async -> Bool {
        guard disk != nil, let account = Defaults[.historyAccount] else { return false }
        return (try? await database.write { db in
            guard try Self.look(account, db) else { return false }
            return try Int.fetchOne(db, sql: SyncJournal.waiting) ?? 0 > 0
        }) ?? false
    }

    // MARK: Rows

    /// false: the history in the tables or the settings isn't this account's now (see `SiteAccount.apply`: they change one
    /// after the other).
    private static func look(_ account: String, _ db: Database) throws -> Bool {
        guard try SiteAccount.active(db) == account, Defaults[.historyAccount] == account else { return false }
        let settings = Dictionary(uniqueKeysWithValues: SyncJournal.Setting.allCases.compactMap { setting in setting.text.map { (setting, $0) } })
        guard Defaults[.historyAccount] == account else { return false }
        for step in SyncJournal.look(settings: settings, now: Int64(Date.now.timeIntervalSince1970 * 1000)) { try run(step, db) }
        return true
    }

    private static func take(_ news: SyncJournal.Step, _ db: Database) throws {
        for record in try String.fetchAll(db, sql: news.sql, arguments: StatementArguments(news.values)) {
            // One that can't be written here doesn't hold up the rest.
            try? db.inSavepoint {
                try take(record, db)
                return .commit
            }
        }
    }

    private static func take(_ record: String, _ db: Database) throws {
        struct Head: Decodable { let kind: String; let id: String }
        let data = Data(record.utf8)
        let head = try JSONDecoder().decode(Head.self, from: data)
        if let step = SyncJournal.take(record, kind: head.kind) {
            try run(step, db)
            try run(SyncJournal.taken(record, kind: head.kind, settings: nil), db)
        } else if let setting = SyncJournal.Setting(rawValue: head.kind) {
            try setting.take(head.id, data)
            try run(SyncJournal.taken(record, kind: head.kind, settings: setting.text), db)
        }
    }

    private static func run(_ step: SyncJournal.Step, _ db: Database) throws {
        try db.execute(sql: step.sql, arguments: StatementArguments(step.values))
    }

    // MARK: Connecting

    /// `key`: the one another Mac shows, or this one did before; nil makes a new one. Files that are on the disk under
    /// another key are of no concern: their names begin differently, so they are neither read nor touched.
    func connect(_ token: YandexDisk.Token, key: HistoryFiles.Key?) async throws {
        if let key {
            // Any file will do; none at all, and the key is taken as it is.
            let files = try await YandexDisk.files(token.value)
            var fits = files.isEmpty
            for file in files where !fits {
                guard let data = try await YandexDisk.read(token.value, file.name) else { continue }
                do {
                    _ = try key.open(data, name: file.name)
                    fits = true
                } catch {
                    // The key is right, only what's inside is newer.
                    fits = error == .otherVersion
                }
            }
            guard fits else { throw YandexDisk.Failure.badKey }
        }
        try await connect(token.disk(key ?? HistoryFiles.Key()))
    }

    /// Signed in again after the year: the key and the files stay as they are.
    func signInAgain(_ token: YandexDisk.Token) async throws {
        guard let key = disk.flatMap({ HistoryFiles.Key($0.code) }) else { return }
        try await connect(token.disk(key))
    }

    private func connect(_ new: YandexDisk) async throws {
        // All of the history goes to it, whatever another one has had.
        try await database.write { db in for step in SyncJournal.forget { try Self.run(step, db) } }
        guard YandexDisk.saved.write(new) else { throw CocoaError(.fileWriteUnknown) }
        disk = new
        (seen, gathered) = ([:], [:])
        isRefused = false
        await MainActor.run {
            SyncState.shared.connection = SyncState.Connection(new)
            SyncState.shared.peers = []
            SyncState.shared.trouble = nil
            SyncState.shared.isRefused = false
        }
        // The first exchange may take a while: the settings don't wait for it.
        Task { await sync() }
    }

    /// The history stays here, and on the disk for the others.
    func disconnect() async {
        disk = nil
        (seen, gathered) = ([:], [:])
        isRefused = false
        YandexDisk.saved.remove()
        await MainActor.run {
            SyncState.shared.connection = nil
            SyncState.shared.peers = []
            SyncState.shared.isRefused = false
            SyncState.shared.lastAt = nil
            SyncState.shared.trouble = nil
        }
    }
}

/// The parts of the history that are kept in the settings.
private extension SyncJournal.Setting {
    struct Moment: Codable { let at: Double }

    struct Moved: Codable {
        let at: Double
        let segment: WatchingSegment
    }

    private struct Record<Value: Decodable>: Decodable { let data: Value? }

    /// All of them as they are now. nil, if they can't be written out: none is then taken for deleted.
    var text: String? {
        switch self {
        case .edit: Self.text(Defaults[.historyEdits])
        case .forgotten: Self.text(Defaults[.placesForgottenAt].mapValues(Moment.init))
        case .removed: Self.text(Defaults[.removedTitles].mapValues(Moment.init))
        case .unticked: Self.text(Defaults[.untickedFilms].mapValues(Moment.init))
        case .reminder: Self.text(Dictionary(Defaults[.releaseReminders].compactMap { reminder in reminder.id.id.map { ($0, reminder.shared) } }, uniquingKeysWith: { first, _ in first }))
        case .moved: Self.text(Defaults[.watchingOverrides].mapValues { Moved(at: $0.date.timeIntervalSince1970, segment: $0.segment) })
        }
    }

    private static func text(_ values: some Encodable) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(values)).map { String(decoding: $0, as: UTF8.self) }
    }

    func take(_ id: String, _ record: Data) throws {
        switch self {
        case .edit:
            Defaults[.historyEdits][id] = try JSONDecoder().decode(Record<HistoryEdit>.self, from: record).data
            return
        case .reminder:
            let shared = try JSONDecoder().decode(Record<ReleaseReminder.Shared>.self, from: record).data
            Defaults[.releaseReminders] = ReleaseReminder.taking(shared, id: id, into: Defaults[.releaseReminders])
            return
        case .moved:
            let moved = try JSONDecoder().decode(Record<Moved>.self, from: record).data
            Defaults[.watchingOverrides][id] = moved.map { WatchingOverride(segment: $0.segment, date: Date(timeIntervalSince1970: $0.at)) }
            return
        case .forgotten, .removed, .unticked: break
        }
        guard let at = try JSONDecoder().decode(Record<Moment>.self, from: record).data?.at else { return }
        switch self {
        case .edit, .reminder, .moved: break
        case .forgotten: Defaults[.placesForgottenAt][id] = max(at, Defaults[.placesForgottenAt][id] ?? 0)
        case .removed:
            // On the site's list here: it's back on the lists since, or will leave them with it.
            guard !Defaults[.siteList].contains(where: { $0.watchLaterId.id == id }) else { return }
            Defaults[.removedTitles][id] = max(at, Defaults[.removedTitles][id] ?? 0)
        case .unticked: Defaults[.untickedFilms][id] = max(at, Defaults[.untickedFilms][id] ?? 0)
        }
    }
}
