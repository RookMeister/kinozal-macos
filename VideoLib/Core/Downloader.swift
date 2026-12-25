import Defaults
import Dependencies
import SQLiteData
import SwiftUI
import UserNotifications

@Observable
@MainActor
class Downloader {
    @ObservationIgnored static let shared = Downloader()

    /// «Загрузки › КиноЗал», or the folder picked in Settings → «Загрузки».
    private(set) var folderName = DownloadPlaces.shownName
    /// Not while the picked folder's disk is out, or the folder deleted.
    private(set) var isFolderAvailable = true
    /// ~/Downloads/КиноЗал.
    private(set) var isFolderStandard = true

    @ObservationIgnored private var pollingTask: Task<Void, Never>?

    @ObservationIgnored @Dependency(\.movieDetailsRepository) private var movieDetailsRepository
    @ObservationIgnored @Dependency(\.aria2Repository) private var aria2Repository

    @ObservationIgnored private let process: Process

    var isRunning: Bool = false
    /// Why downloads can't work on this Mac (aria2 missing or refused to start): «Загрузки» says it; the rest of the
    /// app goes on as usual.
    private(set) var unavailableReason: String?

    var downloads: [Download] = [] {
        didSet {
            if hasDownloads == downloads.isEmpty {
                hasDownloads = !downloads.isEmpty
            }
            if downloadCount != downloads.count { downloadCount = downloads.count }
        }
    }

    private(set) var hasDownloads: Bool = false
    /// For what shows only how many: `downloads` itself changes every second (the speed, the progress).
    private(set) var downloadCount = 0

    /// Given a fresh link after an error, until they finish: a second error in a row is told about.
    @ObservationIgnored private var relinked: Set<String> = []

    init() {
        let open = UNNotificationAction(identifier: "open", title: String(localized: "key.open"))
        let openCategory = UNNotificationCategory(identifier: "open", actions: [open], intentIdentifiers: [])

        let cancel = UNNotificationAction(identifier: "cancel", title: String(localized: "key.cancel"))
        let cancelCategory = UNNotificationCategory(identifier: "cancel", actions: [cancel], intentIdentifiers: [])

        let retry = UNNotificationAction(identifier: "retry", title: String(localized: "key.retry"))
        let retryCategory = UNNotificationCategory(identifier: "retry", actions: [retry], intentIdentifiers: [])

        let needPremium = UNNotificationAction(identifier: "need_premium", title: String(localized: "key.buy"))
        let needPremiumCategory = UNNotificationCategory(identifier: "need_premium", actions: [needPremium], intentIdentifiers: [])

        UNUserNotificationCenter.current().setNotificationCategories([openCategory, cancelCategory, retryCategory, needPremiumCategory])

        #if arch(arm64)
            let aria2URL = Bundle.main.url(forResource: "aria2c-arm64", withExtension: nil)
        #else
            let aria2URL = Bundle.main.url(forResource: "aria2c-x86_64", withExtension: nil)
        #endif

        process = Process()

        refreshFolder()
        // A disk with a downloads folder may come and go.
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshFolder() }
            }
        }

        guard let aria2URL else {
            unavailableReason = "В приложении нет загрузчика. Переустановите КиноЗал из последнего релиза."
            return
        }
        process.executableURL = aria2URL
        process.arguments = [
            "--enable-rpc=true",
            "--rpc-listen-port=\(Const.rpcPort)",
            "--rpc-secret=\(Const.token)",
            "--min-split-size=1M",
            "--max-connection-per-server=16",
            "--split=16",
            "--max-concurrent-downloads=\(Defaults[.maxConcurrentDownloads])",
            "--allow-overwrite=true",
            // The connection may go for a while (a VPN switched on: the video servers don't answer through some): it
            // waits and tries again for as long as it takes, rather than give the file up.
            "--max-tries=0",
            "--retry-wait=5",
            "--connect-timeout=15",
            "--timeout=30",
            "--stop-with-process=\(ProcessInfo.processInfo.processIdentifier)",
            "--quiet=true",
            "--no-conf",
            "--user-agent=\(Const.userAgent)",
        ]

        process.terminationHandler = { @Sendable [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }

                self.pollingTask?.cancel()

                withAnimation(.easeInOut) {
                    self.isRunning = false
                }
            }
        }

        do {
            try process.run()

            withAnimation(.easeInOut) {
                self.isRunning = true
            }
        } catch {
            unavailableReason = "Загрузчик не запустился: \(error.localizedDescription). Перезапустите КиноЗал; если не поможет — переустановите его."
            return
        }

        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))

                await self?.poll()
            }
        }

        Task { await resumeUnfinished() }
    }

    // MARK: - The folder

    func refreshFolder() {
        DownloadPlaces.open()
        folderName = DownloadPlaces.shownName
        isFolderAvailable = DownloadPlaces.current != nil
        isFolderStandard = Defaults[.downloadFolders].current == nil
    }

    /// New downloads go to the picked folder from now on. The ones under way finish where they began, and the files
    /// already there stay and go on playing.
    func chooseFolder() async {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = DownloadPlaces.current
        panel.prompt = "Выбрать"
        panel.message = "Куда сохранять новые загрузки"

        guard await panel.begin() == .OK, let url = panel.url else { return }

        do {
            try DownloadPlaces.choose(url)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Не удалось сменить папку"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        refreshFolder()
    }

    func resetFolder() {
        DownloadPlaces.reset()
        refreshFolder()
    }

    /// In Finder; the folder it will be in while nothing has been downloaded yet.
    func showFolder() {
        refreshFolder()
        guard let folder = DownloadPlaces.current else { return }
        NSWorkspace.shared.open(folder.isFileOnDisk ? folder : folder.deletingLastPathComponent())
    }

    /// Where this one goes: the current folder, or the one it was begun in while that can be reached.
    private func folder(for data: DownloadData) -> URL? {
        refreshFolder()
        guard let begun = Defaults[.unfinishedDownloads].first(where: { $0.data.notificationId == data.notificationId }) else { return DownloadPlaces.current }

        // Begun before the folder was kept: there was only one.
        guard let folder = begun.folder ?? DownloadPlaces.standard else { return DownloadPlaces.current }
        let known = [DownloadPlaces.standard].compactMap { $0 } + DownloadPlaces.all
        return known.first { DownloadPlaces.isSame($0, folder) } ?? DownloadPlaces.current
    }

    // MARK: - Kept between launches

    /// Goes on with what the last launch left unfinished, in the same order; the paused ones stay paused.
    private func resumeUnfinished() async {
        let unfinished = Defaults[.unfinishedDownloads]
        guard !unfinished.isEmpty, SiteAddress.isConfigured else { return }

        // The downloader has just been started: until it answers, nothing can be handed to it.
        for _ in 0 ..< 20 {
            let answer: Aria2Response<GlobalStatusResult>? = try? await aria2Repository.call(
                data: Aria2Request(method: .getGlobalStat, params: EmptyTokenParams(token: Const.token))
            )
            if answer?.result != nil { break }
            try? await Task.sleep(for: .milliseconds(500))
        }

        for download in unfinished {
            self.download(download.data, resuming: download)
        }
    }

    private func remember(_ data: DownloadData, in folder: URL) {
        if let index = Defaults[.unfinishedDownloads].firstIndex(where: { $0.data.notificationId == data.notificationId }) {
            Defaults[.unfinishedDownloads][index].folder = folder
        } else {
            Defaults[.unfinishedDownloads].append(UnfinishedDownload(data: data, folder: folder))
        }
    }

    private func forget(_ data: DownloadData) {
        Defaults[.unfinishedDownloads].removeAll { $0.data.notificationId == data.notificationId }
    }

    /// The same file downloaded again moves to the top.
    private func addToHistory(_ download: Download, size: Int64) {
        var finished = Defaults[.finishedDownloads].filter { $0.fileURL != download.fileURL }
        finished.insert(FinishedDownload(download, size: size, date: .now), at: 0)
        Defaults[.finishedDownloads] = finished
    }

    private func rememberPause(_ data: DownloadData, _ isPaused: Bool) {
        guard let index = Defaults[.unfinishedDownloads].firstIndex(where: { $0.data.notificationId == data.notificationId }) else { return }
        Defaults[.unfinishedDownloads][index].isPaused = isPaused
    }

    private func poll() async {
        guard !downloads.isEmpty else { return }

        guard let response: Aria2Response<GlobalStatusResult> = try? await aria2Repository.call(
            data: Aria2Request(
                method: .getGlobalStat,
                params: EmptyTokenParams(
                    token: Const.token
                )
            )
        ),
            let result = response.result,
            result.numActive > 0 || result.numWaiting > 0 || result.numStopped > 0
        else {
            return
        }

        let keys = [
            "gid",
            "status",
            "totalLength",
            "completedLength",
            "downloadSpeed",
            "errorCode",
        ]

        var data: [Aria2Request<OffsetParams>] = []

        if result.numActive > 0 {
            data.append(
                Aria2Request(
                    method: .tellActive,
                    params: OffsetParams(
                        token: Const.token,
                        keys: keys
                    )
                )
            )
        }

        if result.numWaiting > 0 {
            data.append(
                Aria2Request(
                    method: .tellWaiting,
                    params: OffsetParams(
                        token: Const.token,
                        offset: 0,
                        num: result.numWaiting,
                        keys: keys
                    )
                )
            )
        }

        if result.numStopped > 0 {
            data.append(
                Aria2Request(
                    method: .tellStopped,
                    params: OffsetParams(
                        token: Const.token,
                        offset: 0,
                        num: result.numStopped,
                        keys: keys
                    )
                )
            )
        }

        guard let responses: [Aria2Response<[StatusResult]>] = try? await aria2Repository.multicall(data: data) else { return }

        for response in responses {
            guard let statuses = response.result else { continue }

            for status in statuses {
                if status.status == .complete || status.status == .removed || status.status == .error {
                    if status.status == .complete,
                       let download = downloads.first(where: { $0.gid == status.gid })
                    {
                        addToHistory(download, size: status.totalLength)

                        notificate(download.data.notificationId, String(localized: "key.download.success"), String(localized: "key.download.success.notification-\(download.data.name)"), "open", ["url": download.fileURL.absoluteString])

                        if download.data.all, let episode = download.data.episode, let nextEpisode = download.data.season?.episodes.element(after: episode) {
                            self.download(download.data.newEpisede(nextEpisode))
                        }
                    }

                    if status.status == .error,
                       let download = downloads.first(where: { $0.gid == status.gid }),
                       relinked.insert(download.data.notificationId).inserted
                    {
                        // The site's links run out after a while: once more with a new one, from the same place.
                        removeDownloadResult(status.gid)
                        downloads.removeAll { $0.gid == status.gid }
                        self.download(download.data, resuming: UnfinishedDownload(data: download.data))
                        continue
                    }

                    if status.status == .error,
                       let download = downloads.first(where: { $0.gid == status.gid })
                    {
                        relinked.remove(download.data.notificationId)
                        let errorCode = status.errorCode.flatMap(Aria2ErrorCode.init(rawValue:)) ?? .unknownError

                        if let retryData = download.data.retryData {
                            notificate(download.data.notificationId, String(localized: "key.download.failed"), String(localized: "key.download.failed.notification-\(download.data.name)-\(errorCode.description)"), "retry", ["data": retryData])
                        } else {
                            notificate(download.data.notificationId, String(localized: "key.download.failed"), String(localized: "key.download.failed.notification-\(download.data.name)-\(errorCode.description)"))
                        }
                    }

                    removeDownloadResult(status.gid)

                    // One that failed is tried again on the next launch.
                    if status.status != .error, let download = downloads.first(where: { $0.gid == status.gid }) {
                        forget(download.data)
                        relinked.remove(download.data.notificationId)
                    }
                    downloads.removeAll(where: { $0.gid == status.gid })
                } else if let index = downloads.firstIndex(where: { $0.gid == status.gid }), downloads[index].status != status {
                    downloads[index].updateStatus(status)
                }
            }
        }
    }

    nonisolated private func notificate(_ id: String, _ title: String, _ subtitle: String? = nil, _ category: String? = nil, _ userInfo: [String: any Sendable] = [:]) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
                let content = UNMutableNotificationContent()
                content.title = title
                if let subtitle, !subtitle.isEmpty {
                    content.subtitle = subtitle
                }
                content.sound = UNNotificationSound.default
                if let category, !category.isEmpty {
                    content.categoryIdentifier = category
                }
                content.userInfo = userInfo

                let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)

                UNUserNotificationCenter.current().add(request)
            } else if settings.authorizationStatus == .notDetermined {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
                    if granted {
                        self.notificate(id, title, subtitle, category, userInfo)
                    }
                }
            }
        }
    }

    /// `resuming`: left unfinished by the last launch. One that can't start now (no connection) is kept for the next.
    func download(_ data: DownloadData, resuming: UnfinishedDownload? = nil) {
        guard let retryData = data.retryData else {
            notificate(UUID().uuidString, String(localized: "key.download.failed"))

            return
        }

        let name = data.details.nameRussian

        if data.episode == nil, let season = data.season, let episode = season.episodes.first {
            download(data.newEpisede(episode), resuming: resuming)

            return
        }

        guard let root = folder(for: data) else {
            notificate(data.notificationId, "Папка загрузок недоступна", "Подключите диск или выберите другую папку в настройках", "retry", ["data": retryData])

            return
        }

        remember(data, in: root)

        if let season = data.season, let episode = data.episode {
            let (seasonName, episodeName) = (season.nameOnDisk, episode.nameOnDisk)

            var path = DownloadPath(title: name, acting: data.acting.name, season: seasonName, episode: episodeName, quality: data.quality)
            // Begun under the former layout (aria2 keeps its «.aria2» beside an unfinished file): it goes on there.
            let former = DownloadPath.former(title: name, acting: data.acting.name, season: seasonName, episode: episodeName, quality: data.quality)
            if FileManager.default.fileExists(atPath: former.directory(in: root).appending(path: former.file + ".aria2").path(percentEncoded: false)) {
                path = former
            }
            let (movieDestination, movieFile) = (path.directory(in: root), path.file)

            Task {
                let started = await start(data, retryData: retryData, season: season, episode: episode, destination: movieDestination, file: movieFile, paused: resuming?.isPaused == true)
                if !started, resuming == nil { forget(data) }
            }
        } else {
            let file = DownloadPath.film(title: name, acting: data.acting.name, quality: data.quality)

            Task {
                let started = await start(data, retryData: retryData, season: nil, episode: nil, destination: root, file: file, paused: resuming?.isPaused == true)
                if !started, resuming == nil { forget(data) }
            }
        }
    }

    /// Whether the downloader took it.
    private func start(_ data: DownloadData, retryData: Data, season: MovieSeason?, episode: MovieEpisode?, destination: URL, file: String, paused: Bool) async -> Bool {
        let movie: MovieVideo

        do {
            movie = try await movieDetailsRepository.getMovieVideo(voiceActing: data.acting, season: season, episode: episode, favs: data.details.favs)
        } catch {
            notificate(data.notificationId, String(localized: "key.download.failed"), String(localized: "key.download.failed.notification-\(data.name)-\(error.localizedDescription)"), "retry", ["data": retryData])

            return false
        }

        guard !movie.needPremium else {
            notificate(data.notificationId, String(localized: "key.download.needPremium"), String(localized: "key.download.needPremium.notification-\(data.name)"), "need_premium")
            forget(data)

            return false
        }

        // КиноЗал: скачивание не считается просмотром — ни на сайте, ни в памяти выбора серии.

        guard let movieUrls = movie.getClosestTo(quality: data.quality) else { return false }

        if let subtitles = data.subtitles,
           let sub = movie.subtitles.first(where: { $0.name == subtitles.name }),
           let subtitlesUrl = URL(string: sub.link)
        {
            Task {
                let _: Aria2Response<String>? = try? await aria2Repository.call(
                    data: Aria2Request(
                        method: .addUri,
                        params: AddUriParams(
                            token: Const.token,
                            uris: [subtitlesUrl.absoluteString],
                            options: [
                                "dir": destination.path(percentEncoded: false),
                                "out": file.replacingOccurrences(of: ".mp4", with: " [\(sub.name)].\(subtitlesUrl.pathExtension)"),
                            ]
                        )
                    )
                )
            }
        }

        guard let response: Aria2Response<String> = try? await aria2Repository.call(
            data: Aria2Request(
                method: .addUri,
                params: AddUriParams(
                    token: Const.token,
                    uris: movieUrls.map(\.absoluteString),
                    options: [
                        "dir": destination.path(percentEncoded: false),
                        "out": file,
                        "pause": paused ? "true" : "false",
                    ]
                )
            )
        ) else {
            return false
        }

        if let gid = response.result {
            downloads.append(
                .init(
                    gid: gid,
                    data: data,
                    fileURL: destination.appending(path: file, directoryHint: .notDirectory)
                )
            )

            notificate(data.notificationId, String(localized: "key.download.downloading"), String(localized: "key.download.downloading.notification-\(data.name)"), "cancel", ["gid": gid])

            return true
        } else if let error = response.error {
            notificate(data.notificationId, String(localized: "key.download.failed"), String(localized: "key.download.failed.notification-\(data.name)-\(error.code.description)"), "retry", ["data": retryData])
        } else {
            notificate(data.notificationId, String(localized: "key.download.failed"), String(localized: "key.download.failed.notification-\(data.name)"), "retry", ["data": retryData])
        }

        return false
    }

    func maxConcurrentDownloadsChange() {
        Task {
            let _: Aria2Response<String>? = try? await aria2Repository.call(
                data: Aria2Request(
                    method: .changeGlobalOption,
                    params: OptionsParams(
                        token: Const.token,
                        options: [
                            "max-concurrent-downloads": Defaults[.maxConcurrentDownloads],
                        ]
                    )
                )
            )
        }
    }

    func remove(_ gid: String) {
        Task {
            guard let response: Aria2Response<String> = try? await aria2Repository.call(
                data: Aria2Request(
                    method: .remove,
                    params: GidParams(
                        token: Const.token,
                        gid: gid
                    )
                )
            ),
                let gid = response.result
            else {
                return
            }

            if let download = downloads.first(where: { $0.gid == gid }) {
                forget(download.data)

                if let retryData = download.data.retryData {
                    notificate(download.data.notificationId, String(localized: "key.download.canceled"), String(localized: "key.download.canceled.notification-\(download.data.name)"), "retry", ["data": retryData])
                } else {
                    notificate(download.data.notificationId, String(localized: "key.download.canceled"), String(localized: "key.download.canceled.notification-\(download.data.name)"))
                }
            }

            downloads.removeAll(where: { $0.gid == gid })

            removeDownloadResult(gid)
        }
    }

    /// At once: aria2's own pause waits for the connections to wind down, which with a slow video server takes up to
    /// its timeouts, and meanwhile the download goes on showing as active.
    func pause(_ gid: String) {
        Task {
            guard let response: Aria2Response<String> = try? await aria2Repository.call(
                data: Aria2Request(
                    method: .forcePause,
                    params: GidParams(
                        token: Const.token,
                        gid: gid
                    )
                )
            ),
                let gid = response.result,
                let index = downloads.firstIndex(where: { $0.gid == gid })
            else {
                return
            }

            downloads[index].pause()
            rememberPause(downloads[index].data, true)
        }
    }

    func unpause(_ gid: String) {
        Task {
            guard let response: Aria2Response<String> = try? await aria2Repository.call(
                data: Aria2Request(
                    method: .unpause,
                    params: GidParams(
                        token: Const.token,
                        gid: gid
                    )
                )
            ),
                let gid = response.result,
                let index = downloads.firstIndex(where: { $0.gid == gid })
            else {
                return
            }

            downloads[index].unpause()
            rememberPause(downloads[index].data, false)
        }
    }

    private func removeDownloadResult(_ gid: String) {
        Task {
            let _: Aria2Response<String>? = try? await aria2Repository.call(
                data: Aria2Request(
                    method: .removeDownloadResult,
                    params: GidParams(
                        token: Const.token,
                        gid: gid
                    )
                )
            )
        }
    }

    func terminate() {
        // A process that never started can't be stopped (Foundation would raise).
        guard process.isRunning else { return }
        process.terminate()
    }
}
