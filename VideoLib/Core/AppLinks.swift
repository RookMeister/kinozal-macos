import Foundation

/// Every public link of the project in one place: the repository, the Telegram channel and the update feed.
/// The values are placeholders until they are decided; the UI shows a link only once it is set (`isSet`).
enum AppLinks {
    static let repository = URL(string: "https://github.com/SashaEee/kinopohuy-macos")!
    static let releases = URL(string: "https://github.com/SashaEee/kinopohuy-macos/releases")!
    static let issues = URL(string: "https://github.com/SashaEee/kinopohuy-macos/issues")!
    static let telegram = URL(string: "https://t.me/CHANNEL")!

    /// Sparkle's update feed; Info.plist's SUFeedURL carries the same value.
    static let appcast = URL(string: "https://sashaeee.github.io/kinopohuy-macos/appcast.xml")!

    /// The upper-case words that mark a value as not decided yet.
    private static let placeholderMarkers = ["OWNER", "REPO", "CHANNEL", "USERNAME", "PAGE_ID"]

    /// Whether a link has been filled in (placeholders stay hidden in the UI).
    static func isSet(_ url: URL) -> Bool {
        isSet(url.absoluteString)
    }

    /// Whether a value (a link) has been filled in.
    static func isSet(_ value: String) -> Bool {
        !value.isEmpty && !placeholderMarkers.contains { value.contains($0) }
    }
}
