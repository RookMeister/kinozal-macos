import Foundation

struct MovieGenre: Codable, Named {
    let name: String
    let genreId: String
    let id: UUID

    /// The site lists its announcements where a genre's titles would be.
    static let announcedId = "announce"

    init(name: String, genreId: String, id: UUID = .init()) {
        self.name = name
        self.genreId = genreId
        self.id = id
    }
}
