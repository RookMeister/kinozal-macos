import Defaults
import Dependencies
import Foundation
import Observation
import SQLiteData

extension SiteVoices: Defaults.Serializable {}

extension Defaults.Keys {
    /// By the site's number of a series: what its voice-overs have, as far as they were looked through.
    static let siteVoices = Key<[String: SiteVoices]>("site_voices", default: [:])
    /// What a build before `SiteAccess` gave up, and it may have been a refusal of the site, was set to be asked about anew.
    static let importRefusalsRenewed = Key<Bool>("import_refusals_renewed", default: false)
}

/// A series' page, with the voice-overs in the order they're asked about.
struct SiteLook: Sendable {
    let voices: [MovieVoiceActing]
    let offers: [SiteVoices.Offer]
    var known: SiteVoices

    var places: [EpisodePlace] { known.places }
    var isWhole: Bool { known.isWhole(offers) }
    var count: Int { known.count(offers) }

    static func key(_ voice: MovieVoiceActing) -> String { [voice.translatorId, voice.isCamrip, voice.isAds, voice.isDirector].joined(separator: "|") }

    /// What a mark is sent with.
    func mark(_ place: EpisodePlace) -> (voice: MovieVoiceActing, season: MovieSeason, episode: MovieEpisode)? {
        guard let key = known.voice(for: place, among: offers), let voice = voices.first(where: { Self.key($0) == key }) else { return nil }
        let episode = MovieEpisode(episodeId: "\(place.episode)", name: "Серия \(place.episode)", isSelected: false, url: nil)
        return (voice, MovieSeason(seasonId: "\(place.season)", name: "Сезон \(place.season)", episodes: [episode], isSelected: false, url: nil), episode)
    }

    static func seasons(_ places: [EpisodePlace]) -> [MovieSeason] {
        Dictionary(grouping: places, by: \.season).sorted { $0.key < $1.key }.map { season, places in
            MovieSeason(seasonId: "\(season)", name: "\(season) сезон", episodes: Set(places.map(\.episode)).sorted().map { MovieEpisode(episodeId: "\($0)", name: "\($0) серия", isSelected: false, url: nil) }, isSelected: false, url: nil)
        }
    }
}

extension ImportSync {
    /// The page's own voice-over comes with it. `most`: how many of the others are asked about, one at a time, until
    /// there's what's needed; only as many as the person pressed for. `seen`: after each. What came is kept, also when it's cut short.
    func look(_ page: MovieDetailed, for need: SiteVoices.Need, most: Int, seen: (SiteLook) async throws -> Void = { _ in }) async throws -> SiteLook {
        @Dependency(\.movieDetailsRepository) var movieDetailsRepository
        @Dependency(\.defaultDatabase) var database
        let id = page.movieId.id ?? ""
        let voices = page.voiceActing ?? []
        let own = voices.first { $0.isSelected && $0.translatorId == page.series?.acting } ?? voices.first { $0.translatorId == page.series?.acting }
        let here = try await database.read { db in try Viewing.where { $0.titleId.eq(id) }.fetchAll(db) }.filter { !$0.isDeleted && !$0.acting.isEmpty }.max { $0.endedAt < $1.endedAt }?.acting
        let first = [own, voices.first(where: \.isSelected), voices.first { $0.translatorId == here }].compactMap { $0.map(SiteLook.key) }
        let offers = SiteVoices.ordered(voices.map { .init(key: SiteLook.key($0), isClosed: $0.isPremium && Defaults[.isUserPremium] == nil) }, first: first)
        var look = SiteLook(voices: voices, offers: offers, known: Defaults[.siteVoices][id] ?? SiteVoices())
        if most > 0 { look.known = look.known.fresh(need, among: offers, now: .now) }
        if let own, let seasons = page.series?.seasons, !seasons.isEmpty { look.known.add(SiteLook.key(own), Self.places(seasons), now: .now) }
        keep(look, id)
        try await seen(look)
        var failed: Set<String> = []
        var asked = 0
        // One is needed, when the page came without its list.
        while asked < max(most, look.places.isEmpty ? 1 : 0), let next = look.known.next(need, among: offers, failed: failed), let voice = voices.first(where: { SiteLook.key($0) == next.key }) {
            // A page of its own instead of a list.
            guard voice.url == nil, !id.isEmpty else { failed.insert(next.key); continue }
            try Task.checkCancellation()
            asked += 1
            do {
                look.known.add(next.key, Self.places(try await movieDetailsRepository.getSeriesSeasons(movieId: id, voiceActing: voice, favs: page.favs)), now: .now)
            } catch VideoLibError.parseJson {
                // It answered, with an error of its own: maybe only of this one.
                failed.insert(next.key)
            }
            keep(look, id)
            try await seen(look)
        }
        return look
    }

    private func keep(_ look: SiteLook, _ id: String) {
        guard !id.isEmpty, !look.places.isEmpty else { return }
        if Defaults[.siteVoices][id] != look.known { Defaults[.siteVoices][id] = look.known }
        let seasons = SiteSeasons(look.places, isWhole: look.isWhole)
        if Defaults[.siteSeasons][id] != seasons { Defaults[.siteSeasons][id] = seasons }
    }
}

/// The same for a window: the page's own voice-over at once, and by «Проверить остальные» a few of the others.
@MainActor
@Observable
final class VoiceLook {
    private(set) var places: [EpisodePlace] = []
    private(set) var isWhole = false
    private(set) var isLooking = false
    private(set) var problem: String?
    private(set) var count = 0
    private(set) var total = 0
    /// What was looked for is there, or there's nothing more to look through.
    private(set) var isSettled = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var page: MovieDetailed?

    var progress: String { total > 1 && count > 0 ? "Смотрим остальные озвучки: \(count) из \(total)" : "Узнаём, какие серии есть на сайте…" }
    /// How much of the site this is.
    var seen: String? { isLooking || isWhole || total < 2 || places.isEmpty ? nil : "Просмотрено озвучек: \(count) из \(total)" }

    /// «Проверить остальные», and how many of them a press takes.
    var further: String? {
        guard !isLooking, !isWhole, total > count, count > 0 else { return nil }
        return total - count > ImportPace.voices ? "Проверить ещё \(ImportPace.voices)" : "Проверить остальные"
    }

    func start(_ page: MovieDetailed, for need: SiteVoices.Need) {
        clear()
        self.page = page
        run(need, most: 0, isPressed: false)
    }

    func start(at path: String, for need: SiteVoices.Need, isPressed: Bool = false) {
        clear()
        run(need, most: 0, isPressed: isPressed, path)
    }

    /// By a press only. `path`: when the page isn't here yet.
    func goOn(at path: String = "", for need: SiteVoices.Need) { run(need, most: ImportPace.voices, isPressed: true, path) }

    func stop() {
        task?.cancel()
        isLooking = false
    }

    func clear() {
        stop()
        page = nil
        (places, isWhole, problem, count, total, isSettled) = ([], false, nil, 0, 0, false)
    }

    private func run(_ need: SiteVoices.Need, most: Int, isPressed: Bool, _ path: String = "") {
        @Dependency(\.getMovieDetailsUseCase) var getDetails
        task?.cancel()
        (isLooking, problem) = (true, nil)
        task = Task {
            do {
                let read: @MainActor () async throws -> Void = {
                    let page = if let page = self.page { page } else { try await getDetails(movieId: path) }
                    try Task.checkCancellation()
                    self.page = page
                    let look = try await ImportSync.shared.look(page, for: need, most: most) { look in
                        try Task.checkCancellation()
                        (self.places, self.isWhole, self.count, self.total) = (look.places, look.isWhole, look.count, look.offers.count)
                    }
                    self.isSettled = look.isWhole || look.known.has(need, among: look.offers)
                }
                // A page that's here with its episodes asks for nothing.
                try await ImportGate.byHand(isPressed: isPressed, read)
                guard !Task.isCancelled else { return }
                if places.isEmpty { problem = "Сайт не отдал список серий." }
            } catch {
                guard !Task.isCancelled else { return }
                problem = ImportGate.why(error) ?? (places.isEmpty ? "Сайт не отдал список серий." : "Сайт не ответил, остальные озвучки не просмотрены.")
            }
            isLooking = false
        }
    }
}
