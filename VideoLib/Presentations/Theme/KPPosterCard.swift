import Defaults
import Dependencies
import SwiftUI

/// A title's poster (2:3) with its name and facts under it. Under the pointer it grows a little and gets the
/// white ring the TV draws around the focused poster. The caller wraps it in a link or a button.
struct KPPosterCard<Poster: View>: View {
    var title: String?
    var subtitle: String?
    /// Top left: the rating («7.8»), as on the site, coloured as on Kinopoisk.
    var rating: String?
    var ratingColor: Color = .black.opacity(0.62)
    /// Top right: what it is («Сериал»), when the row mixes kinds.
    var kind: String?
    /// Bottom of the poster: what's new or where you are («2 сезон 5 серия»).
    var note: String?
    /// 0…1: watched so far, a bar along the bottom.
    var progress: Double?
    /// nil: the size tier's card width.
    var width: CGFloat?
    /// Height over width: 1.5 for a poster, 0.6 for a collection's wide cover.
    var aspect: CGFloat = 1.5
    /// false: it doesn't grow or ring under the pointer (a card dimmed by «Скрыть» or «Не моё», under its note).
    var interactive = true
    /// The title, for the card with what it's about beside the poster; nil: none.
    var movieId: String?
    @ViewBuilder var poster: () -> Poster

    @State private var hover = false
    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        let width = width ?? metrics.card
        VStack(alignment: .leading, spacing: 8) {
            poster()
                .frame(width: width, height: width * aspect)
                .clipShape(RoundedRectangle(cornerRadius: KP.posterRadius, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if let rating {
                        KPBadge(text: rating, color: ratingColor).padding(7)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if let kind {
                        KPBadge(text: kind).padding(7)
                    }
                }
                .overlay(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let note {
                            KPBadge(text: note, color: .black.opacity(0.7))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let progress {
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.3))
                                Capsule().fill(Color.white)
                                    .frame(width: max(6, (width - 16) * min(1, max(0, progress))))
                            }
                            .frame(height: 4)
                        }
                    }
                    .padding(8)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: KP.posterRadius + 4, style: .continuous)
                        .strokeBorder(KP.fg, lineWidth: 3)
                        .padding(-5)
                        .opacity(lifted ? 1 : 0)
                }

            if title != nil || subtitle != nil {
                VStack(alignment: .leading, spacing: 3) {
                    if let title {
                        Text(verbatim: title)
                            .font(KP.font(metrics.cardTitle, .semibold))
                            .foregroundStyle(hover ? KP.fg : KP.fg80)
                            .lineLimit(2)
                    }
                    if let subtitle {
                        Text(verbatim: subtitle)
                            .font(KP.font(metrics.cardSubtitle))
                            .foregroundStyle(KP.fg38)
                            .lineLimit(1)
                    }
                }
                .frame(width: width, height: metrics.captionHeight, alignment: .topLeading) // every row the same height
            }
        }
        .frame(width: width)
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: interactive)
        .contentShape(Rectangle())
        .kpHover($hover, endsOnScroll: true)
        .kpHoverCard(movieId, title: title, isHovered: hover)
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: hover)
        .zIndex(hover ? 1 : 0)
    }

    /// Grown, ringed and shadowed: under the pointer, unless it's a card that stays still.
    private var lifted: Bool {
        hover && interactive
    }
}

/// A row of them, as wide as the page and no wider: those that don't fit are cut off, nothing is pushed aside.
struct KPPosterPlaceholders: View {
    let count: Int
    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        HStack(alignment: .top, spacing: metrics.cardGap) {
            ForEach(0 ..< count, id: \.self) { _ in KPPosterPlaceholder() }
        }
        .padding(.horizontal, KP.gutter)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .clipped()
    }
}

/// A grey poster-sized block while a row or a grid loads.
struct KPPosterPlaceholder: View {
    var width: CGFloat?
    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        let width = width ?? metrics.card
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: KP.posterRadius, style: .continuous)
                .fill(KP.surface)
                .frame(width: width, height: width * 1.5)
            RoundedRectangle(cornerRadius: 4).fill(KP.surface).frame(width: width * 0.7, height: 12)
            RoundedRectangle(cornerRadius: 4).fill(KP.surface).frame(width: width * 0.45, height: 10)
        }
        .phaseAnimator([1.0, 0.55]) { view, opacity in
            view.opacity(opacity)
        } animation: { _ in
            .easeInOut(duration: 0.9)
        }
    }
}
