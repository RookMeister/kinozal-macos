import Defaults
import Dependencies
import Foundation
import SQLiteData

extension Defaults.Keys {
    /// The site's continue list as it last came, its days written out: with no connection the library is still whole.
    static let siteList = Key<[MovieWatchLater]>("site_list", default: [])
    /// «Просмотрен» set or taken back here, by the title's number, until the site has it too.
    static let waitingTicks = Key<[String: Bool]>("waiting_ticks", default: [:])
    /// How many times the site's list came without a title waiting for its tick.
    static let tickTries = Key<[String: Int]>("tick_tries", default: [:])
    /// When the site took a title's last place (since 1970), until its list is asked for again: the one kept is older.
    static let sentMarks = Key<[String: Double]>("sent_marks", default: [:])
    /// When the kept list was asked for (since 1970).
    static let siteListAt = Key<Double>("site_list_at", default: 0)
    /// Films whose «Просмотрен» was taken back on the site, and when: what was played here before doesn't count.
    static let untickedFilms = Key<[String: Double]>("unticked_films", default: [:])
    /// Taken off the lists, and when (since 1970): back once it's watched again. The journal keeps its viewings.
    static let removedTitles = Key<[String: Double]>("removed_titles", default: [:])
}

extension MovieWatchLater: Defaults.Serializable {}

/// The library. The site decides where you are in a title, whether it's watched and whether it's on the lists; until it
/// has heard what was watched here, this Mac does. The journal of viewings adds what the site doesn't keep: the time.
/// Everything that shows the lists takes them from here.
enum WatchLibrary {
    /// A title the journal has and the site's list doesn't.
    static let onlyHere = "journal"
    private static let mostTries = 3

    /// The titles this Mac knows better than the kept list: a place of theirs is on its way to the site, or got there
    /// since. Read from the settings each time: once for a whole list, not for each of its titles.
    static func ahead() -> Set<String> {
        Set(Defaults[.sentMarks].keys).union(Defaults[.waitingSiteMarks].map(\.acting.voiceId))
    }

    /// The site's list has just come (`asked`: when it was asked for): kept, and the journal takes from it what it
    /// lacks. false: a newer one is here already.
    @discardableResult
    static func siteCame(_ list: [MovieWatchLater], of account: String?, asked: Date, now: Date = .now) async -> Bool {
        // First, what's its own from before: the journal then lacks less. Signed in to another meanwhile: not its list.
        await SiteAccount.claim(by: list, of: account)
        guard SiteAccount.isCurrent(account) else { return false }

        // One from the future: the clock was set back since.
        let last = Defaults[.siteListAt]
        guard asked.timeIntervalSince1970 >= last || last > now.timeIntervalSince1970 else { return false }
        Defaults[.siteListAt] = asked.timeIntervalSince1970
        Defaults[.sentMarks] = Defaults[.sentMarks].filter { $0.value > asked.timeIntervalSince1970 }

        let ids = Set(list.compactMap(\.watchLaterId.id))
        let before = Defaults[.siteList]
        let ahead = ahead()
        // Taken off there (on the TV, say): off here. The journal keeps it, and back in the list it's back here.
        for id in before.compactMap(\.watchLaterId.id) where !ids.contains(id) && !ahead.contains(id) { remove(id, now: now) }
        Defaults[.removedTitles] = Defaults[.removedTitles].filter { !ids.contains($0.key) }

        // «Просмотрен» taken back there.
        let ticked = Set(before.filter(\.watched).compactMap(\.watchLaterId.id))
        let unticked = Defaults[.untickedFilms]
        for movie in list where !movie.isSeries {
            guard let id = movie.watchLaterId.id else { continue }
            if movie.watched {
                if unticked[id] != nil { Defaults[.untickedFilms][id] = nil }
            } else if ticked.contains(id), Defaults[.waitingTicks][id] == nil, !ahead.contains(id) {
                Defaults[.untickedFilms][id] = asked.timeIntervalSince1970
                ViewingLog.forgetPlaces(id, now: now)
            }
        }

        Defaults[.siteList] = list.map { $0.with(date: $0.day(now: now).map(text) ?? $0.date) }
        await ViewingLog.adopt(list, of: account, now: now)
        return true
    }

    /// The lists as they are now, without asking the site. Remembered for the pages (see `TitleMark`).
    static func current(now: Date = .now) async -> [MovieWatchLater] {
        @Dependency(\.defaultDatabase) var database
        let viewings = (try? await database.read { db in try Viewing.where { !$0.isDeleted }.fetchAll(db) }) ?? []
        // Signed out, the account's own lists are kept for when it's back, not shown.
        let isLoggedIn = Defaults[.isLoggedIn]
        let list = merged(
            site: isLoggedIn ? Defaults[.siteList] : [], viewings: viewings, ticks: isLoggedIn ? Defaults[.waitingTicks] : [:], removed: Defaults[.removedTitles],
            unticked: Defaults[.untickedFilms], ahead: ahead(), now: now
        )
        TitleMark.save(list, now: now)
        return list
    }

    private static func merged(
        site: [MovieWatchLater], viewings: [Viewing], ticks: [String: Bool], removed: [String: Double],
        unticked: [String: Double], ahead: Set<String>, now: Date
    ) -> [MovieWatchLater] {
        let own = Dictionary(grouping: viewings.filter { $0.source != .site && $0.source != .place }, by: \.titleId)
        func line(_ card: MovieWatchLater?, _ id: String) -> (movie: MovieWatchLater, at: Double) {
            self.line(card, own: own[id] ?? [], tick: ticks[id], unticked: unticked[id] ?? 0, isAhead: ahead.contains(id), now: now)
        }
        var lines: [(movie: MovieWatchLater, at: Double)] = []
        var seen: Set<String> = []

        for card in site {
            guard let id = card.watchLaterId.id else {
                lines.append((card, 0))
                continue
            }
            seen.insert(id)
            lines.append(line(card, id))
        }
        for id in own.keys where !seen.contains(id) { lines.append(line(nil, id)) }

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
    private static func line(_ card: MovieWatchLater?, own: [Viewing], tick: Bool?, unticked: Double, isAhead: Bool, now: Date) -> (movie: MovieWatchLater, at: Double) {
        let siteDay = card?.day(now: now)
        guard let last = own.max(by: { $0.endedAt < $1.endedAt }) else {
            var card = card!
            card.watched = tick ?? card.watched
            return (card.with(date: shown(siteDay, now: now) ?? card.date), siteDay?.timeIntervalSince1970 ?? 0)
        }

        // A film played to its end here is watched, unless its tick was taken back on the site since.
        let finishedFilm = own.filter { !$0.isSeries && $0.finished && $0.endedAt > unticked }.max { $0.endedAt < $1.endedAt }
        let place = last.isSeries ? EpisodePlace(season: last.season, episode: last.episode) : nil
        // At the same place the journal only knows the time better.
        let usesOwn = isAhead || card.map { $0.place == place } ?? true
        let at = !usesOwn ? siteDay ?? last.end : last.isSeries ? last.end : (finishedFilm ?? last).end
        let watched = tick ?? (card?.watched == true || finishedFilm != nil)

        var info = card?.watchingInfo ?? last.voice
        var left = card?.buttonText
        if usesOwn, let place, card?.place != place {
            let voice = last.voice.withoutBrackets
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

    /// «Просмотрен» kept on disk until the site has it. What's watched signed out isn't sent.
    static func keepTick(_ id: String, _ watched: Bool) {
        guard Defaults[.isLoggedIn] else { return }
        Defaults[.waitingTicks][id] = watched
        Defaults[.tickTries][id] = nil
    }

    /// «Просмотрен» on a title: here at once, then on the site, now or when it can be reached.
    static func tick(_ id: String, _ watched: Bool) async {
        keepTick(id, watched)
        _ = await current()
        await sendTicks()
    }

    /// Called one at a time, through `SiteWatchedQueue`.
    static func sendTicks() async {
        let account = SiteAccount.signedIn
        guard !Defaults[.waitingTicks].isEmpty, Defaults[.isLoggedIn], SiteAccount.isCurrent(account), SiteAddress.isConfigured, SiteAccess.isOpen, !Connectivity.shared.isOffline else { return }
        @Dependency(\.accountRepository) var repository
        guard let list = try? await repository.getWatchingLaterMovies() else { return }
        for (id, watched) in Defaults[.waitingTicks] {
            // Signed in to another meanwhile: they wait for this one.
            guard SiteAccount.isCurrent(account) else { return }
            guard let line = list.first(where: { $0.watchLaterId.id == id }) else {
                // Not in its list yet: later. Its place got there and it still isn't: the site won't have it.
                if !Defaults[.waitingSiteMarks].contains(where: { $0.acting.voiceId == id }) {
                    let tries = Defaults[.tickTries][id, default: 0] + 1
                    Defaults[.tickTries][id] = tries < mostTries ? tries : nil
                    if tries >= mostTries { Defaults[.waitingTicks][id] = nil }
                }
                continue
            }
            if line.watched != watched {
                guard (try? await repository.switchWatchedItem(item: line)) == true else { continue }
                guard SiteAccount.isCurrent(account) else { return }
            }
            if let index = Defaults[.siteList].firstIndex(where: { $0.watchLaterId.id == id }) { Defaults[.siteList][index].watched = watched }
            // A list asked for before this has the old tick.
            Defaults[.siteListAt] = Date.now.timeIntervalSince1970
            Defaults[.tickTries][id] = nil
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
