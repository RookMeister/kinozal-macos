import ComposableArchitecture
import SwiftUI

struct CreateBookmarkSheetView: View {
    @Bindable var store: StoreOf<CreateBookmarkFeature>

    var body: some View {
        FolderNameSheet(
            icon: "folder.badge.plus",
            title: "Новая папка",
            subtitle: "Название папки для закладок",
            action: "key.create",
            waitTitle: "key.create.enter",
            name: $store.name,
            status: store.status,
            canSubmit: store.canSubmit,
            submit: { store.send(.submit) },
            cancelRequest: { store.send(.cancelRequest, animation: .easeInOut) },
            retry: { store.send(.retry, animation: .easeInOut) }
        )
    }
}
