import Defaults
import Foundation

/// КиноЗал: a title the site doesn't have yet, asked about with «Напомнить о выходе» on its page. Kept on this Mac; its
/// page is looked at now and then until there's something to play.
struct ReleaseReminder: Codable, Hashable, Identifiable, Defaults.Serializable {
    let movie: MovieSimple
    /// The page's «Дата выхода», as the site writes it.
    var releaseDate: String?
    /// When its page was first seen with something to play.
    var availableSince: Date?
    var checkedAt: Date

    var id: String { movie.movieId }
    var day: Date? { releaseDate.flatMap { ReleaseDay.parse($0) } }

    init(_ details: MovieDetailed, movieId: String, now: Date) {
        movie = MovieSimple(movieId: movieId, name: details.nameRussian, poster: details.poster.isEmpty ? details.hposter : details.poster)
        releaseDate = details.releaseDate
        checkedAt = now
    }

    /// Once a day before its date; from that day on (or without one) every three hours.
    func isDue(now: Date) -> Bool {
        guard availableSince == nil else { return false }
        let isAhead = day.map { $0 > now } ?? false
        return now.timeIntervalSince(checkedAt) >= (isAhead ? 24 : 3) * 3600
    }
}

extension Defaults.Keys {
    static let releaseReminders = Key<[ReleaseReminder]>("release_reminders", default: [])
}

extension MovieDetailed {
    /// There's something to play on its page.
    var isOut: Bool { available && !comingSoon && voiceActing?.isEmpty == false }
}
