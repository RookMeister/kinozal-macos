import SwiftUI

enum BookmarkFilters: LocalizedStringKey, CaseIterable, Identifiable {
    case added = "key.filters.date"
    case year = "key.filters.year"
    case popular = "key.filters.popular"

    var id: BookmarkFilters {
        self
    }

    /// Its name in the site's addresses.
    var siteName: String {
        switch self {
        case .added: "added"
        case .year: "year"
        case .popular: "popular"
        }
    }
}
