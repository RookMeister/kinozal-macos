import SwiftUI

/// After «Убрать из списка», over the page's bottom for a few seconds: what went, and «Отменить».
struct RemovalBar: View {
    let name: String
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(verbatim: "«\(name)» больше не в списке")
                .font(KP.font(13.5, .semibold))
                .foregroundStyle(KP.fg)
                .lineLimit(1)
                .truncationMode(.middle)
            Button(action: undo) { Text(verbatim: "Отменить") }
                .buttonStyle(KPSecondaryButtonStyle(size: 13))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KP.surface))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 4)
        .padding(.horizontal, KP.gutter)
        .padding(.bottom, 18)
    }
}
