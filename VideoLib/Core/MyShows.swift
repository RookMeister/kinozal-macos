import Defaults
import Foundation
import Security

// КиноЗал → MyShows: автоотметки просмотренного через Scrobble API (https://myshows.me/scrobble, нужен MyShows PRO).
// Плеер сообщает, что идёт и докуда досмотрено; от 80% MyShows считает просмотр досмотренным. Запись ждёт
// подтверждения в «Истории просмотров» или подтверждается сама при точном совпадении (по IMDb оно обычно точное).

extension Defaults.Keys {
    /// Отправлять просмотры из плеера в MyShows (при сохранённом токене).
    static let myShowsScrobble = Key<Bool>("myshows_scrobble", default: true)
    /// Кнопка «Отметить просмотренным» отмечает и в MyShows.
    static let myShowsMarkButton = Key<Bool>("myshows_mark_button", default: true)
}

// MARK: - Token

/// The user's MyShows token, kept in the login keychain (never in the preferences, never shown again once saved).
enum MyShowsToken {
    /// «com.kinozal.mac.myshows»; the test build («КиноЗал Тест») keeps a token of its own.
    private static let service = "\(Bundle.main.bundleIdentifier ?? "com.kinozal.mac").myshows"
    private static let account = "scrobble-token"

    static var value: String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        let token = String(decoding: data, as: UTF8.self)
        return token.isEmpty ? nil : token
    }

    static var isSet: Bool { value != nil }

    @discardableResult
    static func save(_ token: String) -> Bool {
        delete()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrLabel as String: "КиноЗал — токен MyShows",
            kSecValueData as String: Data(token.utf8),
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// The API takes ASCII only: a token copied with a Cyrillic letter in it is caught here, with a clear message.
    static func isWellFormed(_ token: String) -> Bool {
        !token.isEmpty && token.allSatisfy { $0.isASCII && !$0.isWhitespace }
    }
}

// MARK: - What is being watched

/// A film or an episode, as MyShows' scrobble body describes it.
struct MyShowsItem: Sendable, Hashable {
    /// The title on the site (path), to tell sessions apart.
    let siteId: String
    let title: String
    let originalTitle: String?
    let year: Int?
    let imdb: String?
    /// nil for a film.
    private(set) var season: Int?
    private(set) var episode: Int?
    private(set) var episodeTitle: String?
    /// Minutes, when known.
    var runtime: Int?
    private(set) var dubTeam: String?

    /// «Фильм», «2 сезон, 5 серия».
    var label: String {
        if let season, let episode { return "\(title) · \(season) сезон, \(episode) серия" }
        return title
    }

    var sessionKey: String { "\(siteId)|\(season ?? 0)|\(episode ?? 0)" }

    init(details: MovieDetailed, season: MovieSeason?, episode: MovieEpisode?, episodeTitle: String? = nil, acting: MovieVoiceActing?, runtime: Int? = nil) {
        siteId = details.movieId
        title = details.nameRussian
        originalTitle = details.nameOriginal.flatMap { $0.isEmpty ? nil : $0 }
        year = details.year.flatMap { $0.firstMatch(of: #/(19|20)\d\d/#) }.flatMap { Int($0.output.0) }
        imdb = details.imdbRating?.link.firstMatch(of: #/tt\d{5,10}/#).map { String($0.output) }
        // The site numbers seasons and episodes as plain numbers («1», «12»); anything else isn't sent as a number.
        self.season = episode == nil ? nil : season.flatMap { Int($0.seasonId) }
        self.episode = season == nil ? nil : episode.flatMap { Int($0.episodeId) }
        self.episodeTitle = episodeTitle
        self.runtime = runtime ?? (episode == nil ? details.duration : nil)
        dubTeam = acting?.name.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    /// The same title, another episode or voice-over (the player moves between them in one window).
    func with(season: MovieSeason?, episode: MovieEpisode?, episodeTitle: String?, acting: MovieVoiceActing?, runtime: Int?) -> MyShowsItem {
        var item = self
        item.season = episode == nil ? nil : season.flatMap { Int($0.seasonId) }
        item.episode = season == nil ? nil : episode.flatMap { Int($0.episodeId) }
        item.episodeTitle = episodeTitle
        item.runtime = runtime ?? (episode == nil ? self.runtime : nil)
        item.dubTeam = acting?.name.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        return item
    }

    /// The request body: `movie`, or `show` + `episode`.
    func body(progress: Double) -> [String: Any] {
        var ids: [String: Any] = [:]
        if let imdb { ids["imdb"] = imdb }

        var root: [String: Any] = [
            "progress": (min(100, max(0, progress)) * 10).rounded() / 10,
            "source_app": "kinozal",
            "app_version": AppInfo.version,
        ]
        if let dubTeam { root["dub_team"] = dubTeam }

        // MyShows matches by its own ids and IMDb, else by name: the original name finds more than the Russian one.
        var titleObject: [String: Any] = ["title": originalTitle ?? title]
        if originalTitle != nil { titleObject["original_title"] = originalTitle }
        if let year { titleObject["year"] = year }
        if !ids.isEmpty { titleObject["ids"] = ids }

        if let season, let episode {
            root["show"] = titleObject
            var episodeObject: [String: Any] = ["season": season, "number": episode]
            if let episodeTitle { episodeObject["title"] = episodeTitle }
            if let runtime, runtime > 0 { episodeObject["runtime"] = runtime }
            root["episode"] = episodeObject
        } else {
            if let runtime, runtime > 0 { titleObject["runtime"] = runtime }
            root["movie"] = titleObject
        }
        return root
    }
}

// MARK: - Client

/// What MyShows said last, for Settings: «Отмечено: … (точное совпадение)».
struct MyShowsEvent: Sendable, Equatable {
    enum Outcome: Sendable, Equatable {
        /// Watched (`/stop` at 80% and over): waits in «Ожидают» or confirmed on its own.
        case scrobbled(match: String)
        case started(match: String)
        case failed(String)
    }

    let label: String
    let outcome: Outcome
    let date: Date
}

actor MyShowsScrobbler {
    static let shared = MyShowsScrobbler()

    static let base = URL(string: "https://myshows.me/scrobble/")!
    static let threshold = 80.0
    /// Not more often than one `/pause` in 10 s per session (MyShows' rule).
    static let pauseInterval: TimeInterval = 10

    enum CheckResult: Sendable, Equatable {
        case ok
        case unauthorized
        case failed(String)
    }

    private struct Session {
        var started = false
        var stopped = false
        var lastProgress: Double = -1
        var lastSentAt: Date = .distantPast
        /// What the record is about, for closing it when the app quits mid-viewing.
        var item: MyShowsItem?
    }

    private var sessions: [String: Session] = [:]
    /// Sessions with a request on the way: a report arriving meanwhile is skipped (the actor lets calls interleave at
    /// each await, and two `/start`s for one viewing would make two records).
    private var busy: Set<String> = []
    private let urlSession: URLSession

    /// The latest event, and a stream for Settings to follow it.
    private(set) var lastEvent: MyShowsEvent?
    private var observers: [UUID: AsyncStream<MyShowsEvent>.Continuation] = [:]

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.httpCookieStorage = nil
        urlSession = URLSession(configuration: configuration)
    }

    func events() -> AsyncStream<MyShowsEvent> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<MyShowsEvent>.makeStream()
        observers[id] = continuation
        continuation.onTermination = { _ in Task { await self.removeObserver(id) } }
        return stream
    }

    private func removeObserver(_ id: UUID) {
        observers[id] = nil
    }

    private func publish(_ event: MyShowsEvent) {
        lastEvent = event
        for continuation in observers.values { continuation.yield(event) }
    }

    /// `GET /check`: 200 — the token is taken, 401 — not.
    func check(_ token: String) async -> CheckResult {
        var request = URLRequest(url: Self.base.appending(path: "check"))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let (_, response) = try await urlSession.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200?: return .ok
            case 401?: return .unauthorized
            case let code?: return .failed("MyShows ответил \(code)")
            case nil: return .failed("Нет ответа от MyShows")
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// The player's position, every ~15 s, on pause, on closing and at the end. The first one opens the record
    /// (`/start`), later ones move it (`/pause`, at most every 10 s and only when it moved), past 80% too, so MyShows
    /// sees how far it got. The record is closed (`/stop`, once) at the credits, or past 80% when the viewing ends
    /// (`final`: the player closed, the episode ended or another one was picked). A failed `/stop` is tried again on
    /// the next report.
    func progress(_ item: MyShowsItem, percent: Double, final: Bool = false) async {
        guard Defaults[.myShowsScrobble], let token = MyShowsToken.value else { return }

        let key = item.sessionKey
        // The last report of a viewing waits for one on the way instead of being dropped: it may be the only `/stop`.
        if final {
            for _ in 0 ..< 100 where busy.contains(key) {
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        guard !busy.contains(key) else { return }
        busy.insert(key)
        defer { busy.remove(key) }
        var session = sessions[key] ?? Session()

        // Watched before and now played again from near the start: a rewatch is a new record.
        if session.stopped, percent < 20 { session = Session() }
        guard !session.stopped else {
            sessions[key] = session
            return
        }

        let now = Date()
        session.item = item
        if !session.started {
            if await send("start", item, percent, token: token) != nil {
                session.started = true
                session.lastProgress = percent
                session.lastSentAt = now
            }
        }

        let closes = percent >= 100 || (final && percent >= Self.threshold)
        if session.started, !closes, session.lastSentAt != now {
            guard abs(percent - session.lastProgress) >= 0.1, now.timeIntervalSince(session.lastSentAt) >= Self.pauseInterval else {
                sessions[key] = session
                return
            }
            if await send("pause", item, percent, token: token) != nil {
                session.lastProgress = percent
                session.lastSentAt = now
            }
        }

        if session.started, closes {
            if await send("stop", item, percent, token: token) != nil {
                session.stopped = true
                session.lastProgress = percent
                session.lastSentAt = now
            }
        }

        sessions[key] = session
    }

    /// The app quits with a viewing past 80% still open (the player window didn't get to close it): closed now.
    func closeOpenViewings() async {
        guard Defaults[.myShowsScrobble], let token = MyShowsToken.value else { return }
        for (key, session) in sessions where session.started && !session.stopped && session.lastProgress >= Self.threshold {
            guard let item = session.item, !busy.contains(key) else { continue }
            if await send("stop", item, session.lastProgress, token: token) != nil {
                sessions[key]?.stopped = true
            }
        }
    }

    /// «Отметить просмотренным» without playing: opened and closed at 100%.
    func markWatched(_ item: MyShowsItem) async {
        guard Defaults[.myShowsMarkButton], let token = MyShowsToken.value else { return }
        guard await send("start", item, 100, token: token, quiet: true) != nil else { return }
        if await send("stop", item, 100, token: token) != nil {
            var session = Session()
            session.started = true
            session.stopped = true
            session.lastProgress = 100
            session.lastSentAt = Date()
            sessions[item.sessionKey] = session
        }
    }

    /// One request, with up to three tries on a network error or a 5xx (1 s, then 2 s apart); a 4xx isn't retried.
    /// Returns MyShows' `match` (or "" when absent), nil on failure.
    private func send(_ action: String, _ item: MyShowsItem, _ percent: Double, token: String, quiet: Bool = false) async -> String? {
        var request = URLRequest(url: Self.base.appending(path: action))
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let body = try? JSONSerialization.data(withJSONObject: item.body(progress: percent)) else { return nil }
        request.httpBody = body

        var lastError = "Нет ответа от MyShows"
        for attempt in 0 ..< 3 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(attempt)) }
            do {
                let (data, response) = try await urlSession.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                switch code {
                case 200 ..< 300:
                    let match = json?["match"] as? String ?? ""
                    let scrobbled = json?["action"] as? String == "scrobble"
                    if scrobbled {
                        publish(MyShowsEvent(label: item.label, outcome: .scrobbled(match: match), date: Date()))
                    } else if action == "start", !quiet {
                        publish(MyShowsEvent(label: item.label, outcome: .started(match: match), date: Date()))
                    }
                    return match
                case 401:
                    publish(MyShowsEvent(label: item.label, outcome: .failed("Токен MyShows не принят — обновите его в настройках"), date: Date()))
                    return nil
                case 400 ..< 500:
                    let message = json?["error"] as? String ?? "ошибка \(code)"
                    publish(MyShowsEvent(label: item.label, outcome: .failed("MyShows: \(message)"), date: Date()))
                    return nil
                default:
                    lastError = "MyShows ответил \(code)"
                }
            } catch {
                lastError = error.localizedDescription
            }
        }
        publish(MyShowsEvent(label: item.label, outcome: .failed(lastError), date: Date()))
        return nil
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
