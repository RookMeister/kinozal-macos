import AVFoundation
import Defaults
import SwiftUI

extension PremiumGate: Defaults.Serializable {}

extension Defaults.Keys {
    static let mirror = Key<URL>("mirror", default: Const.mirror)
    static let defaultQuality = Key<DefaultQuality>("default_quality", default: .highest) // ready to play in one press

    static let playerFullscreen = Key<Bool>("player_fullscreen", default: false)
    static let hideMainWindow = Key<Bool>("hide_main_window", default: false)
    static let spatialAudio = Key<SpatialAudio>("spatial_audio", default: .off)
    static let videoGravity = Key<VideoGravity>("video_gravity", default: .fit)
    static let ambientLight = Key<Bool>("ambient_light", default: false)
    static let maxConcurrentDownloads = Key<Int>("max_concurrent_downloads", default: 5)
    static let mediaControlButtonIsSeeking = Key<Bool>("media_control_button_is_seeking", default: false)
    static let rate = Key<Float>("rate", default: 1.0)
    static let volume = Key<Float>("volume", default: 1.0)
    static let isMuted = Key<Bool>("is_muted", default: false)

    static let cache = Key<Cache>("cache", default: .all)

    static let useHeaders = Key<Bool>("use_headers", default: true)
    /// The site's Android app version for its headers, refreshed from the site at launch once its address is set.
    static let siteAppVersion = Key<String>("site_app_version", default: Const.siteAppVersion)
    static let isUserPremium = Key<Int?>("is_user_premium", default: nil)
    static let isLoggedIn = Key<Bool>("is_logged_in", default: false)
    /// Whether the signed-in account may use the site's sections (see `PremiumRule`).
    static let premiumGate = Key<PremiumGate>("premium_gate", default: .open)
    /// Until when its premium is paid, as the site last said.
    static let premiumPaidUntil = Key<Date?>("premium_paid_until", default: nil)

    /// The version «Что нового» was last shown for.
    static let whatsNewSeen = Key<String?>("whats_new_seen", default: nil)

    /// The next episode starts on its own when one ends (the last minute counts down to it).
    static let autoNextEpisode = Key<Bool>("auto_next_episode", default: true)
    /// A title's page plays its trailer in the banner, without sound, as Apple TV does.
    static let bannerTrailers = Key<Bool>("banner_trailers", default: true)
    /// The quality last picked for each title (its id → «1080p»), in the watch and download sheets or in the player:
    /// it comes back for that title, before the default quality.
    static let titleQualities = Key<[String: String]>("title_qualities", default: [:])
}
