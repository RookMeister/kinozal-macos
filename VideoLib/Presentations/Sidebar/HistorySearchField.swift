import SwiftUI

/// The search over «История»: ⌘F goes to it, Esc and the cross clear it.
struct HistorySearchField: View {
    @Binding var query: String
    @Environment(\.kpMetrics) private var metrics
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(KP.fg55)
                .accessibilityHidden(true)
            TextField(text: $query) {
                Text(verbatim: "Поиск в истории")
                    .foregroundStyle(KP.fg38)
            }
            .textFieldStyle(.plain)
            .font(KP.font(13.5, .medium))
            .foregroundStyle(KP.fg)
            .focused($isFocused)
            .onExitCommand {
                if query.isEmpty { isFocused = false } else { query = "" }
            }
            if !query.isEmpty {
                Button {
                    query = ""
                    isFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(KP.fg38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Очистить")
                .accessibilityLabel(Text(verbatim: "Очистить поиск"))
            }
        }
        .padding(.horizontal, 12)
        .frame(width: metrics.compact ? 180 : 240, height: 34)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KP.surface))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(isFocused ? KP.fg38 : KP.line, lineWidth: 1))
        .background {
            Button { isFocused = true } label: { EmptyView() }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }
}

/// Nothing found.
struct HistoryNothingFound: View {
    let query: String
    let clear: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(KP.fg38)
                .accessibilityHidden(true)
            Text(verbatim: "По запросу «\(query.trimmingCharacters(in: .whitespaces))» ничего не нашлось")
                .font(KP.font(14, .medium))
                .foregroundStyle(KP.fg55)
                .multilineTextAlignment(.center)
            Button(action: clear) { Text(verbatim: "Очистить") }
                .buttonStyle(KPSecondaryButtonStyle(size: 13))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
        .padding(.horizontal, KP.gutter)
    }
}
