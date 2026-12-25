import Alamofire
import AppKit
import Defaults
import Dependencies
import Foundation
import Observation
import SQLiteData
import UserNotifications

extension SentImport: Defaults.Serializable {}

extension Defaults.Keys {
    /// Asking the site what it has wasn't stopped: it goes on after a restart, unless the site refused.
    static let importCheckRuns = Key<Bool>("import_check_runs", default: false)
    /// Sending what's chosen (`State.isPicked`) wasn't stopped. By itself it allows nothing.
    static let importSyncRuns = Key<Bool>("import_sync_runs", default: false)
    /// «number|season|episode» of what was sent: back in the site's list with today's date, it's no viewing of today.
    static let syncedImports = Key<Set<String>>("synced_imports", default: [])
    /// What was chosen of the import is in «История» and «Итоги»: the imported title's id and its last day at the time.
    static let addedImports = Key<[String: String]>("added_imports", default: [:])
    /// Series an earlier build couldn't get the episodes of, for its own mistake, were set to be asked about anew.
    static let importSeriesRenewed = Key<Bool>("import_series_renewed", default: false)
    /// By the site's number of a series.
    static let siteSeasons = Key<[String: SiteSeasons]>("site_seasons", default: [:])
    /// By the imported title's id: what it might have been, when several looked alike.
    static let importLookalikes = Key<[String: [String]]>("import_lookalikes", default: [:])
    /// By the imported title's id: what it is on the site, said by hand.
    static let importLinks = Key<[String: ImportLink]>("import_links", default: [:])
    /// What was sent, when, and how that ended, by the imported title's id.
    static let sentImports = Key<[String: SentImport]>("sent_imports", default: [:])
}

extension ImportLink: Defaults.Serializable {}
extension SiteSeasons: Defaults.Serializable {}

/// What was imported from MyShows and the site, one title at a time, at a person's pace. First the site is asked what it has
/// of it: a search, pages and the account's list, nothing that changes anything there. Then what's chosen of the answers is
/// sent, and only while the site is still as it was shown. The rules: `ImportSyncRule`. MyShows itself hears nothing.
@MainActor
@Observable
final class ImportSync {
    static let shared = ImportSync()

    typealias State = ImportSyncRule.State

    private(set) var isRunning = false
    /// What it's at, and whether that's being sent.
    private(set) var current: (name: String, isSending: Bool)?
    /// Leaves the site alone until then.
    private(set) var pause: (until: Date, reason: ImportPace.Reason)?
    /// After a refusal, whether the site is open is being asked.
    private(set) var isTrying = false
    /// «Остановить» was pressed, and what had begun is being seen through.
    private(set) var isStopping = false
    /// Waits for the network.
    private(set) var isOffline = false
    /// Why it stopped by itself.
    private(set) var problem: String?
    /// Chosen, but by now the site has something else, so not sent.
    private(set) var changed = 0
    /// The answers are all here: «История» shows them.
    var isReady = false
    /// The window is to show this tab.
    var opens: ImportChoice.Section?
    /// The window's ticks, kept while it's closed, and whose they are.
    @ObservationIgnored var ticked: (account: String?, ids: Set<String>)?
    /// «История» is on screen.
    @ObservationIgnored var isShown = false

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var again = false
    /// Just linked by hand: asked about before the rest, also while the rest isn't asked about at all.
    @ObservationIgnored private var urgent: Set<String> = []
    /// Asked about in this run.
    @ObservationIgnored private var hasChecked = false
    @ObservationIgnored private var pace = ImportPace()
    @ObservationIgnored private var pacer = ImportPacer(.run)
    /// The account it runs for: with another signed in it stops, and goes on when this one is back.
    @ObservationIgnored private var owner: String?
    /// The episodes of the series in hand came.
    @ObservationIgnored private var hasList = false
    /// Sent a short while ago, by the page: the site's list may not have it yet.
    @ObservationIgnored private var sentPlaces: [String: (place: EpisodePlace, at: Date)] = [:]
    /// The owner's list on the site, as it was last read in this run.
    @ObservationIgnored private var listed: (list: [MovieWatchLater], at: Date)?
    @ObservationIgnored @Dependency(\.defaultDatabase) private var database
    @ObservationIgnored @Dependency(\.accountRepository) private var repository
    @ObservationIgnored @Dependency(\.searchRepository) private var searchRepository
    @ObservationIgnored @Dependency(\.getMovieDetailsUseCase) private var getDetails

    private init() {}

    nonisolated static let notification = "import-behind"

    // MARK: What's asked for

    /// After a restart, or signed in again: what wasn't stopped goes on. After a refusal only by a press.
    func resume() async {
        guard Defaults[.isLoggedIn] else { return }
        // Begun by a build that asked too much of the site: that needs a press as well.
        if !Defaults[.importGateBegun] {
            Defaults[.importGateBegun] = true
            (Defaults[.importCheckRuns], Defaults[.importSyncRuns]) = (false, false)
        }
        guard ImportGate.isOpen else { return }
        if !isRunning { problem = nil }
        let (checks, sends) = (Defaults[.importCheckRuns], Defaults[.importSyncRuns])
        guard checks || sends else { return }
        let hasWork = await (try? database.read { db in try ImportedTitle.fetchAll(db).contains { State.goes($0.sync, checks: checks, sends: sends) } }) ?? false
        if hasWork { run() }
    }

    /// «Сверить с сайтом»: only asks.
    func check() { press { Defaults[.importCheckRuns] = true } }

    /// «Продолжить отправку»: what was chosen and hasn't gone yet.
    func send() { press { Defaults[.importSyncRuns] = true } }

    /// By a press: after a refusal it's the only way on, and not before its time (`ImportTurns`).
    private func press(_ begin: @escaping @MainActor () -> Void) {
        guard ImportGate.canPress, !isTrying else { return }
        guard !isRunning, !ImportGate.isOpen else {
            begin()
            return run()
        }
        let account = SiteAccount.signedIn
        (isTrying, problem) = (true, nil)
        Task {
            defer { isTrying = false }
            guard await ImportGate.shared.press(), SiteAccount.isCurrent(account) else { return }
            // What was on its way when the site refused goes first, at the same pace.
            if Defaults[.waitingSiteMarks].contains(where: { Self.isOwn($0.acting.voiceId) }) {
                await ImportPacer.$current.withValue(ImportPacer(.run)) { await SiteMarks.shared.flush() }
                guard SiteAccount.isCurrent(account) else { return }
            }
            begin()
            run(isPressed: true)
        }
    }

    /// The site refused: what waits for it from the import doesn't knock by itself, until a press has brought an answer.
    nonisolated static func holds(_ titleId: String) -> Bool { ImportPacer.current == nil && Defaults[.importTurns].isClosed && isOwn(titleId) }

    /// A mark of the import that is on its way.
    nonisolated private static func isOwn(_ titleId: String) -> Bool { Defaults[.sentImports].values.contains { $0.titleId == titleId && $0.outcome == .waiting } }

    /// «Добавить выбранные»: these of those `shown`, and no others. They're in «История» at once; the site is told what it lacks.
    /// `account`: whose they were.
    func choose(_ ids: Set<String>, of shown: Set<String>, account: String?) async {
        guard await change(shown, of: account, { title in
            guard let state = State(rawValue: title.sync) else { return }
            title.sync = state.picked(ids.contains(title.id)).rawValue
        }) else {
            problem = "Не удалось сохранить выбор"
            return
        }
        guard let all = try? await database.read({ db in (try ImportedTitle.fetchAll(db), try ImportedEpisode.fetchAll(db)) }), Defaults[.historyAccount] == account else {
            problem = "Не удалось сохранить выбор"
            return
        }
        Defaults[.addedImports].merge(ImportedHistory.lastDays(all.0.filter { ids.contains($0.id) }, all.1)) { _, new in new }
        let picked = all.0.filter { State(rawValue: $0.sync)?.isPicked == true }
        if picked.isEmpty { Defaults[.importSyncRuns] = false } else if picked.contains(where: { ids.contains($0.id) }), ImportGate.isOpen { send() }
    }

    /// «Оставить как есть»: not asked again of these places.
    func keep(_ ids: Set<String>, account: String?) async {
        let episodes = await (try? database.read { db in try ImportedEpisode.fetchAll(db) }) ?? []
        let places = Dictionary(grouping: episodes.filter { ids.contains($0.title) }, by: \.title).compactMapValues { ImportSyncRule.last($0.map { ($0.season, $0.episode) }) }
        await change(ids, of: account) { title in
            guard [State.behind, .chosen].map(\.rawValue).contains(title.sync) else { return }
            title.sync = State.declined.rawValue
            title.keptPlace = places[title.id].map(Self.written) ?? ""
        }
    }

    /// «Вернуть»: offered again, as the site was.
    func offer(_ id: String, account: String?) async {
        await change([id], of: account) { title in
            guard title.sync == State.declined.rawValue, !title.keptPlace.isEmpty else { return }
            (title.sync, title.keptPlace) = (State.behind.rawValue, "")
        }
    }

    /// «Это он», «Указать серию…», or nil: «Убрать связь». Only this one is asked about, at the pace of the check.
    /// Nothing goes to the site: for that it has to be chosen.
    func link(_ id: String, _ link: ImportLink?, account: String?) async {
        guard let sent = try? await database.read({ db in try ImportedHistory.sentBefore(ImportedTitle.fetchAll(db).filter { $0.id == id }, ImportedEpisode.fetchAll(db)) }),
              Defaults[.historyAccount] == account else { return }
        Defaults[.addedImports].merge(sent) { old, _ in old }
        Defaults[.importLinks][id] = link
        guard await change([id], of: account, { title in
            (title.titleId, title.path, title.poster) = (link?.titleId ?? "", link?.path ?? "", link?.poster ?? "")
            (title.sync, title.sitePlace, title.keptPlace) = ("", "", "")
        }), Defaults[.historyAccount] == account else {
            problem = "Не удалось сохранить выбор"
            return
        }
        urgent.insert(id)
        run()
    }

    /// «Добавить только в КиноЗал»: the site can't be told of it.
    func addHere(_ id: String, account: String?) async {
        guard let (titles, episodes) = try? await database.read({ db in (try ImportedTitle.fetchAll(db), try ImportedEpisode.fetchAll(db)) }), Defaults[.historyAccount] == account else { return }
        Defaults[.addedImports].merge(ImportedHistory.lastDays(titles.filter { $0.id == id }, episodes)) { _, new in new }
    }

    /// An earlier build didn't write down the page of what was found by the journal alone.
    func link(account: String?) async {
        _ = await renew(account)
        guard let (titles, episodes, viewings) = try? await database.read({ db in (try ImportedTitle.fetchAll(db), try ImportedEpisode.fetchAll(db), try Viewing.fetchAll(db)) }) else { return }
        let bare = Set(titles.filter { $0.titleId.isEmpty && [State.left, .declined].map(\.rawValue).contains($0.sync) }.map(\.id))
        guard !bare.isEmpty, Defaults[.historyAccount] == account else { return }
        let (originals, answers) = (Defaults[.originalNames], Defaults[.importAnswers])
        let links = await Task.detached(priority: .userInitiated) { Self.links(titles, episodes, viewings, originals, answers) }.value
        await change(bare, of: account) { title in
            guard title.titleId.isEmpty, let link = links[title.id] else { return }
            (title.titleId, title.path, title.poster) = (link.titleId, link.path, link.poster)
        }
    }

    nonisolated private static func links(_ titles: [ImportedTitle], _ episodes: [ImportedEpisode], _ viewings: [Viewing], _ originals: [String: String], _ answers: [String: [String]]) -> [String: Link] {
        let same = ImportedHistory.same(viewings, titles, episodes, originals: originals, answers: answers).same
        let pages = Dictionary(viewings.filter { !$0.path.isEmpty }.map { ($0.titleId, Link(titleId: $0.titleId, path: $0.path, poster: $0.poster)) }) { first, _ in first }
        return same.compactMapValues { pages[$0] }
    }

    /// The skipped ones once more.
    func retrySkipped(missing: Bool, account: String?) async {
        let skipped = Set((missing ? [.missing] : State.skipped).map(\.rawValue))
        // Those added have a button of their own.
        let added = Defaults[.addedImports]
        let ids = await (try? database.read { db in try ImportedTitle.fetchAll(db).filter { skipped.contains($0.sync) && added[$0.id] == nil }.map(\.id) }) ?? []
        await retry(Set(ids), account: account)
    }

    /// These are asked about once more; to go to the site they have to be chosen again.
    func retry(_ ids: Set<String>, account: String?) async {
        guard ImportGate.canPress else { return }
        // They stay in «История».
        guard let sent = try? await database.read({ db in try ImportedHistory.sentBefore(ImportedTitle.fetchAll(db).filter { ids.contains($0.id) }, ImportedEpisode.fetchAll(db)) }),
              Defaults[.historyAccount] == account else { return }
        Defaults[.addedImports].merge(sent) { old, _ in old }
        guard await change(ids, of: account, { $0.sync = "" }), Defaults[.historyAccount] == account else { return }
        Defaults[.sentImports] = Defaults[.sentImports].filter { !ids.contains($0.key) }
        check()
    }

    /// The site took a mark that had come from the import, or won't. `reason`: nil when it's the site that refused.
    nonisolated static func settle(_ mark: SiteMark, _ outcome: SentImport.Outcome, _ reason: String? = nil) {
        let place = (mark.season?.seasonId ?? "", mark.episode?.episodeId ?? "")
        for (id, record) in Defaults[.sentImports] where record.titleId == mark.acting.voiceId && record.outcome == .waiting && (record.season, record.episode) == place {
            var record = record
            (record.outcome, record.reason, record.at) = (outcome, reason, Date.now.timeIntervalSince1970)
            Defaults[.sentImports][id] = record
        }
    }

    /// «Проверить остальные»: what is looked for in the other voice-overs.
    func need(_ id: String) async -> SiteVoices.Need {
        guard let lines = try? await database.read({ db in try ImportedEpisode.where { $0.title.eq(id) }.fetchAll(db) }) else { return .all }
        if let part = Defaults[.importParts][id], part.toSeason == nil, let season = Int(part.season) {
            return .places(Set(lines.compactMap { EpisodePlace(season: "\(season)", episode: $0.episode) }))
        }
        let inFile = ImportSyncRule.last(lines.map { ($0.season, $0.episode) })
        return (Defaults[.importLinks][id]?.last(inFile) ?? inFile).map { .mark($0) } ?? .all
    }

    /// It's there after all, or in none of them: only this one is asked about again.
    func askAgain(_ id: String, account: String?) async {
        guard await writeDown([id], account), await change([id], of: account, { title in
            if title.sync == State.noEpisode.rawValue { title.sync = "" }
        }), Defaults[.historyAccount] == account else { return }
        askFirst([id])
    }

    /// What was sent stays sent, what was chosen stays chosen.
    func stop() {
        (Defaults[.importSyncRuns], Defaults[.importCheckRuns]) = (false, false)
        again = false
        urgent = []
        isStopping = isRunning
        task?.cancel()
    }

    // MARK: For the parts (see `ImportSync+Parts`)

    func fail() { problem = "Не удалось сохранить выбор" }

    func askFirst(_ ids: Set<String>) {
        urgent.formUnion(ids)
        run()
    }

    /// What an earlier build sent is written down as added before its state changes.
    func writeDown(_ ids: Set<String>, _ account: String?) async -> Bool {
        guard let sent = try? await database.read({ db in try ImportedHistory.sentBefore(ImportedTitle.fetchAll(db).filter { ids.contains($0.id) }, ImportedEpisode.fetchAll(db)) }),
              Defaults[.historyAccount] == account else { return false }
        Defaults[.addedImports].merge(sent) { old, _ in old }
        return true
    }

    /// All or nothing, and only in this account's tables.
    func rewrite<T: Sendable>(_ account: String?, _ work: @escaping @Sendable (Database) throws -> T) async -> T? {
        try? await database.write { db in
            guard try SiteAccount.active(db) == account else { throw CancellationError() }
            return try work(db)
        }
    }

    @discardableResult
    private func change(_ ids: Set<String>, of account: String?, _ change: @escaping @Sendable (inout ImportedTitle) -> Void) async -> Bool {
        do {
            try await database.write { db in
                guard try SiteAccount.active(db) == account else { throw CancellationError() }
                for old in try ImportedTitle.fetchAll(db) where ids.contains(old.id) {
                    var title = old
                    change(&title)
                    if title != old { try ImportedTitle.upsert { ImportedTitle.Draft(title) }.execute(db) }
                }
            }
            return true
        } catch { return false }
    }

    nonisolated static func written(_ place: EpisodePlace) -> String { "\(place.season)|\(place.episode)" }

    nonisolated static func place(_ text: String) -> EpisodePlace? {
        let parts = text.split(separator: "|")
        return parts.count == 2 ? EpisodePlace(season: String(parts[0]), episode: String(parts[1])) : nil
    }

    /// For «История» and the window. `series` and `films`: not asked about yet.
    func status(added: Int, sent: Int, checked: Int, total: Int, chosen: Int, series: Int, films: Int) -> String {
        if isRunning {
            if isStopping { return "Останавливаемся: дописываем начатое…" }
            let done = Defaults[.importCheckRuns] && checked < total ? ImportText.checked(checked, of: total, minutes: ImportPace.minutes(requests: ImportPace.requests(series: series, films: films))) : nil
            if isOffline { return ImportText.list("Нет сети, продолжим, когда появится", done, by: " · ") ?? "" }
            if let pause { return ImportText.list(ImportText.pause(pause.reason, until: pause.until, now: .now), done, by: " · ") ?? "" }
            guard let current else { return "Связываемся с сайтом…" }
            return current.isSending ? "Отправляем на сайт: «\(current.name)», осталось \(chosen.grouped)" : done.map { "\($0) · «\(current.name)»" } ?? "Сверяем с сайтом: «\(current.name)»"
        }
        if isTrying { return "Проверяем, открыт ли сайт…" }
        return ImportGate.closedText ?? problem ?? ImportText.status(added: added, sent: sent, checked: checked, total: total, chosen: chosen, changed: changed)
    }

    // MARK: The run

    /// `isPressed`: after a refusal, and the site may be asked again.
    private func run(isPressed: Bool = false) {
        guard !isRunning else {
            // Looks through them all anew when it's through with this one.
            again = true
            return
        }
        guard isPressed || ImportGate.isOpen else { return }
        let account = SiteAccount.signedIn
        guard Defaults[.isLoggedIn], SiteAccount.isCurrent(account), SiteAddress.isConfigured else {
            problem = "Сначала войдите на сайт"
            return
        }
        (owner, listed, hasChecked) = (account, nil, false)
        (pace, pacer) = (ImportPace(), ImportPacer(.run) { until, reason in await ImportSync.shared.waits(until, reason) })
        (isRunning, problem, current, changed) = (true, nil, nil, 0)
        task = Task {
            var ending = ImportSyncRule.Ending.through
            do {
                repeat {
                    // Stopped, and something asked for since: that's for the next run, not for this one.
                    try checkOwner()
                    again = false
                    try await ImportPacer.$current.withValue(pacer) { try await handleAll() }
                } while again
                try checkOwner()
                (Defaults[.importSyncRuns], Defaults[.importCheckRuns]) = (false, false)
                if hasChecked { await tell() }
            } catch where error is CancellationError || Task.isCancelled {
                // A request cut short has an error of its own.
                ending = .stopped
            } catch let error where ImportGate.isRefusal(error) || (error as? ImportPace.Stop)?.reason == .closed {
                // Said by `ImportGate.closedText`, also after a restart.
                ending = .failed
            } catch let stop as ImportPace.Stop {
                ending = .failed
                problem = ImportText.stopped(stop.reason)
            } catch VideoLibError.loginRequired {
                ending = .failed
                problem = "Остановилось: войдите на сайт ещё раз"
            } catch {
                ending = .failed
                problem = "Остановилось: сайт не отвечает. Можно продолжить позже"
            }
            // It goes on by a press only, after a restart too.
            if ending == .failed, SiteAccount.isCurrent(owner) { (Defaults[.importSyncRuns], Defaults[.importCheckRuns]) = (false, false) }
            await ImportGate.shared.unpress()
            (isRunning, isStopping, isOffline, pause) = (false, false, false, nil)
            current = nil
            listed = nil
            // Asked for while it was ending, or by the account signed in meanwhile.
            let goesOn = ImportSyncRule.goesOn(ending, isAsked: again, isSameAccount: SiteAccount.isCurrent(owner))
            again = false
            // Its own task: this one may be cancelled, and nothing can be read in it.
            if goesOn { Task { await resume() } }
        }
    }

    /// The answers are here: they open in «История», or a notification says so, when those are allowed already.
    private func tell() async {
        guard SiteAccount.isCurrent(owner), let titles = try? await read({ db in try ImportedTitle.fetchAll(db) }) else { return }
        if isShown { isReady = true }
        guard !isShown || !NSApp.isActive else { return }
        func count(_ state: State) -> Int { titles.count { $0.sync == state.rawValue } }
        let center = UNUserNotificationCenter.current()
        guard [.authorized, .provisional].contains(await center.notificationSettings().authorizationStatus) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Сверка с сайтом закончена"
        content.body = ImportText.ready(add: count(.add), behind: count(.behind))
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: Self.notification, content: content, trigger: nil))
    }

    /// Where a title is, from what's known without asking.
    private struct Link: Sendable {
        let titleId: String
        let path: String
        let poster: String
    }

    private struct Known: Sendable {
        let day: [String: String]
        let links: [String: Link]
        let names: [String: Int]
    }

    nonisolated private static func nameKey(_ title: ImportedTitle) -> String { "\(title.isSeries)|\(MyShowsFile.plain(MyShowsFile.Name(title.name).base))" }

    private func gather() async throws -> Known {
        let (titles, episodes, viewings) = try await read { db in (try ImportedTitle.fetchAll(db), try ImportedEpisode.fetchAll(db), try Viewing.fetchAll(db)) }
        let (originals, answers) = (Defaults[.originalNames], Defaults[.importAnswers])
        return await Task.detached(priority: .utility) {
            var day = Dictionary(uniqueKeysWithValues: titles.map { ($0.id, $0.day) })
            for (id, lines) in Dictionary(grouping: episodes, by: \.title) { day[id] = lines.map(\.day).max() ?? "" }
            return Known(day: day, links: Self.links(titles, episodes, viewings, originals, answers), names: Dictionary(grouping: titles, by: Self.nameKey).mapValues(\.count))
        }.value
    }

    private func handleAll() async throws {
        let known = try await gather()
        var handled: Set<String> = []
        // Unreadable, and not known yet whether it's these titles or the site.
        var doubtful: [ImportedTitle] = []
        var unreadBefore: Set<String> = []
        // Given up one after another: too many, and it isn't them.
        var (unread, listless): ([ImportedTitle], [ImportedTitle]) = ([], [])
        if !Defaults[.importSeriesRenewed] {
            let ids = try await read { db in try ImportedTitle.fetchAll(db).filter { $0.isSeries && $0.sync == State.unread.rawValue }.map(\.id) }
            guard await change(Set(ids), of: owner, { $0.sync = "" }) else { throw CancellationError() }
            try checkOwner()
            Defaults[.importSeriesRenewed] = true
        }
        guard await renew(owner) else { throw CancellationError() }
        // Taken one by one from what's there at the moment: something may be chosen while the rest is still asked about.
        while !again {
            try checkOwner()
            let (checks, sends) = (Defaults[.importCheckRuns], Defaults[.importSyncRuns])
            let next = try await read { [handled, urgent] db in
                try ImportedTitle.fetchAll(db)
                    .filter { title in
                        guard ImportedHistory.isWatched(title) else { return false }
                        if title.sync.isEmpty, urgent.contains(title.id) { return true }
                        return State.goes(title.sync, checks: checks, sends: sends) && !handled.contains("\(title.id)|\(title.sync)")
                    }
                    // The chosen go first, in the order they were watched: the site puts the last one on top. Asked about are the latest first.
                    .min { a, b in
                        let (first, second) = (known.day[a.id] ?? "", known.day[b.id] ?? "")
                        guard urgent.contains(a.id) == urgent.contains(b.id) else { return urgent.contains(a.id) }
                        guard a.sync.isEmpty == b.sync.isEmpty else { return !a.sync.isEmpty }
                        return first == second ? a.id < b.id : a.sync.isEmpty ? first > second : first < second
                    }
            }
            guard let next else { break }
            let title = next.sync.isEmpty ? next : try await furthest(next, handled)
            let key = "\(title.id)|\(title.sync)"
            handled.insert(key)
            let lines = try await read { db in try ImportedEpisode.where { $0.title.eq(title.id) }.fetchAll(db) }
            let inFile = ImportSyncRule.last(lines.map { ($0.season, $0.episode) })
            let manual = Defaults[.importLinks][title.id]
            let last = manual?.last(inFile) ?? inFile
            // Only specials: nothing to tell the site.
            if title.isSeries, last == nil { urgent.remove(title.id); continue }
            let work = Work(title: title, last: last, inFile: inFile, isLinked: manual != nil, day: title.isSeries ? lines.map(\.day).max() ?? "" : title.day)
            current = (title.name, !title.sync.isEmpty)
            hasList = false
            let asked = pacer.asked
            do {
                if title.sync.isEmpty {
                    try await ask(work, link: known.links[title.id], hasNamesakes: known.names[Self.nameKey(title), default: 1] > 1)
                    urgent.remove(title.id)
                    if checks { hasChecked = true }
                } else {
                    try await send(work)
                }
                let isAsked = pacer.asked > asked
                if isAsked { pace.answered(); try await settle(&doubtful); unread = [] }
                if title.isSeries, hasList { listless = [] }
            } catch {
                if Task.isCancelled { throw CancellationError() }
                switch Self.trouble(error) {
                case .offline:
                    handled.remove(key)
                    try await waitForNetwork()
                case .noAnswer:
                    handled.remove(key)
                    guard let seconds = pace.hitched() else { throw ImportPace.Stop(reason: .silent) }
                    try await hold(seconds, .silent)
                case .listless:
                    urgent.remove(title.id)
                    listless.append(title)
                    try await giveUp(title, .listless, among: listless, most: ImportPace.mostListless, .listless)
                case .unreadable where unreadBefore.contains(title.id):
                    // Also after the site was left alone for a while: it's the title.
                    urgent.remove(title.id)
                    unread.append(title)
                    try await giveUp(title, .unread, among: unread, most: ImportPace.mostFailed, .unreadable)
                case .unreadable:
                    urgent.remove(title.id)
                    doubtful.append(title)
                    guard doubtful.count >= ImportPace.doubtful else { continue }
                    // Several in a row: maybe it's the site. They're asked about again.
                    for title in doubtful {
                        handled.remove("\(title.id)|\(title.sync)")
                        unreadBefore.insert(title.id)
                    }
                    doubtful = []
                    try await hold(ImportPace.hitch, .unreadable)
                case .fatal: throw error
                }
            }
        }
        try await settle(&doubtful)
    }

    /// Two titles of the file may be one page: the furthest of the chosen goes first, and the others are there then.
    private func furthest(_ title: ImportedTitle, _ handled: Set<String>) async throws -> ImportedTitle {
        guard title.isSeries, !title.titleId.isEmpty else { return title }
        let id = title.titleId
        let same = try await read { db in
            try ImportedTitle.where { $0.titleId.eq(id) }.fetchAll(db)
                .filter { $0.isSeries && State(rawValue: $0.sync)?.isPicked == true && !handled.contains("\($0.id)|\($0.sync)") }
                .map { title in (title: title, last: Self.last(try ImportedEpisode.where { $0.title.eq(title.id) }.fetchAll(db))) }
        }
        guard same.count > 1 else { return title }
        let links = Defaults[.importLinks]
        let first = ImportSyncRule.furthest(same.map { ($0.title.id, links[$0.title.id]?.last($0.last) ?? $0.last) })
        return same.first { $0.title.id == first }?.title ?? title
    }

    /// The site answers about others: these can't be read.
    private func settle(_ doubtful: inout [ImportedTitle]) async throws {
        for title in doubtful { try await save(title, .unread) }
        doubtful = []
    }

    // MARK: Pauses

    /// Set aside; with too many of them in a row they all wait for another run, and this one stops.
    private func giveUp(_ title: ImportedTitle, _ state: State, among failed: [ImportedTitle], most: Int, _ reason: ImportPace.Reason) async throws {
        try await save(title, state)
        guard failed.count >= most else { return }
        let before = Dictionary(failed.map { ($0.id, $0.sync) }) { first, _ in first }
        await change(Set(before.keys), of: owner) { if $0.sync == state.rawValue { $0.sync = before[$0.id] ?? "" } }
        throw ImportPace.Stop(reason: reason)
    }

    /// By the clock, so a Mac that slept through it goes on at once, with one request. «Остановить» and another account cut it short.
    private func hold(_ seconds: Double, _ reason: ImportPace.Reason) async throws {
        let until = Date.now.addingTimeInterval(seconds)
        // Why, for the Mac's own log: no address, no names.
        NSLog("import pause: %@, %.0f s", reason.text, seconds)
        pause = (until, reason)
        defer { pause = nil }
        while until > .now {
            try await Task.sleep(for: .seconds(min(1, max(0.1, until.timeIntervalSinceNow))))
            try checkAccount()
        }
    }

    /// Before each request of the run, as long as it waits for its turn. false: it isn't wanted any more.
    private func waits(_ until: Date?, _ reason: ImportPace.Reason?) -> Bool {
        let new = until.flatMap { until in reason.map { (until: until, reason: $0) } }
        if pause?.until != new?.until { pause = new }
        // What was begun is seen through, but not across a break.
        return Defaults[.isLoggedIn] && SiteAccount.isCurrent(owner) && !(isStopping && reason != nil)
    }

    private func waitForNetwork() async throws {
        isOffline = true
        defer { isOffline = false }
        // At least once: the network is up a moment before names resolve.
        repeat {
            try await Task.sleep(for: .seconds(5))
            try checkAccount()
        } while Connectivity.shared.isOffline
    }

    private enum Trouble { case offline, noAnswer, unreadable, listless, fatal }

    private static func trouble(_ error: any Error) -> Trouble {
        // It stops at the first refusal.
        if ImportGate.isRefusal(error) || error is ImportPace.Stop { return .fatal }
        if error is Listless { return .listless }
        if isUnreadable(error) { return .unreadable }
        let failure = error.asAFError
        // The page is gone.
        if let code = failure?.responseCode, 400 ..< 500 ~= code { return .unreadable }
        let network = (error as? URLError) ?? (failure?.underlyingError as? URLError)
        // Another account, the database.
        guard failure != nil || network != nil else { return .fatal }
        return Connectivity.shared.isOffline || network?.code == .notConnectedToInternet ? .offline : .noAnswer
    }

    /// The page came, but isn't what it should be.
    nonisolated static func isUnreadable(_ error: Error) -> Bool {
        switch error as? VideoLibError {
        case .null, .parseJson, .swiftsoup, .site: true
        default: false
        }
    }

    /// The owner's tables, or none: another's may have a title of the same name.
    private func read<T: Sendable>(_ work: @escaping @Sendable (Database) throws -> T) async throws -> T {
        let owner = owner
        return try await database.read { db in
            guard try SiteAccount.active(db) == owner else { throw CancellationError() }
            return try work(db)
        }
    }

    /// Stopped, signed out, or signed in to another account.
    private func checkAccount() throws {
        try Task.checkCancellation()
        guard Defaults[.isLoggedIn], SiteAccount.isCurrent(owner) else { throw CancellationError() }
    }

    private func checkOwner() throws {
        try checkAccount()
        if Connectivity.shared.isOffline { throw URLError(.notConnectedToInternet) }
    }

    private struct Work: Sendable {
        var title: ImportedTitle
        /// By the site's numbers, when those were told by hand.
        let last: EpisodePlace?
        let inFile: EpisodePlace?
        /// Said by hand which it is.
        let isLinked: Bool
        let day: String
    }

    // MARK: Asking

    /// Only reads: nothing here changes the account's list on the site.
    private func ask(_ work: Work, link: Link?, hasNamesakes: Bool) async throws {
        var work = work
        var page = try await number(&work)
        if try await isKnownOnSite(work, id: work.title.titleId.isEmpty ? link?.titleId : work.title.titleId) { return try await save(linked(work.title, link), .left, last: work.inFile) }
        if work.title.path.isEmpty {
            if let link {
                // Watched here, or in the site's list, under another name: that may be answer enough.
                let (answer, site) = try await answer(work, id: link.titleId, isFirst: true)
                if answer == .already || answer == .declined { return try await save(linked(work.title, link), answer.state, sitePlace: site, last: work.inFile) }
                try checkOwner()
                let details = try await getDetails(movieId: link.path)
                if let candidate = Self.candidate(details), case .found = ImportSyncRule.match(name: work.title.name, isSeries: work.title.isSeries, minutes: work.title.minutes, hasNamesakes: hasNamesakes, among: [candidate]) { page = details }
            }
            if page == nil {
                let found = try await find(work.title, hasNamesakes: hasNamesakes)
                guard let details = found.page else { return try await save(work.title, found.state, last: work.inFile) }
                page = details
            }
            guard let page, let id = page.movieId.id else { return try await save(work.title, .unread, last: work.inFile) }
            (work.title.titleId, work.title.path, work.title.poster) = (id, page.movieId, page.poster)
        }
        let (answer, site) = try await answer(work, id: work.title.titleId, isFirst: true)
        guard answer == .add || (work.title.isSeries && answer == .behind) else { return try await save(work.title, answer.state, sitePlace: site, last: work.inFile) }
        // The episode has to be there to be marked.
        if page == nil {
            try checkOwner()
            page = try await getDetails(movieId: work.title.path)
        }
        if let page, !work.isLinked, !SeasonCard.fits(page.nameRussian, last: work.last) {
            try await findCards(work.title, page)
            return try await save(work.title, .unsure, last: work.inFile)
        }
        if answer == .add, let page, !work.isLinked, hasNamesake(page) { return try await save(work.title, .namesake, last: work.inFile) }
        guard work.title.isSeries else { return try await save(work.title, answer.state, sitePlace: site, last: work.inFile) }
        guard let page, let last = work.last else { return try await save(work.title, .noEpisode, last: work.inFile) }
        let look = try await look(page, for: .mark(last))
        guard look.mark(last) != nil else {
            // Its other seasons may have cards of their own.
            let isClosed = look.places.contains(last)
            if !work.isLinked, !isClosed { try await findCards(work.title, page) }
            return try await save(work.title, isClosed ? .premium : .noEpisode, last: work.inFile)
        }
        try await save(work.title, answer.state, sitePlace: site, last: work.inFile)
    }

    /// A season with a card of its own: how it's numbered there is told by the card, once.
    private func number(_ work: inout Work) async throws -> MovieDetailed? {
        guard work.title.isSeries, let part = Defaults[.importParts][work.title.id], part.toSeason == nil else { return nil }
        try checkOwner()
        let page = try await getDetails(movieId: work.title.path)
        let id = work.title.id
        let lines = try await read { db in try ImportedEpisode.where { $0.title.eq(id) }.fetchAll(db) }
        let episodes = lines.compactMap { Int($0.episode) }
        let own = Int(part.season)
        let look = try await look(page, for: own.map { own in .places(Set(episodes.map { EpisodePlace(season: own, episode: $0) })) } ?? .all)
        // Another season than the file's, only once it's sure that the site hasn't that one.
        guard let (season, shift) = ImportPart.numbering(episodes, season: own, on: look.places), season == own || look.isWhole else { return page }
        var new = part
        (new.toSeason, new.shift) = (season, shift)
        guard await renumber(part, as: new, account: owner) else { throw CancellationError() }
        let renumbered = try await read { db in try ImportedEpisode.where { $0.title.eq(id) }.fetchAll(db) }
        let last = Self.last(renumbered)
        work = Work(title: work.title, last: last, inFile: last, isLinked: work.isLinked, day: work.day)
        return page
    }

    /// With the page of the title it was found to be, so that it opens once it's added.
    private func linked(_ title: ImportedTitle, _ link: Link?) -> ImportedTitle {
        guard title.path.isEmpty, let link else { return title }
        var title = title
        (title.titleId, title.path, title.poster) = (link.titleId, link.path, link.poster)
        return title
    }

    /// Its line «С сайта», or the kept list: no need to ask.
    private func isKnownOnSite(_ work: Work, id: String?) async throws -> Bool {
        guard let id, !id.isEmpty, Defaults[.removedTitles][id] == nil else { return false }
        let cards = Defaults[.siteList].filter { $0.watchLaterId.id == id }.map(\.place)
        let viewings = try await read { db in try Viewing.where { $0.titleId.eq(id) }.fetchAll(db) }
        // A mark taken back by hand is told apart below.
        guard !viewings.contains(where: \.isDeleted) else { return false }
        let lines = viewings.filter { $0.source == .site }.map { EpisodePlace(season: $0.season, episode: $0.episode) }
        return ImportSyncRule.isKnownOnSite(isSeries: work.title.isSeries, last: work.last, places: cards + lines)
    }

    /// The list as it was last read in this run.
    private func hasNamesake(_ page: MovieDetailed) -> Bool {
        let list = (listed?.list ?? []).filter { $0.watchLaterId.id != page.movieId.id }.map { (name: $0.name, isSeries: $0.isSeries) }
        return ImportSyncRule.isNamesake(page.nameRussian, isSeries: page.series != nil, among: list)
    }

    private static func candidate(_ page: MovieDetailed) -> ImportSyncRule.Candidate? {
        guard let id = page.movieId.id, page.available, !page.comingSoon else { return nil }
        let year: Int? = page.year.flatMap { $0.firstMatch(of: #/(19|20)\d\d/#) }.flatMap { Int($0.output.0) }
        let countries: [String] = page.countries?.map(\.name) ?? []
        return .init(
            id: id, names: [page.nameOriginal, page.nameRussian], isSeries: page.series != nil, minutes: page.duration.map(Double.init),
            year: year, countries: countries
        )
    }

    private func cards(_ title: ImportedTitle, query: String) async throws -> [MovieSimple] {
        try await searchRepository.search(query: query, page: 1).filter { card in
            switch card.cat {
            case .film: !title.isSeries
            case .series: title.isSeries
            default: true
            }
        }
    }

    /// The seasons that have cards of their own, of what a search found.
    @discardableResult
    private func keepCards(_ title: ImportedTitle, _ cards: [MovieSimple], _ pages: [(id: String, names: [String?])]) -> [SeasonCard] {
        let found = cards.compactMap { card in card.movieId.id.map { SeasonCard.Found(titleId: $0, path: card.movieId, poster: card.poster ?? "", name: card.name ?? "", details: card.details ?? "") } }
        let apart = SeasonCard.of(title.name, found, pages: pages)
        if Defaults[.importSeasonCards][title.id] ?? [] != apart { Defaults[.importSeasonCards][title.id] = apart.isEmpty ? nil : apart }
        return apart
    }

    /// One search, by the name on the page without its mark; not again once they're known.
    private func findCards(_ title: ImportedTitle, _ page: MovieDetailed) async throws {
        guard Defaults[.importSeasonCards][title.id] == nil, let id = page.movieId.id else { return }
        try checkOwner()
        keepCards(title, try await cards(title, query: SeasonCard.read(page.nameRussian).base), [(id, [page.nameOriginal, page.nameRussian])])
    }

    /// «Подобрать»: asked for in the sheet, by the names the title has in the file and on the site.
    func findCards(_ title: ImportedTitle, name: String?) async throws -> [SeasonCard] {
        let names = [MyShowsFile.Name(title.name).base, name.map { SeasonCard.read($0).base }].compactMap { $0 }
        let query = names.last ?? title.name
        // Found by the site's own name: a card of it is what's meant.
        return keepCards(title, try await cards(title, query: query), title.titleId.isEmpty ? [] : [(title.titleId, [title.name])])
    }

    private func find(_ title: ImportedTitle, hasNamesakes: Bool) async throws -> (state: State, page: MovieDetailed?) {
        try checkOwner()
        let cards = try await cards(title, query: MyShowsFile.Name(title.name).base)
        var pages: [String: MovieDetailed] = [:]
        var candidates: [ImportSyncRule.Candidate] = []
        // The site puts the likeliest first.
        for card in cards.prefix(5) where ImportSyncRule.mayBe(title.name, details: card.details) {
            try checkOwner()
            let page = try await getDetails(movieId: card.movieId)
            guard let candidate = Self.candidate(page) else { continue }
            pages[candidate.id] = page
            candidates.append(candidate)
            if ImportSyncRule.isSettled(name: title.name, isSeries: title.isSeries, minutes: title.minutes, hasNamesakes: hasNamesakes, among: candidates) { break }
        }
        if title.isSeries { keepCards(title, cards, candidates.map { ($0.id, $0.names) }) }
        switch ImportSyncRule.match(name: title.name, isSeries: title.isSeries, minutes: title.minutes, hasNamesakes: hasNamesakes, among: candidates) {
        case let .found(id): return (.waiting, pages[id])
        case .missing: return (.missing, nil)
        case .unsure:
            Defaults[.importLookalikes][title.id] = candidates.prefix(5).map { ($0.names.compactMap { $0 }.last ?? "") + ($0.year.map { " (\($0))" } ?? "") }
            return (.unsure, nil)
        }
    }

    private struct Listless: Error {}

    /// The page's own voice-over: the others only by a press, a series may have dozens.
    private func look(_ page: MovieDetailed, for need: SiteVoices.Need) async throws -> SiteLook {
        try checkOwner()
        let found = try await look(page, for: need, most: 0)
        guard !found.places.isEmpty else { throw Listless() }
        hasList = true
        return found
    }

    /// An earlier build could take the site's page «Доступ запрещён» for an episode that isn't there, or for a page it couldn't
    /// make out: such answers count as not asked about. The site is asked when the check goes on. The links stay.
    private func renew(_ account: String?) async -> Bool {
        guard !Defaults[.importRefusalsRenewed] else { return true }
        let pages = Defaults[.siteSeasons]
        guard let ids = try? await database.read({ db in try ImportedTitle.fetchAll(db).filter { title in
            switch State(rawValue: title.sync) {
            case .unread, .listless: true
            // Looked for in all the voice-overs, and each gave its list: that's certain.
            case .noEpisode: pages[title.titleId]?.isWhole != true
            default: false
            }
        }.map(\.id) }), await writeDown(Set(ids), account), await change(Set(ids), of: account, { $0.sync = "" }), Defaults[.historyAccount] == account else { return false }
        Defaults[.sentImports] = Defaults[.sentImports].filter { !ids.contains($0.key) || $0.value.outcome == .sent }
        Defaults[.importRefusalsRenewed] = true
        return true
    }

    nonisolated static func places(_ seasons: [MovieSeason]) -> [EpisodePlace] {
        seasons.flatMap { season in season.episodes.compactMap { EpisodePlace(season: season.seasonId, episode: $0.episodeId) } }
    }

    /// The title's own viewings here, and its card in the site's list: as it is this very moment, or `isFirst`, as it
    /// was a few minutes ago.
    private func known(_ id: String, isFirst: Bool) async throws -> (card: MovieWatchLater?, viewings: [Viewing]) {
        let list: [MovieWatchLater]
        if isFirst, let listed, ImportSyncRule.isRecent(listed.at, now: .now) {
            list = listed.list
        } else {
            try checkOwner()
            list = try await repository.getWatchingLaterMovies()
            try checkOwner()
            listed = (list, .now)
        }
        let viewings = try await read { db in try Viewing.where { $0.titleId.eq(id) }.fetchAll(db) }
        // The list is of whoever is signed in now.
        try checkOwner()
        return (list.first { $0.watchLaterId.id == id }, viewings)
    }

    /// What the site has against the file, and its place.
    private func answer(_ work: Work, id: String, isFirst: Bool) async throws -> (ImportSyncRule.Answer, EpisodePlace?) {
        let (card, viewings) = try await known(id, isFirst: isFirst)
        guard work.title.isSeries else {
            // A mark taken back stays deleted in the journal.
            let isTakenOff = Defaults[.untickedFilms][id] != nil || Defaults[.removedTitles][id] != nil
                || Defaults[.waitingTicks][id] == false || viewings.contains { $0.isDeleted && $0.source == .manual }
            return (ImportSyncRule.film(isOnSite: card != nil, isTakenOff: isTakenOff), nil)
        }
        let here = viewings.filter { !$0.isDeleted && $0.source != .site && $0.source != .place }
        let waiting = Defaults[.waitingSiteMarks].filter { $0.acting.voiceId == id }
            .compactMap { EpisodePlace(season: $0.season?.seasonId ?? "", episode: $0.episode?.episodeId ?? "") }
        let isUnticked = viewings.contains { $0.isUntick && EpisodePlace(season: $0.season, episode: $0.episode) == work.last }
        return (ImportSyncRule.series(
            last: work.last, site: card?.place, isOnSite: card != nil,
            here: (here.compactMap { EpisodePlace(season: $0.season, episode: $0.episode) } + waiting).max(),
            isNewerHere: here.contains { MyShowsFile.day($0.end) > work.day } || !waiting.isEmpty,
            isTakenOff: isUnticked || Defaults[.removedTitles][id] != nil, kept: Self.place(work.title.keptPlace)
        ), card?.place)
    }

    // MARK: Sending

    /// One that was chosen.
    private func send(_ work: Work) async throws {
        let title = work.title
        guard let state = State(rawValue: title.sync), state.isPicked, !title.path.isEmpty else { return }
        // Further already, for another title of the file: never back.
        if title.isSeries, let last = work.last, let sent = sentPlaces[title.titleId], sent.place >= last, sent.at.timeIntervalSinceNow > -900 {
            return try await save(title, .left)
        }
        // Chosen before this Mac could tell.
        if try await isKnownOnSite(work, id: title.titleId) {
            changed += 1
            return try await save(title, .left)
        }
        try checkOwner()
        let page = try await getDetails(movieId: title.path)
        let mark: (voice: MovieVoiceActing, season: MovieSeason?, episode: MovieEpisode?)
        if title.isSeries {
            guard let last = work.last else { return try await save(title, .noEpisode) }
            let look = try await look(page, for: .mark(last))
            guard let found = look.mark(last) else { return try await save(title, look.places.contains(last) ? .premium : .noEpisode) }
            mark = found
        } else {
            guard let voice = Self.acting(page) else { return try await save(title, .refused) }
            mark = (voice, nil, nil)
        }
        // As it is this very moment: it may have been watched further since it was shown.
        let (answer, site) = try await answer(work, id: title.titleId, isFirst: false)
        if !work.isLinked, !SeasonCard.fits(page.nameRussian, last: work.last) { return try await save(title, .unsure) }
        if answer == .add, !work.isLinked, hasNamesake(page) { return try await save(title, .namesake) }
        let isOurs = site != nil && Defaults[.sentImports].contains { id, sent in
            id != title.id && sent.titleId == title.titleId && sent.outcome == .sent && EpisodePlace(season: sent.season, episode: sent.episode) == site
        }
        guard ImportSyncRule.confirms(state, answer, seen: Self.place(title.sitePlace), now: site, isOurs: isOurs) else {
            changed += 1
            return try await save(title, ImportSyncRule.instead(state, answer), sitePlace: site)
        }
        try await send(title, acting: mark.voice, season: mark.season, episode: mark.episode, minutes: title.minutes > 0 ? title.minutes : Double(page.duration ?? (title.isSeries ? 45 : 90)))
    }

    private func send(_ title: ImportedTitle, acting: MovieVoiceActing, season: MovieSeason?, episode: MovieEpisode?, minutes: Double) async throws {
        // Deleted while its page was being read, or no longer chosen.
        let now = try await read { db in try ImportedTitle.where { $0.id.eq(title.id) }.fetchOne(db) }
        guard now?.sync == title.sync else { return }
        try checkOwner()
        // Before it's sent: the site's list may come right after.
        remember(title.titleId, season?.seasonId, episode?.episodeId)
        Defaults[.sentImports][title.id] = SentImport(titleId: title.titleId, at: Date.now.timeIntervalSince1970, season: season?.seasonId ?? "", episode: episode?.episodeId ?? "")
        if let season, let episode, let place = EpisodePlace(season: season.seasonId, episode: episode.episodeId) { sentPlaces[title.titleId] = (place, .now) }
        let length = Int(minutes * 60)
        let asked = Date.now.timeIntervalSince1970
        let (owner, pacer) = (owner, pacer)
        // Its own task: once begun, it's seen through and written down, also when «Остановить» is pressed in the middle.
        // Otherwise a film would be on the site without «Просмотрен».
        try await Task {
            await SiteMarks.shared.report(SiteMark(acting: acting, season: season, episode: episode, position: length, total: length), of: owner)
            guard SiteAccount.isCurrent(owner) else { throw CancellationError() }
            // Still waiting: it goes out by itself later.
            let isWaiting = Defaults[.waitingSiteMarks].contains { $0.acting.voiceId == title.titleId }
            let isSent = Defaults[.sentMarks][title.titleId].map { $0 >= asked } ?? false
            // Another report took it along.
            if isSent, !isWaiting, Defaults[.sentImports][title.id]?.outcome == .waiting { Defaults[.sentImports][title.id]?.outcome = .sent }
            try await save(title, isWaiting || isSent ? .sent : .refused, isSure: true)
            guard isWaiting || isSent, !title.isSeries else { return }
            // «Просмотрен»; kept on disk until the site has it.
            await SiteWatchedQueue.shared.run {
                guard SiteAccount.isCurrent(owner) else { return }
                await ImportPacer.$current.withValue(pacer) { await WatchLibrary.tick(title.titleId, true) }
            }.value
        }.value
    }

    private func remember(_ id: String, _ season: String?, _ episode: String?) {
        Defaults[.syncedImports].insert(Self.key(id, season ?? "", episode ?? ""))
    }

    nonisolated static func key(_ id: String, _ season: String, _ episode: String) -> String {
        let place = EpisodePlace(season: season, episode: episode)
        return "\(id)|\(place.map { "\($0.season)" } ?? "")|\(place.map { "\($0.episode)" } ?? "")"
    }

    /// Of a film.
    private static func acting(_ page: MovieDetailed) -> MovieVoiceActing? {
        let offered = (page.voiceActing ?? []).filter { Defaults[.isUserPremium] != nil || !$0.isPremium }
        return offered.first { $0.translatorId == page.series?.acting } ?? offered.first(where: \.isSelected) ?? offered.first
    }

    /// How it went, with its page on the site. Nothing, when the import was deleted meanwhile, or brought more of it, or
    /// it was chosen otherwise; `isSure`: it did happen, whatever was chosen since.
    private func save(_ title: ImportedTitle, _ state: State, sitePlace: EpisodePlace? = nil, isSure: Bool = false, last: EpisodePlace? = nil) async throws {
        let owner = owner
        try await database.write { db in
            guard try SiteAccount.active(db) == owner else { throw CancellationError() }
            guard var now = try ImportedTitle.where({ $0.id.eq(title.id) }).fetchOne(db) else { return }
            // Linked to another page meanwhile: this answer is about the one before.
            if let link = Defaults[.importLinks][title.id], link.titleId != title.titleId { return }
            (now.titleId, now.path, now.poster) = (title.titleId, title.path, title.poster)
            // An import in the middle of it brought more: that's to be asked about.
            let lines = last == nil ? [] : try ImportedEpisode.where { $0.title.eq(title.id) }.fetchAll(db)
            let isSame = now.sync == title.sync && (last == nil || last == ImportSyncRule.last(lines.map { ($0.season, $0.episode) }))
            if isSame || (isSure && !now.sync.isEmpty) {
                now.sync = state.rawValue
                now.sitePlace = sitePlace.map(Self.written) ?? ""
            }
            try ImportedTitle.upsert { ImportedTitle.Draft(now) }.execute(db)
        }
    }
}
