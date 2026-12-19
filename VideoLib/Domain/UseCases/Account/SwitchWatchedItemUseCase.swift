import Dependencies

/// «Отметить как просмотренное» on a card, or the mark taken back: in the journal for a film, and the title's tick.
struct SwitchWatchedItemUseCase {
    func callAsFunction(item: MovieWatchLater) async throws -> Bool {
        guard let id = item.watchLaterId.id else { return false }
        let watched = !item.watched
        if !item.isSeries { await ViewingLog.markFilm(item, id: id, watched: watched) }
        _ = await SiteWatchedQueue.shared.run { await WatchLibrary.tick(id, watched) }
        return true
    }
}

extension SwitchWatchedItemUseCase: DependencyKey {
    static let liveValue = Self()
}

extension DependencyValues {
    var switchWatchedItemUseCase: SwitchWatchedItemUseCase {
        get { self[SwitchWatchedItemUseCase.self] }
        set { self[SwitchWatchedItemUseCase.self] = newValue }
    }
}
