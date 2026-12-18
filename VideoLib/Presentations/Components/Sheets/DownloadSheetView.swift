import ComposableArchitecture
import Dependencies
import SwiftUI

struct DownloadSheetView: View {
    @Bindable var store: StoreOf<MovieSelectionFeature>

    private var details: MovieDetailed? { store.details }
    private var movie: MovieVideo? { store.movie }
    private var error: (any Error)? { store.error?.base }

    private var selectedActing: MovieVoiceActing? { store.selectedActing }
    private var selectedSeason: MovieSeason? { store.selectedSeason }
    private var selectedEpisode: MovieEpisode? { store.selectedEpisode }
    private var selectedQuality: String? { store.selectedQuality }
    private var selectedSubtitles: MovieSubtitles? { store.selectedSubtitles }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @Dependency(\.appRouter) private var appRouter
    @Environment(Downloader.self) private var downloader


    @State private var isLoginPresented: Bool = false

    var body: some View {
        VStack(alignment: .center, spacing: 25) {
            VStack(alignment: .center, spacing: 5) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(KP.sun)

                Text("key.before_starting")
                    .font(KP.font(24, .heavy))
                    .foregroundStyle(KP.fg)

                Text(details?.series == nil ? "Выберите озвучку и качество." : "key.download.description")
                    .font(KP.font(14, .medium))
                    .foregroundStyle(KP.fg55)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.center)
            }

            MovieSelectionFields(store: store, choosesSubtitles: true, isLoginPresented: $isLoginPresented)

            actions
        }
        .alert("key.ops", isPresented: $store.isErrorPresented) {
            if let videolibError = error as? VideoLibError, case .loginRequired = videolibError {
                Button(role: .destructive) {
                    dismiss()

                    appRouter.present(.signIn)
                } label: {
                    Text("key.sign_in")
                }
            }

            Button(role: .cancel) {
                dismiss()
            } label: {
                Text("key.ok")
            }
        } message: {
            if let error {
                Text(error.kpMessage)
            }
        }
        .dialogSeverity(.critical)
        .confirmationDialog("key.sign_in.label", isPresented: $isLoginPresented) {
            Button {
                dismiss()

                appRouter.present(.signIn)
            } label: {
                Text("key.sign_in")
            }
        } message: {
            Text("key.sign_in.access")
        }
        .padding(.horizontal, 35)
        .padding(.top, 35)
        .padding(.bottom, 25)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 520)
        .background(KP.bg)
        .onAppear {
            store.send(.onAppear)
        }
        .onChange(of: downloader.isRunning) {
            if !downloader.isRunning {
                dismiss()
            }
        }
    }

    /// «Скачать» starts the episode and keeps the window open, so several episodes can be queued one after another (it
    /// greys out for one already downloading); the others start their download and close it. How it goes is in
    /// «Загрузки».
    private var actions: some View {
        VStack(alignment: .center, spacing: 10) {
            Button {
                if let details, let selectedActing, let selectedQuality {
                    downloader.download(.init(details: details, acting: selectedActing, season: selectedSeason, episode: selectedEpisode, quality: selectedQuality, subtitles: selectedSubtitles))
                    // A film has nothing more to pick: the window goes.
                    if details.series == nil { dismiss() }
                }
            } label: {
                Text("key.download")
            }
            .buttonStyle(KPSheetButtonStyle(primary: true, enabled: selectedQuality != nil))
            .disabled(selectedQuality == nil
                || downloader.downloads.contains(where: {
                    $0.data.notificationId == "\(details?.movieId ?? "")\(selectedSeason?.seasonId ?? "")\(selectedEpisode?.episodeId ?? "")\(selectedActing?.translatorId ?? "")\(selectedQuality ?? "")".base64Encoded || $0.data.notificationId == "\(details?.movieId ?? "")\(selectedSeason?.seasonId ?? "")\(selectedActing?.translatorId ?? "")\(selectedQuality ?? "")".base64Encoded
                }))

            if NSWorkspace.shared.urlForApplication(toOpen: ExternalDownloaders.folx.url) != nil {
                Button {
                    if let selectedQuality, let movie, let movieURL = movie.getClosestTo(quality: selectedQuality)?.first, let selectedSubtitles, let subtitlesURL = URL(string: selectedSubtitles.link) {
                        openURL(
                            ExternalDownloaders.folx.url.appending(queryItems: [
                                .init(name: "urls", value: "\(movieURL.absoluteString)||\(subtitlesURL.absoluteString)"),
                                .init(name: "urlsCount", value: "2"),
                            ])
                        )
                    } else if let selectedQuality, let movie, let movieURL = movie.getClosestTo(quality: selectedQuality)?.first {
                        openURL(
                            ExternalDownloaders.folx.url.appending(queryItems: [
                                .init(name: "urls", value: movieURL.absoluteString),
                                .init(name: "urlsCount", value: "1"),
                            ])
                        )
                    }
                    dismiss()
                } label: {
                    Text(ExternalDownloaders.folx.localizedKey)
                }
                .buttonStyle(KPSheetButtonStyle(primary: true, enabled: selectedQuality != nil))
                .disabled(selectedQuality == nil)
            }

            if NSWorkspace.shared.urlForApplication(toOpen: ExternalDownloaders.motrix.url) != nil {
                Button {
                    if let selectedQuality, let movie, let movieURL = movie.getClosestTo(quality: selectedQuality)?.first, let selectedSubtitles, let subtitlesURL = URL(string: selectedSubtitles.link) {
                        openURL(
                            ExternalDownloaders.motrix.url.appending(queryItems: [
                                .init(name: "uris", value: "\(movieURL.absoluteString)\n\(subtitlesURL.absoluteString)"),
                            ])
                        )
                    } else if let selectedQuality, let movie, let movieURL = movie.getClosestTo(quality: selectedQuality)?.first {
                        openURL(
                            ExternalDownloaders.motrix.url.appending(queryItems: [
                                .init(name: "uri", value: movieURL.absoluteString),
                            ])
                        )
                    }
                    dismiss()
                } label: {
                    Text(ExternalDownloaders.motrix.localizedKey)
                }
                .buttonStyle(KPSheetButtonStyle(primary: true, enabled: selectedQuality != nil))
                .disabled(selectedQuality == nil)
            }

            if let details, details.series != nil {
                Button {
                    if let selectedActing, let selectedQuality, let selectedSeason {
                        downloader.download(.init(details: details, acting: selectedActing, season: selectedSeason, episode: selectedEpisode, quality: selectedQuality, subtitles: selectedSubtitles, all: true))
                        dismiss()
                    }
                } label: {
                    Text("key.download.season")
                }
                .buttonStyle(KPSheetButtonStyle(primary: true, enabled: selectedQuality != nil))
                .disabled(selectedQuality == nil
                    || downloader.downloads.contains(where: {
                        $0.data.notificationId == "\(details.movieId)\(selectedSeason?.seasonId ?? "")\(selectedActing?.translatorId ?? "")\(selectedQuality ?? "")".base64Encoded
                    }))
            }

            Button {
                dismiss()
            } label: {
                Text("key.cancel")
            }
            .buttonStyle(KPSheetButtonStyle())
        }
    }
}
