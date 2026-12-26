import Defaults
import Dependencies
import SwiftUI

/// A screen that couldn't load: what went wrong and «Повторить».
struct KPErrorView: View {
    let message: String
    /// The site wants a signed-in account: the button opens the sign-in instead of trying again.
    var signIn = false
    let retry: () -> Void

    @Dependency(\.appRouter) private var appRouter
    /// Signed in since the error: trying again is the way on now.
    @Default(.isLoggedIn) private var isLoggedIn

    /// The site refuses everything: one request tells whether it still does, and only then the page tries again.
    @Default(.siteBan) private var siteBan

    private var asksToSignIn: Bool { signIn && !isLoggedIn && siteBan == nil }

    init(message: String, signIn: Bool = false, retry: @escaping () -> Void) {
        self.message = message
        self.signIn = signIn
        self.retry = retry
    }

    /// What went wrong in words, and «Войти» in place of «Повторить» when only signing in helps.
    init(error: Error, retry: @escaping () -> Void) {
        message = error.kpMessage
        signIn = error.needsSignIn
        self.retry = retry
    }

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: asksToSignIn ? "person.crop.circle.badge.exclamationmark" : "wifi.exclamationmark")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(KP.fg38)
            Text(verbatim: siteBan?.text ?? message)
                .font(KP.font(14, .medium))
                .foregroundStyle(KP.fg70)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            if asksToSignIn {
                Button {
                    appRouter.present(.signIn)
                } label: {
                    Label("Войти", systemImage: "person.crop.circle")
                }
                .buttonStyle(KPPrimaryButtonStyle())
            } else {
                Button("Повторить") { if siteBan == nil { retry() } else { Task { await SiteAccess.retry() } } }
                    .buttonStyle(KPSecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: siteBan == nil) { _, isOpen in
            if isOpen { retry() }
        }
    }
}

/// Nothing here (an empty list, no results).
struct KPEmptyView: View {
    let message: String
    var symbol = "film.stack"

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(KP.fg38)
            Text(verbatim: message)
                .font(KP.font(14, .medium))
                .foregroundStyle(KP.fg55)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The app's own spinner: three dots in the sun's colour.
struct KPLoadingView: View {
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate * 5
            HStack(spacing: 8) {
                ForEach(0 ..< 3) { i in
                    Circle()
                        .fill(KP.sun)
                        .frame(width: 9, height: 9)
                        .opacity(0.3 + 0.7 * max(0, sin(t - Double(i) * 0.7)))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension KP {
    /// Kinopoisk's colours for a rating: green from 7, grey in the middle, red under 5.
    static func ratingColor(_ value: Float) -> Color {
        value >= 7 ? Color(red: 0.2, green: 0.62, blue: 0.27) : value >= 5 ? Color(white: 0.36) : Color(red: 0.78, green: 0.2, blue: 0.18)
    }

    static func ratingText(_ value: Float) -> String {
        String(format: "%.1f", value)
    }
}

extension View {
    /// ⌘R loads the page again.
    func kpReloads(_ reload: @escaping () -> Void) -> some View {
        background {
            Button("", action: reload)
                .keyboardShortcut("r", modifiers: .command)
                .opacity(0)
        }
    }
}

extension Array where Element: Identifiable {
    /// Among the last ones: time to load the next page.
    func isNearEnd(_ element: Element, within count: Int = 12) -> Bool {
        suffix(count).contains { $0.id == element.id }
    }
}
