import Foundation

/// КиноЗал: what the site tells of a title without opening its page (its own card over a poster).
struct QuickInfo: Hashable, Codable, Sendable {
    /// «Жанр», «Режиссер», «В ролях», as the site has them.
    struct Row: Hashable, Codable, Sendable {
        let label: String
        let values: [String]
    }

    let title: String
    let description: String
    /// The site's own rating, and the two others, when there are votes.
    let rating: Float?
    let imdb: Float?
    let kinopoisk: Float?
    let rows: [Row]

    var isEmpty: Bool { description.isEmpty && rows.isEmpty }
}
