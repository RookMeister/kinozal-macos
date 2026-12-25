import ComposableArchitecture
import Defaults
import Dependencies
import GRDB
import Kingfisher
import Sparkle
import SQLiteData
import SwiftUI
import UserNotifications

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    private nonisolated let updateNotificationIdentifier = "kinozal.update-available"
    var updaterController: SPUStandardUpdaterController!

    /// Sparkle's relaunch into the new version, held while downloads are running (it would cut them short).
    private var postponedRelaunch: (() -> Void)?
    private var postponedRelaunchWatch: Task<Void, Never>?

    override init() {
        super.init()

        // Release builds with the real feed and key only (AppUpdates): a Debug build, or one made before the feed
        // and key were decided, never asks for updates.
        updaterController = SPUStandardUpdaterController(startingUpdater: AppUpdates.startsUpdater, updaterDelegate: self, userDriverDelegate: self)

        // Every launch looks for a new version, whatever «Как часто» says; that interval goes on from this check.
        // Sparkle asks for it right after the start, before its own schedule begins, and only with automatic checks on.
        if AppUpdates.startsUpdater, updaterController.updater.automaticallyChecksForUpdates {
            updaterController.updater.checkForUpdatesInBackground()
        }
    }

    func applicationDidFinishLaunching(_: Notification) {
        UNUserNotificationCenter.current().delegate = self

        NSWindow.allowsAutomaticWindowTabbing = false
        KeyboardFocusOnTab.install()
        Connectivity.shared.start()
        // After the pages the launch asks for.
        Task {
            try? await Task.sleep(for: .seconds(15))
            await ImportSync.shared.resume()
        }
        Defaults[.appTheme].apply()

        #if DEBUG
            KPDemo.scrollIfAsked()
        #endif

        // Quit requests from outside (Sparkle's installer before it swaps the app, the Dock's «Завершить») go through
        // the same door as ⌘Q, so an open sheet doesn't make the app refuse.
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleQuit(_:withReplyEvent:)),
            forEventClass: AEEventClass(kCoreEventClass),
            andEventID: AEEventID(kAEQuitApplication)
        )
    }

    @objc private func handleQuit(_: NSAppleEventDescriptor, withReplyEvent _: NSAppleEventDescriptor) {
        NSApp.quitNow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        Downloader.shared.downloads.isEmpty
    }

    func applicationWillTerminate(_: Notification) {
        if !Downloader.shared.downloads.isEmpty {
            UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: requests.filter { $0.content.categoryIdentifier == "cancel" }.map(\.identifier))
            }

            UNUserNotificationCenter.current().getDeliveredNotifications { notifications in
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: notifications.filter { $0.request.content.categoryIdentifier == "cancel" }.map(\.request.identifier))
            }
        }

        Downloader.shared.terminate()

        // Where the player is, for the journal. MyShows: a viewing past 80% that the player didn't get to close is closed before the app goes (a few seconds
        // at most, so a slow network can't hold the quit up).
        let closed = DispatchSemaphore(value: 0)
        Task.detached {
            await ViewingLog.recordPlaying()
            await MyShowsScrobbler.shared.closeOpenViewings()
            closed.signal()
        }
        _ = closed.wait(timeout: .now() + 3)
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.list, .banner, .sound, .badge])
    }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.notification.request.identifier == updateNotificationIdentifier, response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            Task { @MainActor in
                updaterController.checkForUpdates(nil)
            }
        } else if let movie = ReleaseNotifier.movie(in: response.notification.request.content.userInfo) {
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                Task { @MainActor in
                    @Dependency(\.appRouter) var appRouter

                    NSApp.activate()
                    Windows.videolib.window?.makeKeyAndOrderFront(nil)
                    appRouter.present(.title(movie))
                }
            }
        } else if response.notification.request.identifier == ImportSync.notification {
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
                Task { @MainActor in
                    @Dependency(\.appRouter) var appRouter

                    NSApp.activate()
                    Windows.videolib.window?.makeKeyAndOrderFront(nil)
                    appRouter.present(.history)
                    ImportSync.shared.isReady = true
                }
            }
        } else {
            let userInfo = response.notification.request.content.userInfo

            switch response.actionIdentifier {
            case "cancel":
                if let gid = userInfo["gid"] as? String {
                    Task { @MainActor in
                        Downloader.shared.remove(gid)
                    }
                }
            case "open":
                if let url = userInfo["url"] as? String, let fileUrl = URL(string: url), fileUrl.isFileURL {
                    NSWorkspace.shared.activateFileViewerSelecting([fileUrl])
                }
            case "retry":
                if let retryData = userInfo["data"] as? Data, let data = try? JSONDecoder().decode(DownloadData.self, from: retryData) {
                    Task { @MainActor in
                        Downloader.shared.download(data)
                    }
                }
            case "need_premium":
                NSWorkspace.shared.open(Defaults[.mirror].appending(path: "payments", directoryHint: .notDirectory))
            default:
                break
            }
        }

        completionHandler()
    }
}

extension AppDelegate: SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    nonisolated func updater(_: SPUUpdater, willScheduleUpdateCheckAfterDelay _: TimeInterval) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.badge, .alert, .sound]) { _, _ in }
    }

    nonisolated var supportsGentleScheduledUpdateReminders: Bool {
        true
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !state.userInitiated {
            Task { @MainActor in
                NSApp.dockTile.badgeLabel = "1"
            }

            let content = UNMutableNotificationContent()
            content.title = String(localized: "key.update")
            content.body = String(localized: "key.update.description-\(update.displayVersionString)")

            let request = UNNotificationRequest(identifier: updateNotificationIdentifier, content: content, trigger: nil)

            UNUserNotificationCenter.current().add(request)
        }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate _: SUAppcastItem) {
        Task { @MainActor in
            NSApp.dockTile.badgeLabel = ""
        }

        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [updateNotificationIdentifier])
    }

    /// «Установить и перезапустить» while something is downloading: relaunching stops aria2 (the new version goes on with the files).
    /// The app asks first; by default it waits and relaunches into the new version by itself once the last download
    /// has finished and no film is playing.
    func updater(_: SPUUpdater, shouldPostponeRelaunchForUpdate _: SUAppcastItem, untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        guard !Downloader.shared.downloads.isEmpty else { return false }

        postponedRelaunch = installHandler

        // Asked on the next turn of the run loop, after Sparkle has taken the answer.
        Task { @MainActor in
            let alert = NSAlert()
            alert.messageText = "Обновление установится после загрузок"
            alert.informativeText = "\(AppInfo.name) перезапустится и обновится сам, когда загрузки закончатся. Можно и сейчас: после перезапуска они продолжатся с того же места."
            alert.addButton(withTitle: "Подождать")
            alert.addButton(withTitle: "Перезапустить сейчас")

            if alert.runModal() == .alertSecondButtonReturn {
                relaunchIntoUpdate()
            } else {
                waitForDownloadsThenRelaunch()
            }
        }

        return true
    }

    /// Polls every couple of seconds: no downloads left and no player window open → relaunch.
    private func waitForDownloadsThenRelaunch() {
        postponedRelaunchWatch?.cancel()
        postponedRelaunchWatch = Task { @MainActor [weak self] in
            while !Task.isCancelled, !Downloader.shared.downloads.isEmpty || Windows.player.window?.isVisible == true {
                try? await Task.sleep(for: .seconds(2))
            }

            guard !Task.isCancelled else { return }

            self?.relaunchIntoUpdate()
        }
    }

    private func relaunchIntoUpdate() {
        let relaunch = postponedRelaunch
        postponedRelaunch = nil
        postponedRelaunchWatch = nil

        relaunch?()
    }
}

extension NSApplication {
    /// Quits at once, even with a sheet open (the first-run one): AppKit won't quit through a sheet, and ending it
    /// doesn't help, as SwiftUI puts a sheet whose binding is still on straight back. So with a sheet the app quits
    /// without going through it: the delegate gets the same notice as from a normal quit (aria2 stopped, notifications
    /// tidied), then the process ends. The settings are written as they change, nothing waits to be saved.
    func quitNow() {
        guard windows.contains(where: { $0.attachedSheet != nil }) else {
            terminate(nil)
            return
        }
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: self)
        exit(0)
    }
}

@main
struct VideoLibApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store: StoreOf<AppFeature>
    @State private var downloader: Downloader = .shared
    @State private var cookiesManager: CookiesManager = .shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    @Default(.mirror) private var mirror
    @Default(.isLoggedIn) private var isLoggedIn

    init() {

        prepareDependencies {
            $0.defaultDatabase = Self.openDatabase()
        }
        @Dependency(\.defaultDatabase) var database
        SiteAccount.start(database)

        let store = Store(initialState: AppFeature.State()) { AppFeature() }
        store.send(.appLaunched)
        _store = State(initialValue: store)

        KingfisherManager.shared.defaultOptions += [
            .backgroundDecode,
            // Pictures too, when they are at the site's own address.
            .requestModifier(AnyModifier { SiteAccess.refusal(to: $0.url) == nil ? $0 : nil }),
        ]

        // Posters stay in memory for a day (within ~400 MB), not the default 5 minutes: back on Home after an episode,
        // nothing is decoded again while scrolling.
        ImageCache.default.memoryStorage.config.totalCostLimit = 400 * 1024 * 1024
        ImageCache.default.memoryStorage.config.countLimit = 600
        ImageCache.default.memoryStorage.config.expiration = .days(1)

        switch Defaults[.cache] {
        case .off:
            ImageCache.default.memoryStorage.config.expiration = .expired
            ImageCache.default.diskStorage.config.expiration = .expired
        case .memory:
            ImageCache.default.diskStorage.config.expiration = .expired
        case .disk:
            ImageCache.default.memoryStorage.config.expiration = .expired
        case .all:
            break
        }
    }

    var body: some Scene {
        WindowGroup(id: Windows.videolib.id) {
            ContentView(store: store)
                .environment(downloader)
        }
        .windowStyle(.hiddenTitleBar)
        // At the size it had when it was last closed, from its first frame (WindowFrameMemory then puts it back in place):
        // opening at a default size and shrinking a moment later would lay every page out twice.
        .defaultSize(WindowFrameMemory.savedSize(name: WindowFrameMemory.mainWindow) ?? CGSize(width: 1440, height: 900))
        .windowResizability(.contentMinSize)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)
        .commands(content: customCommands)
        .commands(content: removed)

        WindowGroup("key.player", id: Windows.player.id, for: PlayerData.self) { $data in
            if let data {
                PlayerView(data: data)
            }
        }
        .defaultSize(width: 1280, height: 720)
        .defaultPosition(.center)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .restorationBehavior(.disabled)
        .commands(content: customCommands)
        .commands(content: removed)

        WindowGroup("key.imageViewer", id: Windows.imageViewer.id, for: URL.self) { $url in
            if let url {
                ImageView(url: url)
                    .preferredColorScheme(.dark)
            }
        }
        .defaultPosition(.center)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .restorationBehavior(.disabled)
        .commands(content: customCommands)
        .commands(content: removed)

        WindowGroup("key.licenses", id: Windows.licenses.id) {
            LicensesView()
        }
        .defaultPosition(.center)
        .windowResizability(.contentMinSize)
        .restorationBehavior(.disabled)
        .commands(content: customCommands)
        .commands(content: removed)

        Window(Text("key.about-\(AppInfo.name)"), id: Windows.about.id) {
            AboutView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)
        .commands(content: customCommands)
        .commands(content: removed)

        Window(Text(verbatim: "Что добавить из файла"), id: Windows.importChoice.id) {
            ImportChoiceView()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 820, height: 720)
        .windowResizability(.contentMinSize)
        .windowBackgroundDragBehavior(.enabled)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)
        .commands(content: customCommands)
        .commands(content: removed)

        Settings {
            SettingsView(updater: delegate.updaterController.updater)
                .environment(downloader)
        }
        .windowResizability(.contentMinSize)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)
        .commands(content: customCommands)
        .commands(content: removed)

        MenuBarExtra(isInserted: Binding {
            downloader.hasDownloads && isLoggedIn
        } set: { _ in }) {
            DownloadsView()
                .environment(downloader)
        } label: {
            MenuBarIcon()
        }
        .menuBarExtraStyle(.window)
        .restorationBehavior(.disabled)
        .windowResizability(.contentMinSize)
        .commands(content: customCommands)
        .commands(content: removed)
    }

    @CommandsBuilder
    func customCommands() -> some Commands {
        CommandGroup(replacing: .appSettings) {
            SettingsLink {
                Text("key.settings")
            }
            .keyboardShortcut(",", modifiers: .command)

            Button {
                openWindow(id: Windows.licenses.id)
            } label: {
                Text("key.licenses")
            }
        }

        // «О программе» is a window of its own (AboutView); the update check sits under it, where Mac apps keep it.
        CommandGroup(replacing: .appInfo) {
            Button {
                openWindow(id: Windows.about.id)
            } label: {
                Text("key.about-\(AppInfo.name)")
            }

            UpdateButton(updater: delegate.updaterController.updater)
        }

        CommandGroup(replacing: .appTermination) {
            Button {
                NSApp.quitNow()
            } label: {
                Text("key.close-\(AppInfo.name)")
            }
            .keyboardShortcut("q", modifiers: .command)
        }

        CommandGroup(replacing: .help) {
            Button {
                showDisclaimer()
            } label: {
                Text("key.disclaimer")
            }

            // The site's rules only once its address is set (the placeholder has no pages).
            if SiteAddress.isConfigured(mirror) {
                Link(destination: mirror.appending(path: "rules/", directoryHint: .notDirectory)) {
                    Text("key.site.rules")
                }
            }

            // The project's own links, each once it's filled in (AppLinks).
            if AppLinks.isSet(AppLinks.repository) || AppLinks.isSet(AppLinks.issues) {
                Divider()
            }

            if AppLinks.isSet(AppLinks.repository) {
                Link(destination: AppLinks.repository) {
                    Text(verbatim: "\(AppInfo.name) на GitHub")
                }
            }

            if AppLinks.isSet(AppLinks.issues) {
                Link(destination: AppLinks.issues) {
                    Text(verbatim: "Сообщить о проблеме…")
                }
            }

        }
    }

    /// Help → «Отказ от ответственности»: the text over the main window (opened first if it was closed).
    private func showDisclaimer() {
        if Windows.videolib.window == nil {
            openWindow(id: Windows.videolib.id)
        }

        NSApp.activate()
        Windows.videolib.window?.makeKeyAndOrderFront(nil)

        AppUI.shared.isDisclaimerPresented = true
    }

    @CommandsBuilder
    func removed() -> some Commands {
        CommandGroup(replacing: .importExport) {}
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .printItem) {}
        CommandGroup(replacing: .saveItem) {}
        CommandGroup(replacing: .sidebar) {}
        CommandGroup(replacing: .singleWindowList) {}
        CommandGroup(replacing: .systemServices) {}
        CommandGroup(replacing: .toolbar) {}
        CommandGroup(replacing: .windowList) {}
    }

    private struct MenuBarIcon: View {
        /// One image: a new one each time would have the system draw the menu bar's copies again.
        private static let icon = NSImage(resource: .barIcon).resized(to: CGSize(width: 18, height: 18))

        var body: some View {
            Image(nsImage: Self.icon)
        }
    }

    /// This Mac's history and places. A file that won't open (damaged, or from a newer version) is put aside as
    /// «VideoLib-broken-<date>.db» and a fresh one started. One that can't be used just now (no room on the disk) stays
    /// where it is, and a temporary one keeps the app going until it quits. Either way the main window says so.
    private static func openDatabase() -> any DatabaseWriter {
        #if DEBUG
            // A file of its own: eraseDatabaseOnSchemaChange below must never touch the installed app's places (it
            // lives in the same container).
            let path = try? Const.dbPath.replacingOccurrences(of: ".db", with: "-debug.db")
        #else
            let path = try? Const.dbPath
        #endif

        if let path {
            do {
                return try appDatabase(at: path)
            } catch {
                if HistoryTrouble.needsNew((error as? DatabaseError)?.resultCode.rawValue),
                   let file = URL(string: path), let aside = HistoryTrouble.putAside(file)
                {
                    AppUI.shared.historyTrouble = .replaced(aside)
                    if let fresh = try? appDatabase(at: path) { return fresh }
                }
            }
        }

        if AppUI.shared.historyTrouble == nil { AppUI.shared.historyTrouble = .unavailable }
        let temporary = FileManager.default.temporaryDirectory.appending(path: "KinoZal-\(UUID().uuidString).db")
        return try! appDatabase(at: temporary.absoluteString)
    }

    private static func appDatabase(at path: String) throws -> any DatabaseWriter {
        let configuration = Configuration()

        let database = try defaultDatabase(path: path, configuration: configuration)

        var migrator = DatabaseMigrator()

        #if DEBUG
            migrator.eraseDatabaseOnSchemaChange = true
        #endif

        migrator.registerMigration("v1") { db in
            try db.create(table: "player_positions", options: [.ifNotExists, .strict]) { t in
                t.column("id", .text).notNull()
                t.column("acting", .text).notNull()
                t.column("season", .text).notNull()
                t.column("episode", .text).notNull()
                t.column("position", .real).notNull()
                t.primaryKey(["id", "acting", "season", "episode"])
            }

            try db.create(table: "select_positions", options: [.ifNotExists, .strict]) { t in
                t.column("id", .text).notNull()
                t.column("acting", .text).notNull()
                t.column("season", .text)
                t.column("episode", .text)
                t.column("subtitles", .text)
                t.primaryKey(["id"])
            }
        }

        // Each title's and episode's real length (for progress bars and «Осталось N мин»), and what was last played.
        migrator.registerMigration("v2") { db in
            try db.alter(table: "player_positions") { t in
                t.add(column: "duration", .real)
            }

            try db.create(table: "watch_history", options: [.ifNotExists, .strict]) { t in
                t.column("id", .text).notNull().primaryKey()
                t.column("acting", .text).notNull()
                t.column("season", .text).notNull()
                t.column("episode", .text).notNull()
                t.column("position", .real).notNull()
                t.column("duration", .real).notNull()
                t.column("updatedAt", .real).notNull()
            }
        }

        // The journal of viewings («История»).
        migrator.registerMigration("v3") { db in
            try db.create(table: "viewings", options: [.ifNotExists, .strict]) { t in
                t.column("id", .text).notNull().primaryKey()
                t.column("titleId", .text).notNull()
                t.column("path", .text).notNull()
                t.column("name", .text).notNull()
                t.column("poster", .text).notNull()
                t.column("acting", .text).notNull()
                t.column("voice", .text).notNull()
                t.column("season", .text).notNull()
                t.column("episode", .text).notNull()
                t.column("startedAt", .real)
                t.column("endedAt", .real).notNull()
                t.column("position", .real).notNull()
                t.column("duration", .real).notNull()
                t.column("finished", .integer).notNull()
                t.column("source", .text).notNull()
                t.column("isDeleted", .integer).notNull()
            }
            try db.create(index: "viewings_item", on: "viewings", columns: ["titleId", "season", "episode"], ifNotExists: true)
        }

        // Where things were left and what was played last come from the journal: the two former tables move into it. They
        // stay as they were, unused, in case of going back to an earlier version.
        migrator.registerMigration("v4") { db in
            let columns = "(id, titleId, path, name, poster, acting, voice, season, episode, startedAt, endedAt, position, duration, finished, source, isDeleted)"
            func move(_ table: String, id: String, endedAt: String) throws {
                try db.execute(sql: """
                INSERT OR IGNORE INTO viewings \(columns)
                SELECT \(id), old.id, '', '', '', old.acting, '', old.season, old.episode, NULL, \(endedAt),
                    CASE WHEN old.position >= 1e300 THEN COALESCE(old.duration, 0.0) ELSE old.position END,
                    COALESCE(old.duration, 0.0), old.position >= 1e300, 'place', 0
                FROM \(table) old
                WHERE NOT EXISTS (
                    SELECT 1 FROM viewings v
                    WHERE v.titleId = old.id AND v.season = old.season AND v.episode = old.episode AND v.acting = old.acting AND v.source != 'site'
                )
                """)
            }
            try move("watch_history", id: "'last|' || old.id", endedAt: "old.updatedAt")
            try move("player_positions", id: "'place|' || old.id || '|' || old.acting || '|' || old.season || '|' || old.episode", endedAt: "0.0")
        }

        // A history for each of the site's accounts (see `AccountShelf`).
        migrator.registerMigration("accounts") { db in
            try db.execute(sql: AccountShelf.schema)
        }

        // What was imported from MyShows, apart from the journal, and its shelf.
        migrator.registerMigration("imports") { db in
            try db.execute(sql: AccountShelf.importSchema)
        }

        try migrator.migrate(database)

        return database
    }
}
