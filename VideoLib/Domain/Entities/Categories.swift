import SwiftUI

enum Categories: LocalizedStringKey, CaseIterable, Hashable, Codable {
    case hot = "key.filters.hot"
    case watchingNow = "key.filters.watching_now"
    case newest = "key.filters.newest"
    /// What the site has announced and doesn't have yet.
    case announced = "key.filters.announced"
    case latest = "key.filters.latest"
    case popular = "key.filters.popular"
    case soon = "key.filters.soon"

    var localized: String {
        rawValue.toString() ?? ""
    }
}
