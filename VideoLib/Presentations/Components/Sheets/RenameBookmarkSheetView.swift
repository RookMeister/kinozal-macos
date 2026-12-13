import ComposableArchitecture
import SwiftUI

struct RenameBookmarkSheetView: View {
    @Bindable var store: StoreOf<RenameBookmarkFeature>

    var body: some View {
        FolderNameSheet(
            icon: "pencil.circle",
            title: "Переименовать папку",
            subtitle: "Новое название папки",
            action: "key.rename",
            waitTitle: "key.rename.enter",
            name: $store.name,
            status: store.status,
            canSubmit: store.canSubmit,
            submit: { store.send(.submit) },
            cancelRequest: { store.send(.cancelRequest, animation: .easeInOut) },
            retry: { store.send(.retry, animation: .easeInOut) }
        )
    }
}
