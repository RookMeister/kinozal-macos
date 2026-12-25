import Defaults
import Foundation
import SQLiteData

extension Defaults.Keys {
    /// The voice-overs' names by their number on the site (the same number on every title), as their pages showed them:
    /// «Новые серии» names a voice-over, this Mac's history numbers it.
    static let actingNames = Key<[String: String]>("acting_names", default: [:])
}

// `LocalWatched` read from the journal and the settings.
extension LocalWatched {
    /// The rule, with the names of the voice-overs this Mac knows.
    func isWatched(_ titleId: String?, _ place: EpisodePlace?, voice: WatchVoice = .any) -> Bool {
        isWatched(titleId, place, voice: voice, names: Defaults[.actingNames])
    }

    /// A title's voice-overs, by number: kept for «Новые серии».
    static func rememberNames(_ actings: [MovieVoiceActing]) {
        var names = Defaults[.actingNames]
        for acting in actings where !acting.translatorId.isEmpty && !acting.name.isEmpty {
            names[acting.translatorId] = acting.name
        }
        if names != Defaults[.actingNames] { Defaults[.actingNames] = names }
    }

    /// `titleIds`: only these titles (all, when nil).
    static func read(_ db: Database, titleIds: Set<String>? = nil) throws -> LocalWatched {
        let forgotten = Defaults[.placesForgottenAt]
        let viewings = try Viewing.fetchAll(db).filter { (!$0.isDeleted || $0.isUntick) && titleIds?.contains($0.titleId) ?? true }
        return from(viewings.map { Line($0, forgotten: forgotten) })
    }
}

extension LocalWatched.Line {
    init(_ viewing: Viewing, forgotten: [String: Double]) {
        self.init(
            titleId: viewing.titleId, season: viewing.season, episode: viewing.episode, acting: viewing.acting, voice: viewing.voice,
            endedAt: viewing.endedAt, finished: viewing.finished, isFromSite: viewing.source == .site,
            isOnlyPlace: viewing.source == .place, isLook: viewing.isLook, isByHand: viewing.source == .manual,
            isUntick: viewing.isUntick, isPlayed: viewing.isPlayed(forgotten)
        )
    }
}

/// Where the site has you in a series: where to go on, and which releases are news. Only for one in your list there: for
/// any other the site's page picks an episode anyway (often the last), which isn't where you stopped.
struct SiteStop: Equatable, Sendable {
    let place: EpisodePlace

    /// The episode a title's page has picked, when the title is in your list on the site.
    init?(_ series: Series?, titleId: String?) {
        guard Defaults[.isLoggedIn], let series, let titleId, Defaults[.titleMarks][titleId] != nil,
              let place = EpisodePlace(season: series.season, episode: series.episode)
        else { return nil }
        self.init(place: place)
    }

    init(place: EpisodePlace) {
        self.place = place
    }

    /// Where the site's list has you in each series (not marked watched there), by number: «2 сезон 11 серия (Дубляж)».
    static func all(in list: [MovieWatchLater]) -> [String: SiteStop] {
        var stops: [String: SiteStop] = [:]
        for movie in list where !movie.watched {
            guard let id = movie.watchLaterId.id, let place = movie.place else { continue }
            stops[id] = SiteStop(place: place)
        }
        return stops
    }

    /// You got to that episode, on whatever device: its release is no news, though it isn't ticked.
    func reaches(_ other: EpisodePlace?) -> Bool {
        other.map { $0 <= place } ?? false
    }
}
