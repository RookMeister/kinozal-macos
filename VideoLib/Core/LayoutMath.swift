import CoreGraphics
import Foundation

/// The arithmetic behind a few layouts, kept free of SwiftUI and AppKit so `scripts/tests` can check it on its own.
enum LayoutMath {
    /// A banner's height: 9/16 of the page's width (the width offered when the page's isn't known), never under
    /// `minimum`, so the text over it always fits.
    static func heroHeight(offered: CGFloat, page: CGFloat, minimum: CGFloat) -> CGFloat {
        let base = page > 0 ? page : offered
        return Swift.max(minimum, (base * 9 / 16).rounded())
    }

    /// A season's title over its episodes: «Сезон 2» for a numbered one, the site's own name otherwise («Спецвыпуски»).
    static func seasonTitle(_ name: String) -> String {
        let name = name.trimmingCharacters(in: .whitespaces)
        return name.first?.isNumber == true ? "Сезон \(name)" : name
    }

    /// The poster's width on a title's page: a bit over a quarter of the page, so the text beside it always has room.
    /// `page` 0: not known yet.
    static func titlePoster(page: CGFloat, most: CGFloat) -> CGFloat {
        page > 0 ? Swift.min(most, (page * 0.26).rounded()) : most
    }

    /// Where a saved window frame goes back: as it was when it's still on one of the screens; otherwise centred on the
    /// main screen, no bigger than it. nil: smaller than the window may be.
    static func restoredFrame(_ saved: CGRect, minSize: CGSize, screens: [CGRect], main: CGRect?) -> CGRect? {
        guard saved.width >= minSize.width, saved.height >= minSize.height else { return nil }
        guard !screens.contains(where: { $0.intersects(saved) }), let main else { return saved }
        let size = CGSize(width: Swift.min(saved.width, main.width), height: Swift.min(saved.height, main.height))
        return CGRect(x: main.midX - size.width / 2, y: main.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// Where the card about a title goes: right of its poster, left when there's no room, its top on the poster's, all
    /// of it inside the window.
    static func hoverCardOrigin(card: CGSize, beside poster: CGRect, in window: CGSize, gap: CGFloat = 14, margin: CGFloat = 12) -> CGPoint {
        let right = poster.maxX + gap
        let x = right + card.width + margin <= window.width ? right : poster.minX - gap - card.width
        return CGPoint(
            x: min(max(margin, x), max(margin, window.width - card.width - margin)),
            y: min(max(margin, poster.minY), max(margin, window.height - card.height - margin))
        )
    }
}
