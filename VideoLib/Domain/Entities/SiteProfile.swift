import Defaults
import Foundation

/// The site account's nickname and avatar (nil: none set, the site's stand-in).
struct SiteProfile: Codable, Hashable, Sendable, Defaults.Serializable {
    let nickname: String
    let avatar: String?
}

extension Defaults.Keys {
    /// Kept between launches, so the sidebar shows who's signed in at once; refreshed once a day.
    static let siteProfile = Key<SiteProfile?>("site_profile", default: nil)
    /// When the profile was last read from the site.
    static let siteProfileCheckedAt = Key<Date>("site_profile_checked_at", default: .distantPast)
}
