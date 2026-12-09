import AppKit
import Defaults

/// «Тема» in settings: as the system, or always light or dark. Set on the whole app (every window follows).
enum AppTheme: String, CaseIterable, Identifiable, Defaults.Serializable {
    case system
    case light
    case dark

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "Системная"
        case .light: "Светлая"
        case .dark: "Тёмная"
        }
    }

    @MainActor
    func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

extension Defaults.Keys {
    static let appTheme = Key<AppTheme>("app_theme", default: .system)
}
