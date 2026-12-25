import Alamofire
import Defaults
import Dependencies
import Foundation

/// How far an episode or film got, on its way to the site.
struct SiteMark: Codable, Equatable, Sendable, Defaults.Serializable {
    let acting: MovieVoiceActing
    let season: MovieSeason?
    let episode: MovieEpisode?
    /// nil: only that it's being watched (sent as it starts).
    var position: Int?
    var total: Int?
    let date: Date

    init(acting: MovieVoiceActing, season: MovieSeason?, episode: MovieEpisode?, position: Int? = nil, total: Int? = nil) {
        self.acting = acting
        self.season = season?.with(episodes: [])
        self.episode = episode
        self.position = position
        self.total = total
        date = .now
    }

    func isSameItem(_ other: SiteMark) -> Bool {
        acting.voiceId == other.acting.voiceId && acting.translatorId == other.acting.translatorId
            && season?.seasonId == other.season?.seasonId && episode?.episodeId == other.episode?.episodeId
    }
}

extension Defaults.Keys {
    /// Oldest first: the site keeps the last one it hears of as where you are in a series.
    static let waitingSiteMarks = Key<[SiteMark]>("waiting_site_marks", default: [])
    static let waitingMyShowsMarks = Key<[MyShowsMark]>("waiting_myshows_marks", default: [])
}

/// Everything the site is told about watching goes through here: the latest place of each episode, kept on disk until the
/// site has it. With no connection it waits for one (`Connectivity`), then goes out in the order it was watched.
actor SiteMarks {
    static let shared = SiteMarks()

    /// Not sent for this long: no longer news.
    static let lifetime: TimeInterval = 60 * 60 * 24 * 60

    /// Older than this, it waited: the site may have moved on.
    private static let live: TimeInterval = 120

    @Dependency(\.accountRepository) private var repository

    private var running: Task<Void, Never>?
    private var again = false

    /// `account`: whose it is, when it was decided a while ago; another's list doesn't get it.
    func report(_ mark: SiteMark, of account: String? = nil) async {
        guard Defaults[.isLoggedIn], account == nil || SiteAccount.isCurrent(account) else { return }

        var mark = mark
        var waiting = Defaults[.waitingSiteMarks]
        if let index = waiting.firstIndex(where: { $0.isSameItem(mark) }) {
            let older = waiting.remove(at: index)
            if mark.position == nil {
                mark.position = older.position
                mark.total = older.total
            }
        }
        Defaults[.waitingSiteMarks] = waiting + [mark]

        await flush()
    }

    /// Unmarked, or taken off the list: what was waiting must not bring it back. `episodeId` nil: the whole title.
    func forget(titleId: String, season: String? = nil, episode: String? = nil) {
        Defaults[.waitingSiteMarks].removeAll {
            $0.acting.voiceId == titleId && (episode == nil || ($0.season?.seasonId == season && $0.episode?.episodeId == episode))
        }
    }

    /// Its own task: a player closing or a newer report doesn't cut a request short.
    func flush() async {
        if let running {
            again = true
            await running.value
            return
        }
        let task = Task {
            repeat {
                again = false
                await sendAll()
            } while again
            running = nil
        }
        running = task
        await task.value
    }

    private func sendAll() async {
        let account = SiteAccount.signedIn
        guard !Defaults[.waitingSiteMarks].isEmpty, Defaults[.isLoggedIn], SiteAccount.isCurrent(account), SiteAddress.isConfigured, SiteAccess.isOpen, !Connectivity.shared.isOffline else { return }

        // A title whose mark the site couldn't take now: its later ones wait too, or the older would come out on top.
        var held: Set<String> = []
        // The site's list, asked for once and only for marks that had to wait.
        var siteList: [MovieWatchLater]?
        for mark in Defaults[.waitingSiteMarks] where !held.contains(mark.acting.voiceId) {
            // Signed in to another account meanwhile: they wait for this one. Refused by the site: they all wait.
            guard SiteAccount.isCurrent(account), SiteAccess.isOpen else { return }
            // Replaced by a newer one or forgotten meanwhile.
            guard Defaults[.waitingSiteMarks].contains(mark) else { continue }
            if ImportSync.holds(mark.acting.voiceId) { held.insert(mark.acting.voiceId); continue }

            if mark.date.timeIntervalSinceNow < -Self.live {
                if siteList == nil { siteList = try? await repository.getWatchingLaterMovies() }
                guard SiteAccount.isCurrent(account) else { return }
                guard let siteList else { held.insert(mark.acting.voiceId); continue }
                // Watched further elsewhere meanwhile: the site stays where it is.
                if let card = siteList.first(where: { $0.watchLaterId.id == mark.acting.voiceId }),
                   LibraryRule.isOutdated(mark.date, place: EpisodePlace(season: mark.season?.seasonId ?? "", episode: mark.episode?.episodeId ?? ""), site: card.day(now: .now), sitePlace: card.place)
                {
                    Defaults[.waitingSiteMarks].removeAll { $0 == mark }
                    ImportSync.settle(mark, .refused, "на сайте уже дальше")
                    SiteList.forget()
                    continue
                }
            }

            if mark.date.timeIntervalSinceNow > -Self.lifetime - SiteAccess.closed(since: mark.date) {
                do {
                    _ = try await repository.saveWatchingState(voiceActing: mark.acting, season: mark.season, episode: mark.episode, position: mark.position, total: mark.total)
                    guard SiteAccount.isCurrent(account) else { return }
                    Defaults[.sentMarks][mark.acting.voiceId] = Date.now.timeIntervalSince1970
                    ImportSync.settle(mark, .sent)
                } catch {
                    switch Self.verdict(error) {
                    case .unreachable: return
                    case .later: held.insert(mark.acting.voiceId); continue
                    case .refused: ImportSync.settle(mark, .refused)
                    }
                }
            } else {
                ImportSync.settle(mark, .refused, "сайт слишком долго не отвечал")
            }
            Defaults[.waitingSiteMarks].removeAll { $0 == mark }
        }
    }

    private enum Verdict { case unreachable, later, refused }

    private static func verdict(_ error: any Error) -> Verdict {
        if error is CancellationError || error is SiteRefusal || error is ImportPace.Stop { return .unreachable }
        if let error = error as? VideoLibError {
            switch error {
            case .loginRequired, .mirrorBanned, .siteNotConfigured, .accessClosed: return .unreachable
            // Something other than the site's answer: a provider's or a café's page in its place.
            case .parseJson: return .later
            default: return .refused
            }
        }
        if let code = error.asAFError?.responseCode { return code >= 500 || code == 429 ? .later : .refused }
        return .unreachable
    }
}
