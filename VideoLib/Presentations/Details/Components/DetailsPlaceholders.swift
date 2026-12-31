import SwiftUI

/// The banner's buttons while the page loads: their shapes, at the buttons' own height, where «Смотреть» and the
/// rest will be, so the row doesn't jump when they come.
struct DetailsActionsPlaceholder: View {
    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        let height = metrics.control
        let scale: CGFloat = metrics.compact ? 0.85 : 1
        KPSkeleton(width: 168 * scale, height: height, fill: KP.fg.opacity(0.16))
        KPSkeleton(width: 150 * scale, height: height)
        KPSkeleton(width: 120 * scale, height: height)
        KPSkeleton(width: 140 * scale, height: height)
        KPSkeleton(width: 80 * scale, height: height)
        KPSkeleton(width: height, height: height)
    }
}

/// Under the banner while the page loads: a block of text, then the cast row's shape (circles and names).
struct DetailsSectionsPlaceholder: View {
    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.sectionGap) {
            VStack(alignment: .leading, spacing: metrics.stackGap + 4) {
                KPSkeleton(width: 140, height: metrics.section, radius: 6)
                ForEach([820, 780, 800, 420, 360, 440] as [CGFloat], id: \.self) { width in
                    KPSkeleton(width: width, height: 13)
                }
            }

            VStack(alignment: .leading, spacing: metrics.stackGap) {
                KPSkeleton(width: 120, height: metrics.section, radius: 6)
                HStack(alignment: .top, spacing: metrics.compact ? 14 : 16) {
                    ForEach(0 ..< 10, id: \.self) { _ in
                        VStack(spacing: 8) {
                            KPSkeleton(width: metrics.personPhoto, height: metrics.personPhoto, shape: Circle())
                            KPSkeleton(width: metrics.personPhoto * 0.8, height: 10)
                            KPSkeleton(width: metrics.personPhoto * 0.55, height: 9)
                        }
                        .frame(width: metrics.personColumn)
                    }
                }
                .padding(.vertical, 12)
                // As wide as the page, whatever the window: the circles that don't fit are cut off, the sidebar stays.
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
            }
        }
        .padding(.horizontal, KP.gutter)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .clipped()
    }
}
