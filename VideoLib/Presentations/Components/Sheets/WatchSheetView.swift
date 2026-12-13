import ComposableArchitecture
import Dependencies
import SwiftUI

struct WatchSheetView: View {
    @Bindable var store: StoreOf<MovieSelectionFeature>

    private var details: MovieDetailed? { store.details }
    private var seasons: [MovieSeason]? { store.seasons }
    private var movie: MovieVideo? { store.movie }
    private var error: (any Error)? { store.error?.base }

    private var selectedActing: MovieVoiceActing? { store.selectedActing }
    private var selectedSeason: MovieSeason? { store.selectedSeason }
    private var selectedEpisode: MovieEpisode? { store.selectedEpisode }
    private var selectedQuality: String? { store.selectedQuality }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    @Dependency(\.appRouter) private var appRouter


    @State private var isLoginPresented: Bool = false

    var body: some View {
        VStack(alignment: .center, spacing: 25) {
            VStack(alignment: .center, spacing: 8) {
                Image(.kinoZalMark)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 54, height: 54)

                Text(verbatim: details?.nameRussian ?? "Прежде чем начать")
                    .font(KP.font(26, .heavy))
                    .foregroundStyle(KP.fg)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                Text(verbatim: details?.series != nil ? "Выберите озвучку, сезон и серию" : "Выберите озвучку и качество")
                    .font(KP.font(15, .medium))
                    .foregroundStyle(KP.fg55)
                    .multilineTextAlignment(.center)
            }

            MovieSelectionFields(store: store, sharesLinks: true, isLoginPresented: $isLoginPresented)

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
        .onAppear {
            store.send(.onAppear)
        }
        #if DEBUG
        .onChange(of: store.selectedQuality) {
            // Test hook: KP_AUTOPLAY starts playback as soon as the choice is ready.
            if ProcessInfo.processInfo.environment["KP_AUTOPLAY"] != nil, store.selectedQuality != nil {
                startWatching()
            }
        }
        #endif
    }

    private var actions: some View {
        VStack(alignment: .center, spacing: 10) {
            Button {
                startWatching()
            } label: {
                Label("Смотреть", systemImage: "play.fill")
                    .frame(width: 220)
            }
            .buttonStyle(KPPrimaryButtonStyle(size: 15))
            .opacity(selectedQuality != nil ? 1 : 0.45)
            .disabled(selectedQuality == nil)
            .keyboardShortcut(.defaultAction)

            Button {
                dismiss()
            } label: {
                Text(verbatim: "Отмена")
                    .frame(width: 220)
            }
            .buttonStyle(KPSecondaryButtonStyle(size: 15))
            .keyboardShortcut(.cancelAction)
        }
    }

    private func startWatching() {
        guard let details, let selectedActing, let selectedQuality, let movie else { return }

        dismissWindow(id: Windows.player.id)

        openWindow(
            id: Windows.player.id,
            value: PlayerData(details: details, selectedActing: selectedActing, seasons: seasons, selectedSeason: selectedSeason, selectedEpisode: selectedEpisode, selectedQuality: selectedQuality, movie: movie)
        )

        dismiss()
    }
}
