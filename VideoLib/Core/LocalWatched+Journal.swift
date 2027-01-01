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

    /// `titleId`: only this title (all, when nil).
    static func read(_ db: Database, titleId: String? = nil) throws -> LocalWatched {
        let forgotten = Defaults[.placesForgottenAt]
        let viewings = if let titleId { try Viewing.where { $0.titleId.eq(titleId) }.fetchAll(db) } else { try Viewing.fetchAll(db) }
        return from(viewings.filter { !$0.isDeleted || $0.isUntick }.map { Line($0, forgotten: forgotten) })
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

/// Where the lists have you in a series: which releases are news. A title's page goes by «История» (see `LastEpisode`).
struct SiteStop: Equatable, Sendable {
    let place: EpisodePlace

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
