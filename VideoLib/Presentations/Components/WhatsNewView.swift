import Defaults
import SwiftUI

/// «Что нового» over the main window: by itself once after an update, and from Help.
struct WhatsNewSheet: ViewModifier {
    @Bindable private var ui = AppUI.shared

    private var isDue: Bool {
        WhatsNew.latest.isDue(seen: Defaults[.whatsNewSeen], appVersion: AppInfo.version)
    }

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $ui.isWhatsNewPresented) {
                // Closed: shown. From Help before its version is out, it will still come up after the update.
                if isDue { Defaults[.whatsNewSeen] = WhatsNew.latest.version }
            } content: {
                WhatsNewView(news: .latest)
            }
            .task {
                guard isDue else { return }

                // A fresh install has nothing to compare with: the first-run screen is enough.
                guard SiteAddress.isConfigured(Defaults[.mirror]) else {
                    Defaults[.whatsNewSeen] = WhatsNew.latest.version
                    return
                }

                // Once the window is up. The alert about the history matters more: then it waits for the next launch.
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled, ui.historyTrouble == nil else { return }

                ui.isWhatsNewPresented = true
            }
    }
}

/// The picture on the left, the version's changes on the right.
private struct WhatsNewView: View {
    let news: WhatsNew

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                WhatsNewPicture(symbol: news.symbol, tags: news.tags)
                    .frame(width: 350)

                changes
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, 40)
            }
            .frame(maxHeight: .infinity)

            HStack {
                Text(verbatim: "Открыть снова: Справка → Что нового")
                    .font(KP.font(12))
                    .foregroundStyle(KP.fg55)

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Text(verbatim: "Понятно")
                }
                .buttonStyle(KPSheetButtonStyle(primary: true, width: 120))
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
        }
        // Within the smallest main window.
        .frame(width: 840, height: 560)
        .background {
            ZStack {
                KP.bg
                RadialGradient(colors: [KP.sun.opacity(0.26), KP.sun.opacity(0.08), .clear], center: UnitPoint(x: 0.2, y: 0.45), startRadius: 0, endRadius: 480)
            }
        }
        .kpFocusRingOnTab()
        .onExitCommand { dismiss() }
    }

    private var changes: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "Что нового в версии \(news.version)")
                .font(KP.font(13, .semibold))
                .foregroundStyle(KP.sun)

            Text(verbatim: news.title)
                .font(KP.font(28, .bold))
                .foregroundStyle(KP.fg)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)

            Text(verbatim: news.summary)
                .font(KP.font(14.5))
                .foregroundStyle(KP.fg70)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: 16) {
                ForEach(news.points, id: \.title) { point in
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: point.symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(KP.sun)
                            .frame(width: 36, height: 36)
                            .background(KP.sun.opacity(0.16), in: .rect(cornerRadius: 9, style: .continuous))
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: point.title)
                                .font(KP.font(13.5, .semibold))
                                .foregroundStyle(KP.fg)
                            Text(verbatim: point.text)
                                .font(KP.font(13))
                                .foregroundStyle(KP.fg55)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, 24)

            if !news.fixes.isEmpty {
                Text(verbatim: "Исправлено")
                    .font(KP.font(13.5, .semibold))
                    .foregroundStyle(KP.fg)
                    .padding(.top, 24)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(news.fixes, id: \.self) { fix in
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(KP.good)
                                .accessibilityHidden(true)
                            Text(verbatim: fix)
                                .foregroundStyle(KP.fg55)
                        }
                        .font(KP.font(13))
                    }
                }
                .padding(.top, 10)
            }
        }
        // Long lines wrap rather than get cut.
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Two turned cards, the symbol on the front one and words around them.
private struct WhatsNewPicture: View {
    let symbol: String
    let tags: [String]

    private static let places = [CGSize(width: -108, height: -138), CGSize(width: 104, height: -104), CGSize(width: -112, height: 100), CGSize(width: 96, height: 138)]

    var body: some View {
        let card = RoundedRectangle(cornerRadius: 42, style: .continuous)

        ZStack {
            card
                .fill(LinearGradient(colors: [KP.sun.opacity(0.75), KP.sun.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 200, height: 200)
                .rotationEffect(.degrees(-9))

            card
                .fill(KP.chip)
                .overlay(card.stroke(KP.line, lineWidth: 1))
                .frame(width: 200, height: 200)
                .rotationEffect(.degrees(6))

            Image(systemName: symbol)
                .font(.system(size: 78, weight: .medium))
                .foregroundStyle(.white)
                .shadow(color: KP.sun.opacity(0.6), radius: 18)

            ForEach(Array(zip(tags, Self.places)), id: \.0) { tag, place in
                Text(verbatim: tag)
                    .font(KP.font(12.5, .semibold))
                    .foregroundStyle(KP.fg)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(KP.surfaceHigh.opacity(0.9), in: .capsule)
                    .overlay(Capsule().stroke(KP.line, lineWidth: 1))
                    .offset(place)
            }
        }
        .accessibilityHidden(true)
    }
}
