import AVKit
import ComposableArchitecture
import Defaults
import SwiftUI

struct DetailsView: View {
    @Bindable var store: StoreOf<DetailsFeature>

    @State private var isSchedulePresented = false

    var body: some View {
        ScrollView(.vertical) {
            // Laid out from the first frame: the card's name and picture, stand-ins for the rest (see
            // DetailsComponentView), so opening a title never shows a blank or a half-built page.
            if store.details.error == nil {
                DetailsComponentView(details: store.details.data, previewTitle: store.title ?? "", previewPoster: store.poster, isSchedulePresented: $isSchedulePresented)
                    .environment(store)
                    // Never wider than the window gives it: nothing in the page pushes the sidebar out.
                    .frame(minWidth: 0, maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scrollIndicators(.automatic)
        .ignoresSafeArea(edges: .top)
        .overlay {
            if let error = store.details.error {
                KPErrorView(message: error.kpMessage) {
                    store.send(.reload)
                }
            }
        }
        .background {
            Button("") { store.send(.reload) }
                .keyboardShortcut("r", modifiers: .command)
                .opacity(0)
        }
        .onAppear {
            store.send(.onAppear)
        }
        .sheet(item: $store.scope(state: \.destination?.bookmarks, action: \.destination.bookmarks)) { store in
            BookmarksSheetView(store: store)
        }
        .sheet(item: $store.scope(state: \.destination?.createBookmark, action: \.destination.createBookmark)) { store in
            CreateBookmarkSheetView(store: store)
        }
        .sheet(isPresented: $isSchedulePresented) {
            if let details = store.details.data, let schedule = details.schedule, !schedule.isEmpty {
                ScheduleSheetView(schedule: schedule)
            }
        }
        .onChange(of: store.trailerStream) { _, url in
            // The trailer in a window of its own, straight into full screen (as the banner's goes).
            guard let url else { return }
            store.trailerStream = nil
            let player = AVPlayer(url: url)
            player.play()
            TrailerWindow.present(player: player, from: nil, title: store.details.data?.nameRussian ?? store.title ?? "") {
                player.pause()
            }
        }
        .alert($store.scope(state: \.alert, action: \.alert))
        .dialogSeverity(.critical)
        .kpScreenBackground()
    }
}
