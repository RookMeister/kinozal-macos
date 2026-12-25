import Defaults
import SwiftUI

/// «Загрузки» in the sidebar: what's downloading, what has been downloaded, and the folder.
struct DownloadsPage: View {
    @Environment(Downloader.self) private var downloader
    @Environment(\.kpMetrics) private var metrics
    @Default(.finishedDownloads) private var allFinished

    private var finished: [FinishedDownload] { allFinished.shown }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: metrics.sectionGap - 6) {
                KPScreenHeader(title: "Загрузки", subtitle: "Папка «Загрузки › \(Downloader.folderName)»") {
                    Button {
                        guard let folder = Downloader.folderURL else { return }
                        let target = FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) ? folder : folder.deletingLastPathComponent()
                        NSWorkspace.shared.open(target)
                    } label: {
                        Label("Показать в Finder", systemImage: "folder")
                    }
                    .buttonStyle(KPSecondaryButtonStyle(size: 13))
                }

                if !downloader.downloads.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        KPSectionTitle(title: "Сейчас загружается")
                        DownloadsView()
                    }
                    .padding(.horizontal, KP.gutter)
                }

                if !finished.isEmpty {
                    history
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kpBelowTopBar()
            .padding(.bottom, metrics.screenBottom)
            .animation(.easeInOut, value: finished)
        }
        .overlay {
            if let reason = downloader.unavailableReason {
                KPEmptyView(message: reason, symbol: "exclamationmark.triangle")
            } else if downloader.downloads.isEmpty, finished.isEmpty {
                KPEmptyView(message: "Ваши загрузки появятся здесь", symbol: "arrow.down.circle")
            }
        }
        .kpScreenBackground()
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                KPSectionTitle(title: "Загружено", count: finished.count)
                Spacer()
                Button("Очистить") { allFinished = allFinished.hiding(Set(finished.map(\.id))) }
                    .buttonStyle(.plain)
                    .font(KP.font(13, .semibold))
                    .foregroundStyle(KP.fg55)
                    .help("Убрать всё из списка. Файлы останутся на диске")
            }

            LazyVStack(spacing: 8) {
                ForEach(finished) { item in
                    FinishedDownloadRow(item: item) {
                        allFinished = allFinished.hiding([item.id])
                    }
                }
            }
        }
        .padding(.horizontal, KP.gutter)
    }
}

/// A downloaded file: its title (a click opens the page), what exactly it is, and the file itself.
private struct FinishedDownloadRow: View {
    let item: FinishedDownload
    let remove: () -> Void

    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var isOpening = false

    var body: some View {
        let isOnDisk = item.isOnDisk
        HStack(spacing: 14) {
            KPRouteLink(route: .details(item.movie)) {
                HStack(spacing: 14) {
                    KPRemoteImage(url: item.movie.poster, downsample: KP.cardPosterPixels())
                        .frame(width: 40, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: item.movie.name ?? "")
                            .font(KP.font(14, .semibold))
                            .foregroundStyle(KP.fg)
                        Text(verbatim: item.detail)
                            .font(KP.font(12.5))
                            .foregroundStyle(KP.fg55)
                        Text(verbatim: facts(isOnDisk: isOnDisk))
                            .font(KP.font(12))
                            .foregroundStyle(KP.fg38)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOnDisk {
                Button(action: play) { Image(systemName: "play.fill") }
                    .help("Смотреть")
                    .accessibilityLabel(Text(verbatim: "Смотреть"))
                    .disabled(isOpening)
                Button { NSWorkspace.shared.activateFileViewerSelecting([item.fileURL]) } label: { Image(systemName: "folder") }
                    .help("Показать в Finder")
            }
            Button(action: remove) { Image(systemName: "xmark") }
                .help(isOnDisk ? "Убрать из списка. Файл останется на диске" : "Убрать из списка")
        }
        .buttonStyle(KPIconButtonStyle(diameter: 30))
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KP.surface))
    }

    /// In the app's own player, so it's kept where it was left and marked as watched. A file it can't tell whose it is
    /// opens in the system's.
    private func play() {
        isOpening = true
        Task {
            defer { isOpening = false }
            var item = item
            if item.data == nil { item.data = await DownloadIdentity.find(item) }
            guard let data = item.playerData(among: Defaults[.finishedDownloads]) else {
                NSWorkspace.shared.open(item.fileURL)
                return
            }
            dismissWindow(id: Windows.player.id)
            openWindow(id: Windows.player.id, value: data)
        }
    }

    /// «12 декабря, 15:40 · 2,1 ГБ».
    private func facts(isOnDisk: Bool) -> String {
        let date = item.date.formatted(.dateTime.day().month(.wide).hour().minute().locale(Locale(identifier: "ru")))
        guard isOnDisk else { return "\(date) · файла нет на диске" }
        return item.size > 0 ? "\(date) · \(item.size.formatted(.byteCount(style: .file)))" : date
    }
}
