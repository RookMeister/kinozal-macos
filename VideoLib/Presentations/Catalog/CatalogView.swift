import ComposableArchitecture
import SwiftUI

/// A section of «Каталог»: its genres and «лучшие» by genre and year, then all its titles.
struct CatalogView: View {
    let store: StoreOf<CatalogFeature>
    let section: CatalogSection

    var body: some View {
        if let page = store.scope(state: \.pages[id: section], action: \.pages[id: section]) {
            ListView(store: page.scope(state: \.list, action: \.list)) {
                if let type = store.state.type(for: section) {
                    CatalogGenresView(type: type)
                        .equatable()
                }
            }
            .onAppear { store.send(.onAppear) }
        }
    }
}
