import ComposableArchitecture
import SwiftUI

struct SignInSheetView: View {
    @Bindable var store: StoreOf<SignInFeature>

    @Environment(\.dismiss) private var dismiss

    @State private var showPassword: Bool = false

    private enum FocusedField {
        case username, password
    }

    @FocusState private var focusedField: FocusedField?

    var body: some View {
        VStack(alignment: .center, spacing: 25) {
            if store.status.isLoading {
                KPSheetHeader(symbol: "person.circle", title: Text("key.sign_in.enter"), subtitle: Text("key.request.wait"))

                Spacer()

                Button("key.cancel") {
                    store.send(.cancelRequest, animation: .easeInOut)
                }
                .buttonStyle(KPSheetButtonStyle())
            } else {
                KPSheetHeader(symbol: "person.circle", title: Text("key.sign_in.label"), subtitle: Text("key.sign_in.description"), lines: 2)

                fields
                    .onAppear {
                        focusedField = .username
                    }

                VStack(alignment: .center, spacing: 10) {
                    Button("key.sign_in") {
                        store.send(.submit)
                    }
                    .buttonStyle(KPSheetButtonStyle(primary: true))
                    .disabled(!store.canSubmit)
                    .animation(.easeInOut, value: store.canSubmit)

                    KPSheetCancelButton()
                }
            }
        }
        .kpSheetLayout()
        .background(KP.bg)
        .alert("key.ops", isPresented: Binding { store.status.error != nil } set: { _ in }) {
            Button("key.retry") {
                store.send(.retry, animation: .easeInOut)
            }

            Button("key.cancel", role: .cancel) { dismiss() }
        } message: {
            if let error = store.status.error {
                Text(error.kpMessage)
            }
        }
        .dialogSeverity(.critical)
    }

    private var fields: some View {
        VStack(spacing: 2.5) {
            HStack(alignment: .center, spacing: 8) {
                Text("key.username")

                TextField("key.username", text: $store.username, prompt: Text(String(localized: "key.username.full").lowercased()))
                    .focused($focusedField, equals: .username)
                    .onSubmit {
                        focusedField = .password
                    }
            }
            .padding(.vertical, 10)

            Divider()

            HStack(alignment: .center, spacing: 8) {
                Text("key.password")

                Group {
                    let prompt = Text(String(localized: "key.password").lowercased())
                    if showPassword {
                        TextField("key.password", text: $store.password, prompt: prompt)
                    } else {
                        SecureField("key.password", text: $store.password, prompt: prompt)
                    }
                }
                .focused($focusedField, equals: .password)
                .onSubmit {
                    store.send(.submit)
                }

                if !store.password.isEmpty {
                    eye
                }
            }
            .padding(.vertical, 10)
            .animation(.easeInOut(duration: 0.15), value: store.password.isEmpty)
        }
        .textFieldStyle(.plain)
        .multilineTextAlignment(.trailing)
        .padding(.horizontal, 15)
        .padding(.vertical, 5)
        .kpField()
    }

    /// Shows the password while it's held down.
    private var eye: some View {
        Image(systemName: "eye")
            .foregroundStyle(Color.accentColor.opacity(showPassword ? 0.5 : 1))
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        withAnimation(.easeInOut(duration: 0.15)) {
                            showPassword = true
                        }
                    }
                    .onEnded { _ in
                        withAnimation(.easeInOut(duration: 0.15)) {
                            showPassword = false
                        } completion: {
                            focusedField = .password
                        }
                    },
            )
    }
}
