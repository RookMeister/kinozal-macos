import Observation

/// What the menus ask the windows to show: the Settings section to open on, the disclaimer over the main window
/// (Help → «Отказ от ответственности»), «Что нового» there too (Help, and by itself after an update) and, at launch, that the history didn't open.
@Observable
@MainActor
final class AppUI {
    static let shared = AppUI()

    var settingsSection: SettingsSection = .general
    var isDisclaimerPresented = false
    var isWhatsNewPresented = false
    /// Counts «Переход» → «Поиск»: each one puts the cursor in the search field.
    var searchRequests = 0
    var historyTrouble: HistoryTrouble?
}
