import ComposableArchitecture
import SwiftUI

struct WatchSheetView: View {
    let store: StoreOf<MovieSelectionFeature>

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        MovieSelectionSheet(store: store, sharesLinks: true) {
            VStack(alignment: .center, spacing: 8) {
                Image(.kinoZalMark)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 54, height: 54)

                Text(verbatim: store.details?.nameRussian ?? "Прежде чем начать")
                    .font(KP.font(26, .heavy))
                    .foregroundStyle(KP.fg)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                Text(verbatim: store.details?.series != nil ? "Выберите озвучку, сезон и серию" : "Выберите озвучку и качество")
                    .font(KP.font(15, .medium))
                    .foregroundStyle(KP.fg55)
                    .multilineTextAlignment(.center)
            }
        } actions: {
            Button {
                startWatching()
            } label: {
                Label("Смотреть", systemImage: "play.fill")
                    .frame(width: 220)
            }
            .buttonStyle(KPPrimaryButtonStyle(size: 15))
            .opacity(store.selectedQuality != nil ? 1 : 0.45)
            .disabled(store.selectedQuality == nil)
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
        guard let data = store.state.playerData else { return }

        dismissWindow(id: Windows.player.id)
        openWindow(id: Windows.player.id, value: data)

        dismiss()
    }
}
