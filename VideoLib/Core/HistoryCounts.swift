import Foundation

/// How much there is in «История». A title counts once, however many of its episodes there are; so does an episode
/// watched twice.
struct HistoryCounts: Equatable, Sendable {
    struct Line: Hashable, Sendable {
        let titleId: String
        let isSeries: Bool
        /// Which episode of the title.
        let item: String
    }

    private(set) var viewings = 0
    private(set) var series = 0
    private(set) var episodes = 0
    private(set) var films = 0

    init(_ lines: [Line] = []) {
        viewings = lines.count
        episodes = Set(lines.filter(\.isSeries)).count
        series = Set(lines.lazy.filter(\.isSeries).map(\.titleId)).count
        films = Set(lines.lazy.filter { !$0.isSeries }.map(\.titleId)).count
    }

    var titles: Int { series + films }

    /// «14 254 просмотра · 338 сериалов · 288 фильмов», without what there's none of.
    var text: String? {
        Self.list(viewings > 0 ? viewings.counted("просмотр", "просмотра", "просмотров") : nil, Self.series(series), Self.films(films), by: " · ")
    }

    var seriesText: String? {
        Self.list(Self.series(series), episodes > 0 ? episodes.counted("серия", "серии", "серий") : nil, by: " · ")
    }

    var filmsText: String? { Self.films(films) }

    /// «Найдено: 3 сериала, 1 фильм».
    var foundText: String? { Self.list(Self.series(series), Self.films(films), by: ", ").map { "Найдено: " + $0 } }

    private static func series(_ count: Int) -> String? { count > 0 ? count.counted("сериал", "сериала", "сериалов") : nil }
    private static func films(_ count: Int) -> String? { count > 0 ? count.counted("фильм", "фильма", "фильмов") : nil }

    private static func list(_ parts: String?..., by separator: String) -> String? {
        let parts = parts.compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: separator)
    }
}
