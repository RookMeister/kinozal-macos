import ComposableArchitecture
import SwiftUI

/// The sheet that names a bookmarks folder: a new one, or a new name for one. One field, then a wait and, if the site
/// refused, a retry.
struct FolderNameSheet: View {
    @Bindable var store: StoreOf<FolderNameFeature>

    @Environment(\.dismiss) private var dismiss

    @FocusState private var isNameFocused: Bool

    private var isNew: Bool { store.folder == nil }

    var body: some View {
        Group {
            switch store.status {
            case .data:
                VStack(alignment: .center, spacing: 25) {
                    header(Text(verbatim: isNew ? "Новая папка" : "Переименовать папку"), Text(verbatim: isNew ? "Название папки для закладок" : "Новое название папки"), reservesLine: false)

                    TextField("key.name", text: $store.name, prompt: Text(verbatim: "Название").foregroundStyle(KP.fg38))
                        .textFieldStyle(.plain)
                        .font(KP.font(16, .medium))
                        .foregroundStyle(KP.fg)
                        .focused($isNameFocused)
                        .onSubmit { store.send(.submit) }
                        .padding(.horizontal, 16)
                        .frame(height: 48)
                        .kpField()
                        .overlay(KP.sun.opacity(isNameFocused ? 0.6 : 0), in: .rect(cornerRadius: 12, style: .continuous).stroke(lineWidth: 1.5))
                        .animation(.easeOut(duration: 0.15), value: isNameFocused)

                    VStack(alignment: .center, spacing: 10) {
                        Button {
                            store.send(.submit)
                        } label: {
                            Text(isNew ? "key.create" : "key.rename")
                        }
                        .buttonStyle(KPSheetButtonStyle(primary: true, enabled: store.canSubmit))
                        .disabled(!store.canSubmit)
                        .animation(.easeInOut, value: store.canSubmit)

                        cancelButton
                    }
                }
                .onAppear {
                    isNameFocused = true
                }
            case .loading:
                VStack(alignment: .center, spacing: 25) {
                    header(Text(isNew ? "key.create.enter" : "key.rename.enter"), Text("key.request.wait"), reservesLine: true)

                    Spacer()

                    Button {
                        store.send(.back, animation: .easeInOut)
                    } label: {
                        Text("key.cancel")
                    }
                    .buttonStyle(KPSheetButtonStyle())
                }
            case .error:
                VStack(alignment: .center, spacing: 25) {
                    header(Text("key.ops"), Text("key.name.error"), reservesLine: true)

                    Spacer()

                    VStack(alignment: .center, spacing: 10) {
                        Button {
                            store.send(.back, animation: .easeInOut)
                        } label: {
                            Text("key.retry")
                        }
                        .buttonStyle(KPSheetButtonStyle(primary: true))

                        cancelButton
                    }
                }
            }
        }
        .padding(.horizontal, 35)
        .padding(.top, 35)
        .padding(.bottom, 25)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 520)
        .background(KP.bg)
    }

    private func header(_ title: Text, _ subtitle: Text, reservesLine: Bool) -> some View {
        VStack(alignment: .center, spacing: 5) {
            Image(systemName: isNew ? "folder.badge.plus" : "pencil.circle")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(KP.sun)

            title
                .font(KP.font(24, .heavy))
                .foregroundStyle(KP.fg)

            Group {
                if reservesLine {
                    subtitle.lineLimit(1, reservesSpace: true)
                } else {
                    subtitle
                }
            }
            .font(KP.font(14, .medium))
            .foregroundStyle(KP.fg55)
            .multilineTextAlignment(.center)
        }
    }

    private var cancelButton: some View {
        Button {
            dismiss()
        } label: {
            Text("key.cancel")
        }
        .buttonStyle(KPSheetButtonStyle())
    }
}
