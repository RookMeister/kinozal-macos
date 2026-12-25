import Defaults
import Dependencies
import SwiftUI

/// In place of the site's sections while the account has no premium, or isn't known to have it yet (see `PremiumRule`):
/// where to buy it, and checking again without signing in anew.
struct PremiumGateView: View {
    let gate: PremiumGate
    let isChecking: Bool
    /// Why the last check didn't work out: not the same as no premium.
    let error: String?
    let check: () -> Void

    @Default(.mirror) private var mirror
    @Environment(\.openURL) private var openURL
    @Dependency(\.appRouter) private var appRouter

    private var isMissing: Bool { gate == .missing }

    private var title: String {
        if isMissing { return "Нужен Premium" }
        return error == nil ? "Проверяем Premium" : "Не удалось проверить Premium"
    }

    private var message: String {
        if isMissing { return "На этом аккаунте нет действующей подписки. Оформите её на сайте и вернитесь сюда: доступ откроется после проверки." }
        return error ?? "Это займёт несколько секунд."
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "crown.fill")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(KP.sun)
                .frame(width: 58, height: 58)
                .background(Circle().fill(KP.sun.opacity(0.14)))
                .accessibilityHidden(true)

            Text(verbatim: title)
                .font(KP.font(24, .heavy))
                .foregroundStyle(KP.fg)

            Text(verbatim: message)
                .font(KP.font(14, .medium))
                .foregroundStyle(KP.fg70)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)

            if isMissing, let error {
                Text(verbatim: "Проверить не удалось: \(error)")
                    .font(KP.font(12.5, .medium))
                    .foregroundStyle(KP.bad)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)
            }

            VStack(spacing: 10) {
                if isMissing {
                    Button {
                        openURL(mirror.appending(path: "payments", directoryHint: .isDirectory))
                    } label: {
                        Text(verbatim: "Оформить Premium")
                    }
                    .buttonStyle(KPSheetButtonStyle(primary: true))
                }

                Button(action: check) {
                    Text(verbatim: isChecking ? "Проверяем…" : "Проверить снова")
                }
                .buttonStyle(KPSheetButtonStyle(primary: !isMissing))
                .disabled(isChecking)

                Button {
                    appRouter.present(.signOut)
                } label: {
                    Text(verbatim: "Выйти из аккаунта")
                }
                .buttonStyle(KPSheetButtonStyle())
            }
            .padding(.top, 8)

            Text(verbatim: "Загрузки и история на этом Mac доступны и без Premium.")
                .font(KP.font(12, .medium))
                .foregroundStyle(KP.fg38)
                .padding(.top, 4)
        }
        .padding(KP.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(KP.bg)
    }
}
