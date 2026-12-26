import ComposableArchitecture
import SwiftUI

struct DownloadSheetView: View {
    let store: StoreOf<MovieSelectionFeature>

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(Downloader.self) private var downloader

    private var isSeries: Bool { store.details?.series != nil }

    private var selection: DownloadData? {
        guard let details = store.details, let acting = store.selectedActing, let quality = store.selectedQuality else { return nil }
        return .init(details: details, acting: acting, season: store.selectedSeason, episode: store.selectedEpisode, quality: quality, subtitles: store.selectedSubtitles)
    }

    var body: some View {
        MovieSelectionSheet(store: store, choosesSubtitles: true) {
            KPSheetHeader(
                symbol: "arrow.down.circle",
                title: Text("key.before_starting"),
                subtitle: Text(isSeries ? "key.download.description" : "Выберите озвучку и качество."),
                lines: 2
            )
        } actions: {
            actions
        }
        .background(KP.bg)
        .onChange(of: downloader.isRunning) {
            if !downloader.isRunning {
                dismiss()
            }
        }
    }

    /// «Скачать» starts the episode and keeps the window open, so several episodes can be queued one after another (it
    /// greys out for one already downloading); the others start their download and close it. How it goes is in
    /// «Загрузки».
    @ViewBuilder
    private var actions: some View {
        let selection = selection
        let downloads = downloader.downloads

        Button("key.download") {
            if let selection {
                downloader.download(selection)
                // A film has nothing more to pick: the window goes.
                if !isSeries { dismiss() }
            }
        }
        .buttonStyle(KPSheetButtonStyle(primary: true))
        .disabled(selection == nil || downloads.contains { $0.data.notificationId == selection?.notificationId })

        ForEach(ExternalDownloader.allCases.filter(\.isInstalled)) { app in
            Button(app.title) {
                handOver(to: app)
            }
            .buttonStyle(KPSheetButtonStyle(primary: true))
            .disabled(selection == nil)
        }

        if isSeries {
            Button("key.download.season") {
                if let details = store.details, let selection, let season = store.selectedSeason {
                    downloader.download(.init(details: details, acting: selection.acting, season: season, episode: selection.episode, quality: selection.quality, subtitles: selection.subtitles, all: true))
                    dismiss()
                }
            }
            .buttonStyle(KPSheetButtonStyle(primary: true))
            .disabled(selection == nil || downloads.contains { download in selection.map(download.data.isSeason) ?? false })
        }

        KPSheetCancelButton()
    }

    /// The video, and the subtitles if chosen, to another app.
    private func handOver(to app: ExternalDownloader) {
        if let quality = store.selectedQuality, let video = store.movie?.getClosestTo(quality: quality)?.first {
            let subtitles = store.selectedSubtitles.flatMap { URL(string: $0.link) }
            openURL(app.link(for: [video, subtitles].compactMap { $0?.absoluteString }))
        }
        dismiss()
    }
}
