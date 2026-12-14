import Defaults
import Dependencies
import SwiftUI

/// The banner's height: a set one, or (the home page and a title's page alike, as Apple TV's) a 16:9 picture across the
/// page's width, so the wider the window, the taller the banner; never under `minimum`, so the text always fits.
struct KPHeroHeight: ViewModifier {
    let fixed: CGFloat?
    let minimum: CGFloat

    @Environment(\.kpPageWidth) private var pageWidth

    func body(content: Content) -> some View {
        if let fixed {
            content.frame(height: fixed)
        } else {
            KPWideFrame(minimum: minimum, basis: pageWidth) { content }
        }
    }
}

extension EnvironmentValues {
    /// The page's width: the window's less what the sidebar covers. Unlike the width a page is offered, it's right from
    /// a page's first frame, so a banner sized from it never starts at another height. 0: unknown.
    @Entry var kpPageWidth: CGFloat = 0
    /// Controls drawn over a picture (the banner's buttons): their backing is frosted glass, not a faint tint.
    @Entry var kpOnPicture = false
}

/// Lays its content out at the width offered and 9/16 of the page's width in height.
struct KPWideFrame: Layout {
    let minimum: CGFloat
    /// The width the height is worked out from (the page's); 0: the width offered.
    var basis: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 1000
        return CGSize(width: width, height: LayoutMath.heroHeight(offered: width, page: basis, minimum: minimum))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

/// The big picture at the top of Home and of a title's page, as on the TV: the site's large poster is tall, so
/// it stands sharp at the right, fading into the rest, and a blurred copy of it washes the whole width. The
/// title, facts, description and buttons sit over the dark left side. `art` is drawn twice (the copy and the
/// sharp one): a resizable image.
struct KPHero<Art: View, Actions: View>: View {
    var kicker: String?
    let title: String
    var original: String?
    var facts: [String] = []
    var ratings: [(source: String, value: String)] = []
    var description: String?
    /// 0: the page has its description elsewhere.
    var descriptionLines = 3
    /// Why it's shown («Потому что вы смотрите «Мост»»): a quiet line under the facts.
    var reason: String?
    /// A title's page (its banner is as tall as the home page's; `details` only tells the two apart).
    var details = false
    var height: CGFloat?
    /// The facts and the description are on their way: grey stand-ins in their places, so nothing jumps when they come.
    var isPlaceholder = false
    /// The text settles a little on appearing, as the page fade lifts (a title's page).
    var entrance = false
    /// The name the title's size is chosen by (a page keeps the card's name's size when the full name comes in, so
    /// the font doesn't jump from 52 to 40 mid-page).
    var titleSizeBasis: String?
    /// Over the picture and under the shades: the banner's trailer.
    var video: AnyView? = nil
    @ViewBuilder var art: () -> Art
    @ViewBuilder var actions: () -> Actions

    @State private var settled = false
    @State private var entered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.kpMetrics) private var metrics

    private var shown: Bool { !entrance || entered }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            GeometryReader { proxy in
                let w = proxy.size.width
                let h = proxy.size.height
                let sharpWidth = min(w * 0.62, h * 0.95)
                ZStack(alignment: .trailing) {
                    // The wash is blurred at an eighth of its size and scaled up: the same look (it's a 60 pt blur) for a
                    // sixty-fourth of the pixels, drawn once into a bitmap (drawingGroup) beside the Ken Burns zoom.
                    art()
                        .scaledToFill()
                        .frame(width: w / 8, height: h / 8)
                        .clipped()
                        .blur(radius: 60 / 8, opaque: true)
                        .saturation(1.25)
                        .drawingGroup()
                        .scaleEffect(8)
                        .frame(width: w, height: h)
                        .opacity(0.6)
                        // The glow lives near the picture; under the text it fades to the background's black, so a dark
                        // poster doesn't leave a muddy tint there.
                        .mask {
                            LinearGradient(stops: KP.easedStops(.black, from: 0.15, to: 1, start: 0.1, end: 0.75), startPoint: .leading, endPoint: .trailing)
                        }

                    art()
                        .scaledToFill()
                        .frame(width: sharpWidth, height: h, alignment: .top)
                        .scaleEffect(settled || reduceMotion ? 1 : 1.07, anchor: .center)
                        .clipped()
                        .mask {
                            // Eased, not linear: a straight ramp shows as an edge where the picture starts.
                            LinearGradient(stops: KP.easedStops(.black, from: 0, to: 1, start: 0, end: 0.62), startPoint: .leading, endPoint: .trailing)
                        }

                    if let video {
                        video
                            .frame(width: w, height: h)
                            .clipped()
                    }
                }
                .frame(width: w, height: h)
                .overlay {
                    // The left side darkens into the background behind the text, holding dark under the text column
                    // and easing out over the picture.
                    LinearGradient(stops: [.init(color: KP.bg.opacity(0.94), location: 0)] + KP.easedStops(KP.bg, from: 0.9, to: 0, start: 0.2, end: 0.72), startPoint: .leading, endPoint: .trailing)
                }
                .overlay {
                    // Only the top softens (under the window's bar); the bottom ends on a clear edge, as on Apple TV.
                    LinearGradient(
                        stops: KP.easedStops(KP.bg, from: 0.55, to: 0, start: 0, end: 0.24),
                        startPoint: .top, endPoint: .bottom
                    )
                }
                .overlay {
                    // A breath of grain: dark gradients on an 8-bit screen otherwise step in visible bands.
                    KPDither()
                }
            }

            VStack(alignment: .leading, spacing: metrics.heroSpacing) {
                if let kicker {
                    Text(verbatim: kicker.uppercased())
                        .font(KP.font(metrics.kicker, .bold))
                        .tracking(1.6)
                        .foregroundStyle(KP.sun)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: title)
                        .font(KP.font((titleSizeBasis ?? title).count > 28 ? metrics.displayLong : metrics.display, .heavy))
                        .tracking(metrics.compact ? -0.6 : -0.8)
                        .foregroundStyle(KP.fg)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .shadow(color: KP.bg.opacity(0.4), radius: 20)
                    if isPlaceholder || original?.isEmpty == false {
                        ZStack(alignment: .leading) {
                            if isPlaceholder {
                                KPSkeleton(width: 170, height: 14)
                                    .padding(.vertical, 3.5)
                                    .transition(.opacity)
                            } else if let original {
                                Text(verbatim: original)
                                    .font(KP.font(metrics.original, .medium))
                                    .foregroundStyle(KP.fg55)
                                    .lineLimit(1)
                                    .transition(.opacity)
                            }
                        }
                    }
                }
                // Each late slot is a ZStack: the stand-in and the real line overlap while they cross-fade, instead
                // of stacking up for a moment and pushing the title.
                if isPlaceholder || !facts.isEmpty || !ratings.isEmpty {
                    ZStack(alignment: .leading) {
                        if isPlaceholder {
                            HStack(spacing: 10) {
                                KPSkeleton(width: 72, height: 24, radius: 6)
                                KPSkeleton(width: 62, height: 24, radius: 6)
                                KPSkeleton(width: 280, height: 13)
                            }
                            .transition(.opacity)
                        } else {
                            HStack(spacing: 10) {
                                ForEach(Array(ratings.enumerated()), id: \.offset) { _, rating in
                                    KPRatingChip(source: rating.source, value: rating.value)
                                }
                                if !facts.isEmpty {
                                    Text(verbatim: facts.joined(separator: "  ·  "))
                                        .font(KP.font(metrics.facts, .medium))
                                        .foregroundStyle(KP.fg70)
                                        .lineLimit(1)
                                }
                            }
                            .transition(.opacity)
                        }
                    }
                }
                if let reason, !reason.isEmpty, !isPlaceholder {
                    KPReasonLine(text: reason, truncates: false)
                        .transition(.opacity)
                }
                if isPlaceholder ? descriptionLines > 0 : description?.isEmpty == false {
                    ZStack(alignment: .topLeading) {
                        if isPlaceholder {
                            // As many bars as the description's lines, on its line pitch (the font's line is ~1.21 of its size,
                            // plus the line spacing): a long description, the usual case, then takes exactly their place.
                            let line = metrics.body * 1.21
                            VStack(alignment: .leading, spacing: line + 3 - 11) {
                                ForEach(0 ..< descriptionLines, id: \.self) { index in
                                    KPSkeleton(width: index == descriptionLines - 1 ? 300 : [560, 540, 550, 520][index % 4] * (metrics.compact ? 0.9 : 1), height: 11)
                                }
                            }
                            .padding(.vertical, (line - 11) / 2)
                            .transition(.opacity)
                        } else if let description {
                            Text(verbatim: description)
                                .font(KP.font(metrics.body))
                                .lineSpacing(3)
                                .foregroundStyle(KP.fg70)
                                .lineLimit(descriptionLines)
                                .frame(maxWidth: metrics.compact ? 540 : 600, alignment: .leading)
                                .transition(.opacity)
                        }
                    }
                }
                // At its own width: the text column's 700 pt mustn't wrap a long «Смотреть · 1 сезон, 1 серия».
                HStack(spacing: 12) {
                    actions()
                }
                // Over the picture: the buttons get a frosted backing so they read on any frame.
                .environment(\.kpOnPicture, true)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.top, 6)
            }
            .frame(maxWidth: metrics.heroColumn, alignment: .leading)
            .padding(.horizontal, KP.gutter)
            .padding(.bottom, metrics.heroBottom)
            .offset(y: shown || reduceMotion ? 0 : 12)
        }
        .modifier(KPHeroHeight(fixed: height, minimum: metrics.heroMin))
        .frame(maxWidth: .infinity)
        // On the theme's own background: white in light mode, dark in dark.
        .background(KP.bg)
        .clipped()
        .onAppear {
            withAnimation(.easeOut(duration: 2.4)) { settled = true }
            if entrance, !entered {
                withAnimation(.smooth(duration: 0.6)) { entered = true }
            }
        }
    }
}

/// Why a title is shown, as an editorial line: a short bar in the sun's colour, then the reason in plain white. No
/// capsule, no glow: it reads as part of the page, the way a «№ 1 сегодня» line does.
struct KPReasonLine: View {
    let text: String
    /// Cut a long reason with «…» at the edge of the space given (a sheet), rather than letting it run on (the banner,
    /// where it goes over the picture).
    var truncates = true

    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(KP.sun)
                .frame(width: 2.5, height: metrics.facts + 2)
            Text(verbatim: text)
                .font(KP.font(metrics.facts, .semibold))
                .foregroundStyle(KP.fg.opacity(0.88))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .fixedSize(horizontal: !truncates, vertical: true)
    }
}

/// Fine grain over a gradient, too faint to see as texture: it breaks the 8-bit steps a dark gradient otherwise shows.
struct KPDither: View {
    var body: some View {
        if let image = KP.ditherImage {
            Image(decorative: image, scale: 2)
                .resizable(resizingMode: .tile)
                .opacity(0.05)
                .blendMode(.overlay)
                .allowsHitTesting(false)
        }
    }
}

extension KP {
    /// Gradient stops from one opacity of a colour to another, eased (smoothstep) between two locations: the ramp has no
    /// corners for the eye to catch, unlike a two-stop linear one.
    static func easedStops(_ color: Color, from: Double, to: Double, start: Double, end: Double, steps: Int = 12) -> [Gradient.Stop] {
        (0...steps).map { step in
            let t = Double(step) / Double(steps)
            let eased = t * t * (3 - 2 * t)
            return .init(color: color.opacity(from + (to - from) * eased), location: start + (end - start) * t)
        }
    }

    /// 128×128 of grey noise (fixed seed), made once.
    @MainActor static let ditherImage: CGImage? = {
        let size = 128
        var state: UInt32 = 0x9E37_79B9
        var pixels = [UInt8](repeating: 0, count: size * size)
        for index in pixels.indices {
            state = state &* 1_664_525 &+ 1_013_904_223
            pixels[index] = UInt8(truncatingIfNeeded: state >> 24)
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: size,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }()
}
