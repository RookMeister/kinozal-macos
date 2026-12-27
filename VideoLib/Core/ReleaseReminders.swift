import Defaults
import Foundation

/// КиноЗал: a title the site doesn't have yet, asked about with «Напомнить о выходе» on its page. The user's
/// other devices have it too (see `HistorySync`); each looks at the title's page now and then until there's something to
/// play.
struct ReleaseReminder: Codable, Hashable, Identifiable, Defaults.Serializable {
    var movie: MovieSimple
    /// The page's «Дата выхода», as the site writes it.
    var releaseDate: String?
    /// When its page was first seen with something to play.
    var availableSince: Date?
    var checkedAt: Date

    var id: String { movie.movieId }
    var day: Date? { releaseDate.flatMap { ReleaseDay.parse($0) } }

    private init(movie: MovieSimple, releaseDate: String?, checkedAt: Date) {
        self.movie = movie
        self.releaseDate = releaseDate
        self.checkedAt = checkedAt
    }

    init(_ details: MovieDetailed, movieId: String, now: Date) {
        movie = MovieSimple(movieId: movieId, name: details.nameRussian, poster: details.poster.isEmpty ? details.hposter : details.poster)
        releaseDate = details.releaseDate
        checkedAt = now
    }

    /// Set on another device, and its page isn't looked at here yet.
    var isNewHere: Bool { checkedAt == .distantPast }

    /// Once a day before its date; from that day on (or without one) every three hours.
    func isDue(now: Date) -> Bool {
        guard availableSince == nil else { return false }
        let isAhead = day.map { $0 > now } ?? false
        return now.timeIntervalSince(checkedAt) >= (isAhead ? 24 : 3) * 3600
    }
}

extension ReleaseReminder {
    /// What the devices tell each other of it; an empty text: not known. When its page was looked at is each one's own.
    struct Shared: Codable {
        let name: String
        let path: String
        let poster: String
        let released: String
    }

    var shared: Shared {
        Shared(name: movie.name ?? "", path: movie.movieId, poster: movie.poster ?? "", released: releaseDate ?? "")
    }

    /// The list with another device's change of the one with this number; nil: it was taken off there.
    static func taking(_ shared: Shared?, id: String, into list: [ReleaseReminder]) -> [ReleaseReminder] {
        guard let shared else { return list.filter { $0.id.id != id } }
        // Not a title's page: there would be nothing to look at.
        guard shared.path.id == id else { return list }
        func text(_ text: String) -> String? { text.isEmpty ? nil : text }

        var list = list
        let movie = MovieSimple(movieId: shared.path, name: text(shared.name), poster: text(shared.poster))
        if let index = list.firstIndex(where: { $0.id.id == id }) {
            list[index].movie = movie
            list[index].releaseDate = text(shared.released)
        } else {
            list.append(ReleaseReminder(movie: movie, releaseDate: text(shared.released), checkedAt: .distantPast))
        }
        return list
    }
}

extension Defaults.Keys {
    static let releaseReminders = Key<[ReleaseReminder]>("release_reminders", default: [])
}

extension MovieDetailed {
    /// There's something to play on its page.
    var isOut: Bool { available && !comingSoon && voiceActing?.isEmpty == false }
}
