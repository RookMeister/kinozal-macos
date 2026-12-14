import Defaults
import Dependencies
import SwiftUI

/// A titled row of cards that scrolls sideways: by trackpad, or a page at a time with the arrows that show up
/// under the pointer.
struct KPRow<Item: Identifiable, Card: View>: View where Item.ID: Hashable {
    let title: String
    var count: Int?
    let items: [Item]
    /// nil: the size tier's card width and gap.
    var itemWidth: CGFloat?
    var spacing: CGFloat?
    /// «Все»: the row's full list.
    var seeAll: (() -> Void)?
    /// Cards with a name under the picture (the arrows centre on the picture above it); false for tiles.
    var captioned = true
    /// All its cards are made with the page (a title's page: nothing is put together mid-scroll), not as they come on
    /// screen (Home, with its dozens of rows). A very long row is lazy all the same.
    var eager = false
    /// Where the row opens (e.g. just before the episode you're on); nil: at its start.
    var startAt: Item.ID?
    @ViewBuilder var card: (Item) -> Card

    @State private var hover = false
    @State private var position: Item.ID?
    @State private var visibleWidth: CGFloat = 0
    @Environment(\.kpMetrics) private var metrics

    private var width: CGFloat { itemWidth ?? metrics.card }
    private var gap: CGFloat { spacing ?? metrics.cardGap }
    private var perPage: Int { max(1, Int((visibleWidth - KP.gutter * 2 + gap) / (width + gap))) }

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.stackGap) {
            if !title.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    // As in the TV app: with a full list behind it, the title itself is the link, with a chevron.
                    if let seeAll {
                        KPSectionLink(title: title, count: count, action: seeAll)
                    } else {
                        KPSectionTitle(title: title, count: count)
                    }
                    Spacer()
                }
                .padding(.horizontal, KP.gutter)
            }

            ScrollView(.horizontal) {
                Group {
                    if eager, items.count <= 60 {
                        HStack(alignment: .top, spacing: gap) { cards }
                    } else {
                        LazyHStack(alignment: .top, spacing: gap) { cards }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, KP.gutter)
                .padding(.vertical, 12) // room for the hover ring and the shadow
            }
            .scrollIndicators(.never)
            .kpReportsScrolling()
            .scrollPosition(id: $position, anchor: .leading)
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
            .padding(.vertical, -12)
            .overlay {
                HStack {
                    arrow(left: true)
                        .opacity(currentIndex > 0 ? 1 : 0)
                    Spacer()
                    arrow(left: false)
                        .opacity(currentIndex + perPage < items.count ? 1 : 0)
                }
                .padding(.horizontal, 6)
                .padding(.bottom, captioned ? metrics.captionHeight + 8 : 0) // centred on the posters, not the names under them
                .opacity(hover && items.count > perPage ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: hover)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { visibleWidth = $0 }
        .kpHover($hover)
        .onAppear {
            if position == nil, let startAt { position = startAt }
        }
    }

    private var cards: some View {
        ForEach(items) { item in
            card(item).id(item.id)
        }
    }

    private var currentIndex: Int {
        position.flatMap { id in items.firstIndex { $0.id == id } } ?? 0
    }

    private func arrow(left: Bool) -> some View {
        KPEdgeArrow(left: left, help: left ? "Назад" : "Дальше") {
            let ids = items.map(\.id)
            let current = currentIndex
            let target = left ? max(0, current - perPage) : min(ids.count - 1, current + perPage)
            withAnimation(.smooth(duration: 0.45)) { position = ids[target] }
        }
    }
}

/// «Все ›»: a quiet text link that brightens under the pointer.
struct KPLinkButton: View {
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(verbatim: title)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
            }
            .font(KP.font(13, .semibold))
            .foregroundStyle(hover ? KP.fg : KP.fg55)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .kpHover($hover)
    }
}
