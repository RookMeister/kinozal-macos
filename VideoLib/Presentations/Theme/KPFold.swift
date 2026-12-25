import SwiftUI

/// How lists fold: quickly and with nothing sliding. The arrow turns, the rows fade where they are, and what's below closes
/// up at the same time. Another press doesn't wait for the end.
enum KPFolding {
    static let duration = 0.18
    /// More rows than this come and go at once: laying them all out for the sake of the movement would be felt.
    static let mostMoving = 60

    static func toggle(isStill: Bool, _ change: () -> Void) {
        withAnimation(isStill ? nil : .easeInOut(duration: duration), change)
    }
}

/// The arrow of what folds: to the right when it's folded, down when it's open.
struct KPFoldArrow: View {
    let isOpen: Bool
    var size: CGFloat = 12

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(KP.fg55)
            .rotationEffect(.degrees(isOpen ? 90 : 0))
            .frame(width: size + 4, height: size + 4)
            .accessibilityHidden(true)
    }
}

/// A day of a list, with how much it has. The whole line folds it.
struct KPDayHeader: View {
    let title: String
    let count: Int
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                KPFoldArrow(isOpen: isOpen)
                Text(verbatim: title)
                    .font(KP.font(16, .bold))
                    .foregroundStyle(KP.fg)
                Text(verbatim: count.formatted(.number.locale(Locale(identifier: "ru"))))
                    .font(KP.font(13, .semibold))
                    .foregroundStyle(KP.fg38)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(title), \(count)"))
        .accessibilityValue(Text(verbatim: isOpen ? "Раскрыто" : "Свёрнуто"))
        .accessibilityAddTraits(.isHeader)
    }
}

/// What folds under its line: cut off at the bottom as it closes, so the rows never lie over what's below.
struct KPFold<Content: View>: View {
    let isOpen: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            if isOpen { content().transition(.opacity) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }
}
