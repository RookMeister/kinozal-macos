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

        // «При запуске»: every launch looks for a new version, right after the start, before Sparkle's own schedule
        // begins, and only with automatic checks on. The other options are Sparkle's schedule alone.
        let updater = updaterController.updater
        if AppUpdates.startsUpdater, UpdateInterval(seconds: updater.updateCheckInterval) == .atLaunch {
            // The former «Ежечасно» is still kept as an hour: without this Sparkle would go on asking every hour.
            if updater.updateCheckInterval != UpdateInterval.atLaunch.rawValue {
                updater.updateCheckInterval = UpdateInterval.atLaunch.rawValue
            }

            if updater.automaticallyChecksForUpdates {
                updater.checkForUpdatesInBackground()
            }
        }
    }

    func applicationDidFinishLaunching(_: Notification) {
        UNUserNotificationCenter.current().delegate = self

        NSWindow.allowsAutomaticWindowTabbing = false
        KeyboardFocusOnTab.install()
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose(_:)), name: NSWindow.willCloseNotification, object: nil)
        Connectivity.shared.start()
        Defaults[.appTheme].apply()

        // Quit requests from outside (Sparkle's installer before it swaps the app, the Dock's «Завершить») go through
        // the same door as ⌘Q, so an open sheet doesn't make the app refuse.
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleQuit(_:withReplyEvent:)),
            forEventClass: AEEventClass(kCoreEventClass),
            andEventID: AEEventID(kAEQuitApplication)
        )
    }

    /// A closing window gives up the keyboard focus first. SwiftUI takes the window's toolbar away as it closes, and with
    /// the focus on a toolbar button («Назад») AppKit looks for a new place for it in the middle of that: SwiftUI's
    /// toolbar update runs inside itself and the app crashes (macOS 27).
    @objc private func windowWillClose(_ notification: Notification) {
        (notification.object as? NSWindow)?.makeFirstResponder(nil)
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

        // Gone from the screen and silent at once: what's below may take a moment. A window in full screen stays, its
        // Space would be left black.
        PlayerEngine.current?.pause()
        for window in NSApp.windows where window.isVisible && !window.styleMask.contains(.fullScreen) {
            window.animationBehavior = .none
            window.orderOut(nil)
        }
        CATransaction.flush()

        // Where the player is, for the journal. MyShows: a viewing past 80% that the player didn't get to close is closed before the app goes (a few seconds
        // at most, so a slow network can't hold the quit up). Nothing here may need the main thread: it's the one waiting.
        let closed = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            await ViewingLog.recordPlaying()
            async let myShows: Void = MyShowsScrobbler.shared.closeOpenViewings()
            async let devices: Void = HistorySync.shared.finish()
            _ = await (myShows, devices)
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
            $0.defaultDatabase = AppDatabase.open()
        }
        @Dependency(\.defaultDatabase) var database
        SiteAccount.start(database)
        HistorySync.shared.start()

        let store = Store(initialState: AppFeature.State()) { AppFeature() }
        store.send(.appLaunched)
        _store = State(initialValue: store)

        KingfisherManager.shared.defaultOptions += [
            .backgroundDecode,
            // Pictures too, when they are at the site's own address.
            .requestModifier(AnyModifier { SiteAccess.refusal(to: $0.url) == nil ? $0 : nil }),
        ]
        // A full screen of posters doesn't open six connections at once.
        let pictures = URLSessionConfiguration.ephemeral
        pictures.httpMaximumConnectionsPerHost = SitePace.connections
        ImageDownloader.default.sessionConfiguration = pictures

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
        .commands {
            // Once, on one scene: they are in the menu bar for all of them.
            GoCommands()
            PlaybackCommands()
        }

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

        Window(Text(verbatim: "Сочетания клавиш"), id: Windows.shortcuts.id) {
            ShortcutsView()
        }
        .windowResizability(.contentSize)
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
                Text(verbatim: "Настройки…")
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

        CommandGroup(replacing: .saveItem) {
            Button {
                NSApp.keyWindow?.performClose(nil)
            } label: {
                Text(verbatim: "Закрыть")
            }
            .keyboardShortcut("w", modifiers: .command)
        }

        CommandGroup(replacing: .sidebar) { SidebarMenuItem() }

        CommandGroup(replacing: .help) {
            Button {
                showMainWindow()
                AppUI.shared.isWhatsNewPresented = true
            } label: {
                Text(verbatim: "Что нового")
            }

            Button {
                openWindow(id: Windows.shortcuts.id)
            } label: {
                Text(verbatim: "Сочетания клавиш")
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

            Divider()

            // The site's rules only once its address is set (the placeholder has no pages).
            if SiteAddress.isConfigured(mirror) {
                Link(destination: mirror.appending(path: "rules/", directoryHint: .notDirectory)) {
                    Text("key.site.rules")
                }
            }

            Button {
                showMainWindow()
                AppUI.shared.isDisclaimerPresented = true
            } label: {
                Text("key.disclaimer")
            }
        }
    }

    /// For what Help shows over the main window: opened first if it was closed.
    private func showMainWindow() {
        if Windows.videolib.window == nil {
            openWindow(id: Windows.videolib.id)
        }

        NSApp.activate()
        Windows.videolib.window?.makeKeyAndOrderFront(nil)
    }

    @CommandsBuilder
    func removed() -> some Commands {
        CommandGroup(replacing: .importExport) {}
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .printItem) {}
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
}
