import AppKit
import Defaults
import SwiftUI

// MARK: - Pieces shared by the About window and Settings → «О программе»

/// The icon with a warm glow, «КиноЗал», the version, what the app is, the copyright.
struct AboutHero: View {
    var iconSize: CGFloat = 96

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: iconSize, height: iconSize)
                .background {
                    Circle()
                        .fill(RadialGradient(colors: [KP.sun.opacity(0.26), .clear], center: .center, startRadius: 0, endRadius: iconSize * 0.95))
                        .frame(width: iconSize * 1.9, height: iconSize * 1.9)
                }

            KPLogo(height: 26)
                .padding(.top, 2)

            Text(verbatim: AppInfo.versionLine)
                .font(KP.font(12.5, .medium).monospacedDigit())
                .foregroundStyle(KP.fg55)
                .textSelection(.enabled)

            Text(verbatim: AppInfo.summary)
                .font(KP.font(13))
                .foregroundStyle(KP.fg70)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 360)
                .padding(.top, 4)

            Text(verbatim: AppInfo.copyright)
                .font(KP.font(11.5, .medium))
                .foregroundStyle(KP.fg38)
        }
    }
}

/// The project's links: GitHub and «Сообщить о проблеме» always (greyed out until their address is decided), the
/// Telegram channel once it's set.
struct AboutLinks: View {
    private struct Item: Identifiable {
        let id: String
        let symbol: String
        let url: URL
    }

    private var items: [Item] {
        [
            Item(id: "GitHub", symbol: "chevron.left.forwardslash.chevron.right", url: AppLinks.repository),
            Item(id: "Telegram", symbol: "paperplane.fill", url: AppLinks.telegram),
            Item(id: "Сообщить о проблеме", symbol: "exclamationmark.bubble.fill", url: AppLinks.issues),
        ]
        .filter { $0.id != "Telegram" || AppLinks.isSet($0.url) }
    }

    static var isAvailable: Bool { true }

    var body: some View {
        // One row when it fits; in a narrow window the third link goes under the first two.
        ViewThatFits(in: .horizontal) {
            row(items)

            VStack(spacing: 8) {
                row(Array(items.prefix(2)))
                row(Array(items.dropFirst(2)))
            }
        }
    }

    private func row(_ items: [Item]) -> some View {
        HStack(spacing: 8) {
            ForEach(items) { item in
                let label = Label {
                    Text(verbatim: item.id)
                } icon: {
                    Image(systemName: item.symbol)
                }
                if AppLinks.isSet(item.url) {
                    Link(destination: item.url) { label }
                        .buttonStyle(KPSecondaryButtonStyle(size: 13))
                        .help(item.url.absoluteString)
                } else {
                    Button {} label: { label }
                        .buttonStyle(KPSecondaryButtonStyle(size: 13))
                        .disabled(true)
                        .opacity(0.5)
                        .help("Ссылка появится позже")
                }
            }
        }
    }
}

/// The projects this one grew from, as the MIT license asks to keep their notices.
struct UpstreamCredit: View {
    var body: some View {
        Text(verbatim: AppInfo.upstreamCredit)
            .font(KP.font(11.5, .medium))
            .foregroundStyle(KP.fg38)
            .textSelection(.enabled)
    }
}

// MARK: - Settings → «О программе»

/// The About page inside Settings: the hero, the links, the disclaimer and licenses, the credit.
struct AboutSettings: View {
    @Environment(\.openWindow) private var openWindow

    @State private var showDisclaimer = false

    var body: some View {
        VStack(spacing: 22) {
            AboutHero(iconSize: 88)
                .padding(.top, 8)

            if AboutLinks.isAvailable {
                AboutLinks()
            }
        }
        .frame(maxWidth: .infinity)

        SettingsGroup {
            SettingsRow(title: "Отказ от ответственности", subtitle: "Что приложение делает и чего не делает") {
                Button {
                    showDisclaimer = true
                } label: {
                    Text(verbatim: "Открыть")
                }
                .buttonStyle(KPSecondaryButtonStyle(size: 13))
            }

            SettingsRow(title: "Лицензии", subtitle: "Открытые библиотеки, на которых собрано приложение") {
                Button {
                    openWindow(id: Windows.licenses.id)
                } label: {
                    Text(verbatim: "Открыть")
                }
                .buttonStyle(KPSecondaryButtonStyle(size: 13))
            }
        }
        .sheet(isPresented: $showDisclaimer) {
            DisclaimerSheetView()
        }

        UpstreamCredit()
            .frame(maxWidth: .infinity)
    }
}

// MARK: - The About window

/// «О программе «КиноПохуй»»: a small window of its own in place of the standard panel.
struct AboutView: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 22) {
            AboutHero(iconSize: 104)

            if AboutLinks.isAvailable {
                AboutLinks()
            }

            VStack(spacing: 8) {
                Rectangle()
                    .fill(KP.line)
                    .frame(height: 1)
                    .padding(.bottom, 6)

                UpstreamCredit()

                Button {
                    openWindow(id: Windows.licenses.id)
                } label: {
                    Text(verbatim: "Лицензии")
                        .font(KP.font(11.5, .medium))
                        .foregroundStyle(KP.fg55)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 32)
        .padding(.top, 44)
        .padding(.bottom, 22)
        .frame(width: 460)
        .background(KP.bg)
    }
}

// MARK: - Disclaimer

/// The disclaimer's points (the strings file keeps them as a Markdown list), each after a dot in the sun's colour.
struct DisclaimerPoints: View {
    var fontSize: CGFloat = 13.5

    private var points: [AttributedString] {
        String(localized: "key.disclaimer.description")
            .split(separator: "\n")
            .map { line in
                let text = line.trimmingCharacters(in: .whitespaces).replacing(/^[-•]\s*/, with: "")
                return (try? AttributedString(markdown: text)) ?? AttributedString(text)
            }
            .filter { !$0.characters.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: "•")
                        .font(KP.font(fontSize, .heavy))
                        .foregroundStyle(KP.sun)

                    Text(point)
                        .font(KP.font(fontSize))
                        .foregroundStyle(KP.fg80)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Help → «Отказ от ответственности», and the same from Settings: the points and, once the site is set, its rules.
struct DisclaimerSheetView: View {
    @Default(.mirror) private var mirror

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        KPSheet(title: "Отказ от ответственности", symbol: "checkmark.shield.fill", width: 520) {
            DisclaimerPoints()
                .padding(16)
                .kpField()

            HStack(spacing: 10) {
                if SiteAddress.isConfigured(mirror) {
                    Link(destination: mirror.appending(path: "rules/", directoryHint: .notDirectory)) {
                        Text("key.site.rules")
                    }
                    .buttonStyle(KPSecondaryButtonStyle(size: 13))
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Text(verbatim: "Понятно")
                }
                .buttonStyle(KPSheetButtonStyle(primary: true, width: 150))
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
    }
}
