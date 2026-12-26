import ComposableArchitecture
import Dependencies
import SwiftUI

/// The top of a sheet: its symbol, what it asks, a line or two under it.
struct KPSheetHeader: View {
    let symbol: String
    let title: Text
    let subtitle: Text
    /// The lines the subtitle holds, filled or not: the sheet doesn't change its height.
    var lines = 1

    var body: some View {
        VStack(alignment: .center, spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(KP.sun)

            title
                .font(KP.font(24, .heavy))
                .foregroundStyle(KP.fg)

            subtitle
                .font(KP.font(14, .medium))
                .foregroundStyle(KP.fg55)
                .lineLimit(lines, reservesSpace: true)
                .multilineTextAlignment(.center)
        }
    }
}

/// «Отмена»: closes the sheet.
struct KPSheetCancelButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button("key.cancel") { dismiss() }
            .buttonStyle(KPSheetButtonStyle())
    }
}

extension View {
    /// A sheet's margins and width.
    func kpSheetLayout() -> some View {
        padding(.horizontal, 35)
            .padding(.top, 35)
            .padding(.bottom, 25)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 520)
    }
}

/// The watch and the download sheets: a header, the choice, the buttons; what went wrong and the way to sign in.
struct MovieSelectionSheet<Header: View, Actions: View>: View {
    @Bindable var store: StoreOf<MovieSelectionFeature>
    var sharesLinks = false
    var choosesSubtitles = false
    @ViewBuilder let header: () -> Header
    @ViewBuilder let actions: () -> Actions

    @Environment(\.dismiss) private var dismiss
    @Dependency(\.appRouter) private var appRouter
    @State private var isLoginPresented = false

    private var needsSignIn: Bool {
        if case .loginRequired? = store.error?.base as? VideoLibError { true } else { false }
    }

    var body: some View {
        VStack(alignment: .center, spacing: 25) {
            header()

            MovieSelectionFields(store: store, sharesLinks: sharesLinks, choosesSubtitles: choosesSubtitles, isLoginPresented: $isLoginPresented)

            VStack(alignment: .center, spacing: 10, content: actions)
        }
        .alert("key.ops", isPresented: $store.isErrorPresented) {
            if needsSignIn {
                Button("key.sign_in", role: .destructive, action: signIn)
            }

            Button("key.ok", role: .cancel) { dismiss() }
        } message: {
            if let error = store.error?.base {
                Text(error.kpMessage)
            }
        }
        .dialogSeverity(.critical)
        .confirmationDialog("key.sign_in.label", isPresented: $isLoginPresented) {
            Button("key.sign_in", action: signIn)
        } message: {
            Text("key.sign_in.access")
        }
        .kpSheetLayout()
        .onAppear {
            store.send(.onAppear)
        }
    }

    private func signIn() {
        dismiss()
        appRouter.present(.signIn)
    }
}
