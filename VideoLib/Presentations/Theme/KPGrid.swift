import Defaults
import Dependencies
import SwiftUI

/// Cards in a grid that fills the width (lists, search results, bookmarks).
struct KPGrid<Item: Identifiable, Card: View>: View {
    let items: [Item]
    /// nil: the size tier's card width.
    var itemWidth: CGFloat?
    @ViewBuilder var card: (Item) -> Card

    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        let width = itemWidth ?? metrics.card
        LazyVGrid(columns: [GridItem(.adaptive(minimum: width, maximum: width + 16), spacing: metrics.compact ? 16 : 18, alignment: .top)], alignment: .leading, spacing: metrics.compact ? 22 : 26) {
            ForEach(items) { item in
                card(item)
            }
        }
        .padding(.horizontal, KP.gutter)
    }
}
