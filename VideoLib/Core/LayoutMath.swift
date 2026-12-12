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

    /// A view's frame in its window (SwiftUI's global space: from the content's top-left, y down) on the screen
    /// (y up), cut to what's inside the window's content. nil: nothing of it is inside.
    static func screenRect(_ rect: CGRect, content: CGRect) -> CGRect? {
        guard !rect.isEmpty else { return nil }
        let visible = rect.intersection(CGRect(origin: .zero, size: content.size))
        guard !visible.isEmpty else { return nil }
        return CGRect(x: content.minX + visible.minX, y: content.maxY - visible.maxY, width: visible.width, height: visible.height)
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
