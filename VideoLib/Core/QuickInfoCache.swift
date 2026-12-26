import Defaults
import Foundation

/// КиноЗал: what the cards beside the posters say, kept between launches (unless the cache is off or in memory only):
/// the site is asked about a title once a week at most.
@MainActor
final class QuickInfoCache {
    static let shared = QuickInfoCache()

    private struct Entry: Codable, Sendable {
        let info: QuickInfo
        let savedAt: Date
    }

    private static let lifetime: TimeInterval = 7 * 24 * 60 * 60
    private static let limit = 500
    nonisolated private static let file = URL.cachesDirectory.appending(path: "quick-info.json")

    private var entries: [String: Entry] = [:]
    private var saving: Task<Void, Never>?
    private let reading: Task<[String: Entry], Never>

    private var keepsOnDisk: Bool { [.disk, .all].contains(Defaults[.cache]) }

    private init() {
        reading = Task.detached(priority: .utility) {
            (try? JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: Self.file))) ?? [:]
        }
        Task {
            let saved = await reading.value
            guard keepsOnDisk else { return }
            entries.merge(saved) { current, _ in current }
        }
    }

    subscript(id: String) -> QuickInfo? {
        guard let entry = entries[id], Date.now.timeIntervalSince(entry.savedAt) < Self.lifetime else { return nil }
        return entry.info
    }

    func save(_ info: QuickInfo, for id: String) {
        TitleGenres.save(TitleGenres.genres(info), of: id)
        entries[id] = Entry(info: info, savedAt: .now)
        if entries.count > Self.limit, let oldest = entries.min(by: { $0.value.savedAt < $1.value.savedAt })?.key {
            entries[oldest] = nil
        }
        guard keepsOnDisk else { return }
        // Several in a row are written once.
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            let entries = entries
            await Task.detached(priority: .utility) {
                try? JSONEncoder().encode(entries).write(to: Self.file, options: .atomic)
            }.value
        }
    }

    func clear() {
        saving?.cancel()
        entries = [:]
        try? FileManager.default.removeItem(at: Self.file)
    }
}
