import SwiftUI

/// «Как часто» in the updates settings, as the seconds Sparkle keeps.
enum UpdateInterval: Double, CaseIterable, Identifiable {
    /// The app asks at every launch by itself (AppDelegate); ten years keep Sparkle's own schedule quiet meanwhile.
    /// Not 0: Sparkle takes that for automatic checks being off. Info.plist's SUScheduledCheckInterval is the same.
    case atLaunch = 315_576_000
    case daily = 86400
    case weekly = 604_800
    case monthly = 2_629_800

    /// Sparkle keeps any number of seconds: the closest option. Less than a day is the former «Ежечасно», now «При запуске».
    init(seconds: TimeInterval) {
        self = seconds < Self.daily.rawValue
            ? .atLaunch
            : Self.allCases.min { abs($0.rawValue - seconds) < abs($1.rawValue - seconds) } ?? .atLaunch
    }

    var id: Self {
        self
    }

    var localizedKey: LocalizedStringKey {
        switch self {
        case .atLaunch:
            "key.atLaunch"
        case .daily:
            "key.daily"
        case .weekly:
            "key.weekly"
        case .monthly:
            "key.monthly"
        }
    }
}
