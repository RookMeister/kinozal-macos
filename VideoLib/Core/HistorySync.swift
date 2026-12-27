import Defaults
import Dependencies
import Foundation
import GRDB
import Observation

/// How the exchange is going, for the settings.
@Observable
@MainActor
final class SyncState {
    static let shared = SyncState()

    fileprivate(set) var address = SyncServer.saved?.address
    fileprivate(set) var isRunning = false
    fileprivate(set) var lastAt: Date?
    fileprivate(set) var trouble: String?
}

/// Keeps «История» and where things were left the same on the user's devices, through a server of their own. With no
/// connection the journal is as it always was; what's missed goes later. It only writes the journal: nothing it brings is
/// told to the site or MyShows, the device it was watched on has done that.
actor HistorySync {
    static let shared = HistorySync()

    @Dependency(\.defaultDatabase) private var database

    private var server = SyncServer.saved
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
                for await _ in Defaults.updates([.historyEdits, .placesForgottenAt, .removedTitles, .untickedFilms], initial: false) { continuation.yield() }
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
        guard let server, !isRefused, Defaults[.isLoggedIn], let account = Defaults[.historyAccount], !Connectivity.shared.isOffline else { return }
        await MainActor.run { SyncState.shared.isRunning = true }
        var trouble: String?
        do {
            var goesOn = true
            while goesOn {
                guard let request = try await request(account) else { break }
                let answer = try await server.sync(request)
                // Disconnected, or connected to another one meanwhile.
                guard self.server?.token == server.token else { break }
                goesOn = try await take(answer, of: request, account, device: server.deviceId)
            }
        } catch let failure as SyncServer.Failure {
            trouble = failure.text
            if case .unauthorized = failure { isRefused = true }
        } catch {
            trouble = "Не удалось записать историю: \(error.localizedDescription)"
        }
        let result = trouble
        await MainActor.run {
            SyncState.shared.isRunning = false
            SyncState.shared.trouble = result
            if result == nil { SyncState.shared.lastAt = .now }
        }
    }

    /// Something here that the server hasn't.
    private func hasNews() async -> Bool {
        guard server != nil, let account = Defaults[.historyAccount] else { return false }
        return (try? await database.write { db in
            guard try Self.look(account, db) else { return false }
            return try Int.fetchOne(db, sql: SyncJournal.waiting) ?? 0 > 0
        }) ?? false
    }

    /// nil: the history here is being changed for another account's.
    private func request(_ account: String) async throws -> String? {
        try await database.write { db in
            guard try Self.look(account, db) else { return nil }
            return try String.fetchOne(db, sql: SyncJournal.request)
        }
    }

    /// Whether there's more to exchange.
    private func take(_ answer: String, of request: String, _ account: String, device: String) async throws -> Bool {
        struct Answer: Decodable { let epoch: String; let cursor: Int64; let more: Bool }
        guard let head = try? JSONDecoder().decode(Answer.self, from: Data(answer.utf8)) else { throw SyncServer.Failure.strange(200) }
        return try await database.write { db in
            // What's changed here since the request is noted first: it's later than what came.
            guard try Self.look(account, db) else { return false }
            try Self.run(SyncJournal.sent(request), db)
            let news = SyncJournal.news(answer, device: device)
            for record in try String.fetchAll(db, sql: news.sql, arguments: StatementArguments(news.values)) {
                // One that can't be written here doesn't hold up the rest.
                try? db.inSavepoint {
                    try Self.take(record, db)
                    return .commit
                }
            }
            for step in SyncJournal.reached("\(head.cursor)", epoch: head.epoch) { try Self.run(step, db) }
            return try head.more || Int.fetchOne(db, sql: SyncJournal.waiting) ?? 0 > 0
        }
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

    func connect(_ address: URL, code: String, name: String) async throws {
        let new = try await SyncServer.pair(address, code: code, name: name)
        try await database.write { db in for step in SyncJournal.forget { try Self.run(step, db) } }
        guard new.save() else { throw CocoaError(.fileWriteUnknown) }
        server = new
        isRefused = false
        await MainActor.run {
            SyncState.shared.address = address
            SyncState.shared.trouble = nil
        }
        // The first exchange may take a while: the settings don't wait for it.
        Task { await sync() }
    }

    /// The history stays here, and on the server for the others.
    func disconnect() async {
        if let server { try? await server.disconnect(server.deviceId) }
        server = nil
        SyncServer.forget()
        await MainActor.run {
            SyncState.shared.address = nil
            SyncState.shared.lastAt = nil
            SyncState.shared.trouble = nil
        }
    }

    func devices() async throws -> [SyncServer.Device] { try await server?.devices() ?? [] }
    func newCode() async throws -> SyncServer.Code? { try await server?.newCode() }
    func remove(_ device: SyncServer.Device) async throws { try await server?.disconnect(device.id) }
}

/// The parts of the history that are kept in the settings.
private extension SyncJournal.Setting {
    struct Moment: Codable { let at: Double }

    private struct Record<Value: Decodable>: Decodable { let data: Value? }

    /// All of them as they are now. nil, if they can't be written out: none is then taken for deleted.
    var text: String? {
        switch self {
        case .edit: Self.text(Defaults[.historyEdits])
        case .forgotten: Self.text(Defaults[.placesForgottenAt].mapValues(Moment.init))
        case .removed: Self.text(Defaults[.removedTitles].mapValues(Moment.init))
        case .unticked: Self.text(Defaults[.untickedFilms].mapValues(Moment.init))
        }
    }

    private static func text(_ values: some Encodable) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(values)).map { String(decoding: $0, as: UTF8.self) }
    }

    func take(_ id: String, _ record: Data) throws {
        if self == .edit {
            Defaults[.historyEdits][id] = try JSONDecoder().decode(Record<HistoryEdit>.self, from: record).data
            return
        }
        guard let at = try JSONDecoder().decode(Record<Moment>.self, from: record).data?.at else { return }
        switch self {
        case .edit: break
        case .forgotten: Defaults[.placesForgottenAt][id] = max(at, Defaults[.placesForgottenAt][id] ?? 0)
        case .removed:
            // On the site's list here: it's back on the lists since, or will leave them with it.
            guard !Defaults[.siteList].contains(where: { $0.watchLaterId.id == id }) else { return }
            Defaults[.removedTitles][id] = max(at, Defaults[.removedTitles][id] ?? 0)
        case .unticked: Defaults[.untickedFilms][id] = max(at, Defaults[.untickedFilms][id] ?? 0)
        }
    }
}
