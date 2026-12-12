import ComposableArchitecture
import Defaults
import SwiftUI

struct DetailsView: View {
    @Bindable var store: StoreOf<DetailsFeature>

    var body: some View {
        ScrollView(.vertical) {
            // Laid out from the first frame: the card's name and picture, stand-ins for the rest (see
            // DetailsComponentView), so opening a title never shows a blank or a half-built page.
            if store.details.error == nil {
                DetailsComponentView(details: store.details.data, previewTitle: store.title ?? "", previewPoster: store.poster)
                    .environment(store)
                    // Never wider than the window gives it: nothing in the page pushes the sidebar out.
                    .frame(minWidth: 0, maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scrollIndicators(.automatic)
        .kpReportsScrolling()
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
        .sheet(item: $store.scope(state: \.destination?.createBookmark, action: \.destination.createBookmark)) { store in
            CreateBookmarkSheetView(store: store)
        }
        .alert($store.scope(state: \.alert, action: \.alert))
        .dialogSeverity(.critical)
        .kpScreenBackground()
    }
}
