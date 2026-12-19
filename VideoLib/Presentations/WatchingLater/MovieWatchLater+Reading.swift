import Foundation

/// What the site's lines on a card of «Досмотреть» say.
extension MovieWatchLater {
    /// A fresh copy of the list with the ids the titles had in `old`: each fetch makes new ones, which would redraw
    /// every card and lose a row's scroll position although nothing changed.
    static func keepingIds(_ movies: [MovieWatchLater], from old: [MovieWatchLater]) -> [MovieWatchLater] {
        guard !old.isEmpty else { return movies }
        let ids = Dictionary(old.map { ($0.watchLaterId, $0.id) }, uniquingKeysWith: { first, _ in first })
        var used: Set<UUID> = []
        return movies.map { movie in
            guard let id = ids[movie.watchLaterId], used.insert(id).inserted else { return movie }
            return MovieWatchLater(
                watchLaterId: movie.watchLaterId, name: movie.name, cover: movie.cover, details: movie.details,
                watchingInfo: movie.watchingInfo, date: movie.date, buttonText: movie.buttonText, dataId: movie.dataId,
                watched: movie.watched, id: id
            )
        }
    }

    /// Where you are in each series not marked watched, by its number on the site.
    static func places(in list: [MovieWatchLater]) -> [String: EpisodePlace] {
        var places: [String: EpisodePlace] = [:]
        for movie in list where !movie.watched {
            if let id = movie.watchLaterId.id, let place = movie.place { places[id] = place }
        }
        return places
    }

    /// A title from a «Буду смотреть» bookmark folder, not in the site's continue list (so without its number there).
    init(planned movie: MovieSimple) {
        self.init(
            watchLaterId: movie.movieId, name: movie.name ?? "", cover: movie.poster ?? "", details: movie.details ?? "",
            watchingInfo: "", date: "", buttonText: nil, dataId: "", watched: false
        )
    }

    var isFromBookmarks: Bool { dataId.isEmpty }

    /// The title as a link target (its page, or straight into the player).
    var simple: MovieSimple {
        MovieSimple(movieId: watchLaterId, name: name, poster: cover)
    }

    /// Where you are, from «1 сезон 7 серия (Дубляж)»; nil for a film.
    var place: EpisodePlace? { EpisodePlace(watchingInfo) }

    /// Its voice-over, from the same line.
    var voice: String? { watchingInfo.firstMatch(of: #/\(([^)]+)\)/#).map { String($0.1) } }

    /// «смотреть ещё 12 серий в 2 сезоне» → «Ещё 12 серий»; «смотреть следующий 4 сезон», «доступен 2 сезон от …» →
    /// «След. 4 сезон».
    var episodesLeft: String? {
        guard let text = buttonText else { return nil }
        if let match = text.range(of: "(следующий|доступен)\\s+\\d+\\s+сезон", options: [.regularExpression, .caseInsensitive]),
           let number = text[match].range(of: "\\d+", options: .regularExpression)
        {
            return "След. \(text[match][number]) сезон"
        }
        guard let match = text.range(of: "ещ[её]\\s+\\d+\\s+\\S+", options: [.regularExpression, .caseInsensitive])
        else { return nil }
        let words = text[match].split(whereSeparator: \.isWhitespace).dropFirst()
        return (["Ещё"] + words.map(String.init)).joined(separator: " ")
    }

    /// «(2017-2021, проект завершен)» → «2017–2021», «(2011 - ...)» → «2011–…».
    var years: String {
        details
            .replacingOccurrences(of: "[()]", with: "", options: .regularExpression)
            .replacingOccurrences(of: ",\\s*проект завершен", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\s*-\\s*\\.\\.\\.", with: "–…", options: .regularExpression)
            .replacingOccurrences(of: "\\s*-\\s*", with: "–", options: .regularExpression)
            .trim()
    }

    /// A series: it has a season in «where you are», or its years are still open («2011–…»).
    var isSeries: Bool {
        if watchingInfo.contains("сезон") || details.contains("...") || details.contains("–…") { return true }
        // A folder's card says «1999-2008, США, …» for a series that has ended.
        return isFromBookmarks && details.range(of: "^\\s*\\d{4}\\s*[-–]", options: .regularExpression) != nil
    }

    /// «(2017-2021, проект завершен)»: nothing more comes out.
    var hasEnded: Bool {
        details.range(of: "заверш[её]н", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A series whose every episode out is watched: the site offers nothing more («смотреть ещё N серий», «следующий
    /// сезон», «доступен N сезон»).
    var isCaughtUp: Bool {
        isSeries && (buttonText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    /// The same with the season's schedule at hand: «доступна 7 серия от …» for a season of six is another voice-over
    /// numbering its episodes its own way, not something left to watch.
    func isCaughtUp(airing: SeasonAiring?) -> Bool {
        if isCaughtUp { return true }
        guard let place, let airing, airing.ends(at: place) else { return false }
        return buttonText?.range(of: "доступн\\S*\\s+\\d+\\s+сери", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The day the site has it last watched.
    func day(now: Date) -> Date? { ActivityDate.parse(date, now: now) }

    /// Caught up, and its last episode wasn't left partway on this Mac: there's nothing to go on with.
    func hasNothingLeft(airing: SeasonAiring?, entry: WatchHistory?, now: Date) -> Bool {
        isCaughtUp(airing: airing) && entry?.isPartway(at: place, siteDay: day(now: now)) != true
    }
}
