import Defaults
import Dependencies
import SwiftUI

/// A sheet in the app's look: an icon in the sun's colour, the title, a close button in the corner, the content on
/// the app's background.
struct KPSheet<Content: View>: View {
    let title: String
    var subtitle: String?
    var symbol: String?
    var width: CGFloat = 560
    var height: CGFloat?
    @ViewBuilder var content: () -> Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        sheetBody.kpFocusRingOnTab()
    }

    private var sheetBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(KP.sun)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(KP.sun.opacity(0.14)))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title)
                        .font(KP.font(19, .bold))
                        .foregroundStyle(KP.fg)
                    if let subtitle, !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .font(KP.font(14, .medium))
                            .foregroundStyle(KP.fg55)
                    }
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(KPIconButtonStyle(diameter: 26))
                .keyboardShortcut(.cancelAction)
            }

            content()
        }
        .padding(20)
        .frame(width: width)
        .frame(height: height)
        .background(KP.bg)
    }
}
