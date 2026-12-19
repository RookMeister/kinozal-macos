import Foundation
import Network
import Synchronization

/// Whether this Mac is online, and sending what was watched offline once it is again (see `SiteMarks`, `MyShowsScrobbler`).
final class Connectivity: Sendable {
    static let shared = Connectivity()

    private let monitor = NWPathMonitor()
    private let offline = Mutex(false)

    /// No network at all (the site itself may still not answer when there is one).
    var isOffline: Bool { offline.withLock { $0 } }

    /// Called once, at launch. The first report comes at once, so marks left from the last run go out then.
    func start() {
        monitor.pathUpdateHandler = { [self] path in
            let isOffline = path.status != .satisfied
            offline.withLock { $0 = isOffline }
            guard !isOffline else { return }
            Task {
                // The network is up a moment before names resolve.
                try? await Task.sleep(for: .seconds(2))
                await Self.sendWaitingMarks()
            }
        }
        monitor.start(queue: DispatchQueue(label: "connectivity"))

        // Online, but the site or MyShows didn't answer then: every few minutes while something is waiting.
        Task.detached(priority: .utility) { [self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                if !isOffline { await Self.sendWaitingMarks() }
            }
        }
    }

    private static func sendWaitingMarks() async {
        async let site: Void = SiteMarks.shared.flush()
        async let myShows: Void = MyShowsScrobbler.shared.flush()
        _ = await (site, myShows)
        // After the places: the site ticks only what it has heard of.
        await SiteWatchedQueue.shared.flush()
    }
}
