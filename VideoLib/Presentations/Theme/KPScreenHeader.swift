import Defaults
import Dependencies
import SwiftUI

/// A screen's big title under the top bar, with its own controls (filters, sorting) at the right.
struct KPScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: () -> Trailing

    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: title)
                    .font(KP.font(metrics.pageTitle, .heavy))
                    .tracking(-0.5)
                    .foregroundStyle(KP.fg)
                    .lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(KP.font(metrics.compact ? 13 : 14, .medium))
                        .foregroundStyle(KP.fg55)
                }
            }
            Spacer(minLength: 16)
            HStack(spacing: 10) {
                trailing()
            }
        }
        .padding(.horizontal, KP.gutter)
    }
}

extension KPScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

extension View {
    /// Room for the top bar above a screen's own content.
    func kpBelowTopBar(extra: CGFloat? = nil) -> some View {
        modifier(KPBelowTopBar(extra: extra))
    }
}

private struct KPBelowTopBar: ViewModifier {
    let extra: CGFloat?
    @Environment(\.kpMetrics) private var metrics

    func body(content: Content) -> some View {
        content.padding(.top, KP.topBarHeight + (extra ?? (metrics.compact ? 16 : 22)))
    }
}
