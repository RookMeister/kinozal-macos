import Alamofire
import Defaults
import Foundation
import Synchronization

extension ImportTurns: Defaults.Serializable {}

extension Defaults.Keys {
    /// Of this Mac, not of an account: the site counts them all together.
    static let importTurns = Key<ImportTurns>("import_turns", default: ImportTurns())
    /// It has begun to go this way: what an earlier build was in the middle of doesn't go on by itself.
    static let importGateBegun = Key<Bool>("import_gate_begun", default: false)
}

/// Whose requests they are. Made its own with `$current`: the requests under it go through `ImportGate`, and hear of a
/// refusal without the app asking to sign in.
struct ImportPacer: Sendable {
    enum Kind: Sendable {
        /// The check and the sending: waits for its breaks.
        case run
        /// A person waits for it. The run stands aside meanwhile.
        case window
        /// What «История» and «Итоги» look up by themselves.
        case quiet
    }

    @TaskLocal static var current: ImportPacer?

    let kind: Kind
    /// While it waits, and why; nil: it goes. false: it's not to wait any longer.
    var waits: @Sendable (Date?, ImportPace.Reason?) async -> Bool = { _, _ in true }
    private let count = Count()

    init(_ kind: Kind, waits: @escaping @Sendable (Date?, ImportPace.Reason?) async -> Bool = { _, _ in true }) { (self.kind, self.waits) = (kind, waits) }

    private final class Count: Sendable { let value = Mutex(0) }

    /// How many it has asked for.
    var asked: Int { count.value.withLock { $0 } }

    func paced<T>(_ work: () async throws -> T) async throws -> T {
        try await ImportGate.shared.enter(self)
        count.value.withLock { $0 += 1 }
        do {
            let answer = try await work()
            await ImportGate.shared.leave(nil)
            return answer
        } catch {
            await ImportGate.shared.leave(error)
            throw error
        }
    }
}

/// All the import's requests go through here, one at a time, and are counted together. The rules: `ImportTurns`.
actor ImportGate {
    static let shared = ImportGate()

    private var isBusy = false
    private var windows = 0
    /// The person asked for it after a refusal: one request goes, and what it brings decides.
    private var isPressed = false

    /// Goes on after a refusal. After «Доступ запрещён» one ordinary request tells first whether the site is open. false: it's still closed.
    func press() async -> Bool {
        if !SiteAccess.isOpen {
            Defaults[.importTurns].asked(now: .now)
            guard await SiteAccess.retry() else { return false }
        }
        guard Self.canPress else { return false }
        isPressed = true
        return true
    }

    func unpress() { isPressed = false }

    /// It's no use before that.
    nonisolated static var canPress: Bool { Defaults[.importTurns].opens.map { $0 <= .now } ?? true }
    /// Nothing was refused, so no press is needed.
    nonisolated static var isOpen: Bool { SiteAccess.isOpen && !Defaults[.importTurns].isClosed }

    fileprivate func enter(_ pacer: ImportPacer) async throws {
        let gap = Double.random(in: pacer.kind == .window ? ImportPace.betweenByHand : ImportPace.between)
        while true {
            try Task.checkCancellation()
            guard SiteAccess.isOpen else { throw ImportPace.Stop(reason: .closed) }
            var (until, reason): (Date?, ImportPace.Reason?) = (nil, nil)
            if !isBusy, pacer.kind == .window || windows == 0 {
                switch Defaults[.importTurns].turn(gap: gap, isPressed: isPressed, now: .now) {
                case .go:
                    isBusy = true
                    Defaults[.importTurns].asked(now: .now)
                    guard await pacer.waits(nil, nil) else {
                        isBusy = false
                        throw CancellationError()
                    }
                    return
                case let .closed(opens): throw ImportPace.Stop(reason: .closed, until: opens)
                case let .wait(next, why):
                    // Nobody sits in front of a window for so long.
                    if pacer.kind != .run, let why { throw ImportPace.Stop(reason: why, until: next) }
                    (until, reason) = (next, why)
                }
            }
            guard await pacer.waits(until, reason) else { throw CancellationError() }
            // By the clock, in steps: a Mac that slept through it goes on at once, with one request.
            try await Task.sleep(for: .seconds(min(reason == nil ? 0.5 : 5, max(0.05, until?.timeIntervalSinceNow ?? 0.5))))
        }
    }

    fileprivate func leave(_ error: (any Error)?) {
        (isBusy, isPressed) = (false, false)
        if Self.isRefusal(error) {
            // «Доступ запрещён» is known to the whole app already.
            guard SiteAccess.isOpen else { return }
            Defaults[.importTurns].refused(retryAfter: (error as? SiteRefusal)?.retryAfter, now: .now)
        } else if error == nil || Self.isAnswer(error) {
            Defaults[.importTurns].answered(now: .now)
        }
    }

    nonisolated static func isRefusal(_ error: (any Error)?) -> Bool {
        if error is SiteRefusal { return true }
        return switch error as? VideoLibError {
        case .mirrorBanned, .accessClosed: true
        default: false
        }
    }

    /// The site did answer, though not with what it should.
    private static func isAnswer(_ error: (any Error)?) -> Bool {
        if let error = error as? VideoLibError {
            if case .siteNotConfigured = error { return false }
            return true
        }
        return error?.asAFError?.responseCode.map { $0 < 500 } ?? false
    }

    // MARK: Windows

    /// For a person who waits in a window. `isPressed`: a button was pressed for it; what a window looks up by itself
    /// doesn't try a site that has refused.
    @MainActor
    static func byHand<T>(isPressed: Bool, _ work: @MainActor () async throws -> T) async throws -> T {
        if isPressed, !isOpen, await !shared.press() { throw ImportPace.Stop(reason: .closed, until: Defaults[.importTurns].opens) }
        await shared.open(1)
        do {
            let answer = try await ImportPacer.$current.withValue(ImportPacer(.window)) { try await work() }
            await shared.open(-1)
            return answer
        } catch {
            await shared.open(-1)
            throw error
        }
    }

    private func open(_ more: Int) {
        windows += more
        if windows == 0 { isPressed = false }
    }

    /// Why nothing came, for a window; nil: just no answer.
    nonisolated static func why(_ error: any Error) -> String? {
        if isRefusal(error) || (error as? ImportPace.Stop)?.reason == .closed { return closedText }
        guard let stop = error as? ImportPace.Stop else { return nil }
        return ImportText.later(stop.reason, until: stop.until, now: .now)
    }

    /// nil: it's open.
    nonisolated static var closedText: String? {
        if let ban = Defaults[.siteBan] { return ImportText.banned(ban.number) }
        return Defaults[.importTurns].opens.map { ImportText.closed(until: $0, now: .now) }
    }
}
