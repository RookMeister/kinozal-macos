import Foundation

/// The app's name, version and credits as the user sees them: the About window, Settings and the menus.
enum AppInfo {
    /// «КиноЗал»: the shown Cyrillic name, not the ASCII bundle name.
    static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: kCFBundleNameKey as String) as? String
            ?? "КиноЗал"
    }

    /// «1.0.0».
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    /// The build number Sparkle compares («64»).
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: kCFBundleVersionKey as String) as? String ?? "—"
    }

    /// «Версия 1.0.0» (the build number stays for Sparkle, not shown).
    static var versionLine: String {
        "Версия \(version)"
    }

    /// «© 2026 КиноЗал» (Info.plist's copyright line, the same text when it's missing).
    static var copyright: String {
        let plist = Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String ?? ""
        return plist.isEmpty ? "© 2026 КиноЗал" : plist
    }

    /// What the app is, in one line under its name.
    static let summary = "Неофициальный клиент для macOS. Ничего не размещает и не распространяет: показывает страницы сайта, адрес которого указали вы."

    /// The credit to the open-source projects this one grew from: the MIT notice stays with every copy.
    static let upstreamCredit = "На основе КиноПохуй (© 2026 КиноПохуй contributors) и кода voidboost (© 2025) · MIT"
}
