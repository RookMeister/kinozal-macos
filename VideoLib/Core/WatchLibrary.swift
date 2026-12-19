import Defaults
import Dependencies
import Foundation
import SQLiteData

extension Defaults.Keys {
    /// The site's continue list as it last came, its days written out: with no connection the library is still whole.
    static let siteList = Key<[MovieWatchLater]>("site_list", default: [])
    /// «Просмотрен» set or taken back here, by the title's number, until the site has it too.
    static let waitingTicks = Key<[String: Bool]>("waiting_ticks", default: [:])
    /// Taken off the lists, and when (since 1970): back once it's watched again. The journal keeps its viewings.
    static let removedTitles = Key<[String: Double]>("removed_titles", default: [:])
}

extension MovieWatchLater: Defaults.Serializable {}

/// The library: what this Mac's journal of viewings says, the site's list filling in the rest (titles never played
/// here, how many episodes are left, years). The two are kept the same: what's watched here goes to the site, what's
/// watched, ticked or taken off there comes here. Everything that shows the lists takes them from here.
enum WatchLibrary {
    /// A title the journal has and the site's list doesn't.
    static let onlyHere = "journal"

    /// The site's list has just come: kept, and the journal takes from it what it lacks.
    static func siteCame(_ list: [MovieWatchLater], now: Date = .now) async {
        let ids = Set(list.compactMap(\.watchLaterId.id))
        // Taken off there (on the TV, say): off here. Many at once is rather a page that didn't come whole.
        let gone = Defaults[.siteList].compactMap(\.watchLaterId.id).filter { !ids.contains($0) }
        if !list.isEmpty, gone.count <= 5 {
            for id in gone { remove(id, now: now) }
        }
        for id in Defaults[.removedTitles].keys where ids.contains(id) { Defaults[.removedTitles][id] = nil }

        Defaults[.siteList] = list.map { $0.with(date: $0.day(now: now).map(text) ?? $0.date) }
        await ViewingLog.adopt(list, now: now)
    }

    /// The lists as they are now, without asking the site. Remembered for the pages (see `TitleMark`).
    static func current(now: Date = .now) async -> [MovieWatchLater] {
        @Dependency(\.defaultDatabase) var database
        let viewings = (try? await database.read { db in try Viewing.where { !$0.isDeleted }.fetchAll(db) }) ?? []
        let list = merged(
            site: Defaults[.siteList], viewings: viewings, ticks: Defaults[.waitingTicks], removed: Defaults[.removedTitles], now: now
        )
        TitleMark.save(list, now: now)
        return list
    }

    static func merged(site: [MovieWatchLater], viewings: [Viewing], ticks: [String: Bool], removed: [String: Double], now: Date) -> [MovieWatchLater] {
        let own = Dictionary(grouping: viewings.filter { $0.source != .site }, by: \.titleId)
        var lines: [(movie: MovieWatchLater, at: Double)] = []
        var seen: Set<String> = []

        for card in site {
            guard let id = card.watchLaterId.id else {
                lines.append((card, 0))
                continue
            }
            seen.insert(id)
            lines.append(line(card, id: id, own: own[id] ?? [], tick: ticks[id], now: now))
        }
        for (id, viewings) in own where !seen.contains(id) {
            lines.append(line(nil, id: id, own: viewings, tick: ticks[id], now: now))
        }

        // As the site has it: by the last day watched, the ticked ones after the rest.
        return lines.enumerated()
            .filter { _, line in
                guard let id = line.movie.watchLaterId.id, let removedAt = removed[id] else { return true }
                return line.at > removedAt
            }
            .sorted { a, b in
                if a.element.movie.watched != b.element.movie.watched { return b.element.movie.watched }
                return a.element.at != b.element.at ? a.element.at > b.element.at : a.offset < b.offset
            }
            .map(\.element.movie)
    }

    /// One of them must be there: the site's card or own viewings.
    private static func line(_ card: MovieWatchLater?, id: String, own: [Viewing], tick: Bool?, now: Date) -> (movie: MovieWatchLater, at: Double) {
        let siteDay = card?.day(now: now)
        guard let last = own.max(by: { $0.endedAt < $1.endedAt }) else {
            var card = card!
            card.watched = tick ?? card.watched
            return (card.with(date: shown(siteDay, now: now) ?? card.date), siteDay?.timeIntervalSince1970 ?? 0)
        }

        // A film played to its end here is watched, whatever the site says.
        let finishedFilm = own.filter { !$0.isSeries && $0.finished }.max { $0.endedAt < $1.endedAt }
        let place = last.isSeries ? EpisodePlace(season: last.season, episode: last.episode) : nil
        let usesOwn = LibraryRule.usesOwn(last.end, site: siteDay, samePlace: card.map { $0.place == place } ?? true)
        let at = !usesOwn ? siteDay! : last.isSeries ? last.end : (finishedFilm ?? last).end
        let watched = tick ?? (card?.watched == true || finishedFilm != nil)

        var info = card?.watchingInfo ?? last.voice
        var left = card?.buttonText
        if usesOwn, let place, card?.place != place {
            let voice = last.voice.trimmingCharacters(in: CharacterSet(charactersIn: "() "))
            info = "\(place.season) сезон \(place.episode) серия" + (voice.isEmpty ? "" : " (\(voice))")
            left = card == nil ? LibraryRule.more : LibraryRule.left(left, site: card?.place, own: place)
        }
        return (MovieWatchLater(
            watchLaterId: card?.watchLaterId ?? last.path, name: card?.name ?? last.name, cover: card?.cover ?? last.poster,
            details: card?.details ?? "", watchingInfo: info, date: shown(at, now: now) ?? "", buttonText: left,
            dataId: card?.dataId ?? onlyHere, watched: watched
        ), at.timeIntervalSince1970)
    }

    // MARK: Changes

    /// Off the lists.
    static func remove(_ id: String, now: Date = .now) {
        Defaults[.siteList].removeAll { $0.watchLaterId.id == id }
        Defaults[.waitingTicks][id] = nil
        Defaults[.removedTitles][id] = now.timeIntervalSince1970
    }

    /// «Просмотрен» on a title: here at once, then on the site, now or when it can be reached.
    static func tick(_ id: String, _ watched: Bool) async {
        Defaults[.waitingTicks][id] = watched
        _ = await current()
        await sendTicks()
    }

    /// Called one at a time, through `SiteWatchedQueue`.
    static func sendTicks() async {
        guard !Defaults[.waitingTicks].isEmpty, Defaults[.isLoggedIn], SiteAddress.isConfigured, !Connectivity.shared.isOffline else { return }
        @Dependency(\.accountRepository) var repository
        guard let list = try? await repository.getWatchingLaterMovies() else { return }
        for (id, watched) in Defaults[.waitingTicks] {
            // Not in its list yet (its place is still on the way there): later.
            guard let line = list.first(where: { $0.watchLaterId.id == id }) else { continue }
            if line.watched != watched {
                guard (try? await repository.switchWatchedItem(item: line)) == true else { continue }
            }
            if Defaults[.siteList].contains(where: { $0.watchLaterId.id == id }) {
                if let index = Defaults[.siteList].firstIndex(where: { $0.watchLaterId.id == id }) { Defaults[.siteList][index].watched = watched }
            }
            // Pressed again meanwhile: that one goes next.
            if Defaults[.waitingTicks][id] == watched { Defaults[.waitingTicks][id] = nil }
        }
    }

    // MARK: Days

    private static func text(_ day: Date) -> String {
        let parts = Calendar.current.dateComponents([.day, .month, .year], from: day)
        return String(format: "%02d-%02d-%04d", parts.day ?? 1, parts.month ?? 1, parts.year ?? 2000)
    }

    /// As the site writes it: «Сегодня», «Вчера», «12-10-2026».
    private static func shown(_ day: Date?, now: Date) -> String? {
        guard let day else { return nil }
        switch ReleaseDay.daysLeft(day, now: now) {
        case 0: return "Сегодня"
        case -1: return "Вчера"
        default: return text(day)
        }
    }
}

private extension MovieWatchLater {
    func with(date: String) -> MovieWatchLater {
        MovieWatchLater(watchLaterId: watchLaterId, name: name, cover: cover, details: details, watchingInfo: watchingInfo, date: date, buttonText: buttonText, dataId: dataId, watched: watched, id: id)
    }
}
