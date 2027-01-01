import CoreText
import SwiftUI

import AppKit

/// КиноЗал's look, after the Apple TV app: the system font, the system accent for the main action, light or dark with
/// the system. The palette is Kinopoisk's (kinopoisk.ru/special/branding): orange #FF5500 for what matters, white and
/// black for the rest, black behind everything in the dark. The colours below follow the appearance they're drawn in
/// (a banner forces dark over its picture).
enum KP {
    /// A colour that is `light` in a light appearance and `dark` in a dark one.
    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua, .accessibilityHighContrastVibrantDark]) != nil ? dark : light
        })
    }

    private static func gray(_ white: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(white: white, alpha: alpha)
    }

    static let bg = adaptive(light: .white, dark: gray(0))
    static let fg = adaptive(light: gray(0), dark: gray(1))
    static let fg80 = fg.opacity(0.8)
    static let fg70 = fg.opacity(0.7)
    /// The two quiet greys, for captions and notes: at least 4.5:1 on `bg` and `surface`, in both appearances (their
    /// numbers were the opacity before that).
    static let fg55 = adaptive(light: gray(0, 0.68), dark: gray(1, 0.6))
    static let fg38 = adaptive(light: gray(0, 0.61), dark: gray(1, 0.48))
    /// Text on a `fg` fill (a chosen pill): the other end of the scale.
    static let ink = adaptive(light: .white, dark: gray(0))
    static let surface = adaptive(light: gray(0.955), dark: gray(0.1))
    static let surfaceHigh = adaptive(light: gray(0.91), dark: gray(0.15))
    static let line = adaptive(light: gray(0, 0.09), dark: gray(1, 0.08))
    static let chip = adaptive(light: gray(0, 0.06), dark: gray(1, 0.1))
    static let chipStrong = adaptive(light: gray(0, 0.12), dark: gray(1, 0.2))
    /// The sidebar's backdrop.
    static let sidebar = adaptive(light: gray(0.965), dark: gray(0.07))
    static let good = Color(nsColor: .systemGreen)
    static let bad = Color(nsColor: .systemRed)
    /// The system accent: the main action, the progress bars, what's chosen.
    static let accent = Color.accentColor
    /// Text and icons on an `accent` fill: dark where white wouldn't read (a yellow or green set in System Settings),
    /// white on the rest, the app's own orange too.
    static let onAccent = Color(nsColor: NSColor(name: nil) { appearance in
        guard let accent = accentParts(in: appearance) else { return .white }
        return contrastWithWhite(accent) < 3 ? gray(0) : .white
    })
    /// The chosen row of a sidebar, under white semibold text and icons, as in Apple's apps: the accent, deepened if
    /// they wouldn't read on it (Apple asks at least 3:1 for bold text).
    static let selection = Color(nsColor: NSColor(name: nil) { appearance in
        guard var parts = accentParts(in: appearance) else { return .controlAccentColor }
        while contrastWithWhite(parts) < 3 {
            // The power takes more from the weaker parts: yellow goes to amber, not to brown.
            parts = parts.map { 0.99 * pow($0, 1.06) }
        }
        return NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: 1)
    })
    /// The same row while its window isn't the active one: the system's grey, under the usual text.
    static let selectionInactive = Color(nsColor: .unemphasizedSelectedContentBackgroundColor)

    /// The accent's red, green and blue, 0 to 1.
    private static func accentParts(in appearance: NSAppearance) -> [CGFloat]? {
        var accent: NSColor?
        appearance.performAsCurrentDrawingAppearance { accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) }
        return accent.map { [$0.redComponent, $0.greenComponent, $0.blueComponent].map { min(max($0, 0), 1) } }
    }

    /// The contrast of white with a colour, as WCAG counts it: 1 to 21.
    private static func contrastWithWhite(_ parts: [CGFloat]) -> CGFloat {
        let linear = parts.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 1.05 / (0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2] + 0.05)
    }

    /// The app's orange, #FF5500, whatever accent is set in System Settings: the marks and icons. The app's own accent
    /// (AccentColor in the assets) is the same.
    static let sun = Color(red: 1, green: 85 / 255, blue: 0)
    /// Kinopoisk's «living colour», #FF5500 to #BBFF00, orange for the first half as in their logo: only for what moves.
    static let living = LinearGradient(
        stops: [.init(color: sun, location: 0.5), .init(color: Color(red: 187 / 255, green: 1, blue: 0), location: 1)],
        startPoint: .leading,
        endPoint: .trailing
    )
    /// «Зал» in the app's own name.
    static let sunGradient = LinearGradient(
        colors: [Color(red: 1, green: 0.42, blue: 0), Color(red: 1, green: 0.8, blue: 0.12)],
        startPoint: .leading,
        endPoint: .trailing
    )

    /// Space between the window's edges and the content.
    static let gutter: CGFloat = 48
    static let topBarHeight: CGFloat = 52
    static let posterRadius: CGFloat = 8
    /// The pixel size a card's picture is decoded at (a 168-pt card at 2×, 2:3), whatever the card's width in the
    /// current size tier: a title's page asks for the same size to show the card's picture at once, from memory.
    static let cardWidth: CGFloat = 168
    static func cardPosterPixels() -> CGSize { CGSize(width: cardWidth * 2, height: cardWidth * 3) }

    /// The system font (SF Pro) at a given weight; the heaviest weights come down to bold, as in Apple's apps.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let weight: Font.Weight = (weight == .heavy || weight == .black) ? .bold : weight
        return .system(size: size, weight: weight)
    }
}

// MARK: - Buttons

/// The main action: a capsule in the system accent («Смотреть»). Its height is the size tier's control height;
/// `size` 13 or less asks for the small capsule.
struct KPPrimaryButtonStyle: ButtonStyle {
    var size: CGFloat = 15

    @Environment(\.kpMetrics) private var metrics

    func makeBody(configuration: Configuration) -> some View {
        let small = size <= 13
        return KPHoverable { hover in
            configuration.label
                .font(KP.font(small ? 12.5 : metrics.controlFont, .semibold))
                .foregroundStyle(KP.onAccent)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false) // the capsule grows with its label, never truncates it
                .padding(.horizontal, small ? 12 : metrics.controlPadding)
                .frame(height: small ? metrics.controlSmall : metrics.control)
                .background(Capsule().fill(KP.accent.opacity(hover ? 0.88 : 1)))
                .scaleEffect(configuration.isPressed ? 0.96 : hover ? 1.03 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.62), value: hover)
                .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
        }
    }
}

/// A sheet's action, a fixed-width capsule: the main one in the accent, the rest a chip; faded while it can't be used.
struct KPSheetButtonStyle: ButtonStyle {
    var primary = false
    var enabled = true
    var width: CGFloat = 240

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let on = enabled && isEnabled
        return KPHoverable { hover in
            configuration.label
                .font(KP.font(14, .semibold))
                .foregroundStyle(primary ? KP.onAccent : KP.fg)
                .lineLimit(1)
                .frame(width: width, height: 34)
                .background(Capsule().fill(primary ? KP.accent.opacity(hover && on ? 0.88 : 1) : (hover && on ? KP.chipStrong : KP.chip)))
                .contentShape(Capsule())
                .opacity(on ? 1 : 0.38)
                .scaleEffect(configuration.isPressed && on ? 0.97 : 1)
                .animation(.easeOut(duration: 0.15), value: hover)
                .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
                .animation(.easeInOut(duration: 0.2), value: on)
        }
    }
}

extension View {
    /// A text field's well in a sheet.
    func kpField() -> some View {
        background(KP.chip.opacity(0.55), in: .rect(cornerRadius: 12, style: .continuous))
            .overlay(KP.line, in: .rect(cornerRadius: 12, style: .continuous).stroke(lineWidth: 1))
    }
}

/// Everything else next to it: a translucent capsule («Подробнее», «В закладки»); `size` 13 or less is the small one.
struct KPSecondaryButtonStyle: ButtonStyle {
    var size: CGFloat = 15

    @Environment(\.kpMetrics) private var metrics
    @Environment(\.kpOnPicture) private var onPicture

    func makeBody(configuration: Configuration) -> some View {
        let small = size <= 13
        return KPHoverable { hover in
            configuration.label
                .font(KP.font(small ? 12.5 : metrics.controlFont, .semibold))
                .foregroundStyle(KP.fg)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, small ? 12 : metrics.controlPadding)
                .frame(height: small ? metrics.controlSmall : metrics.control)
                .background {
                    if onPicture { Capsule().fill(.regularMaterial) }
                    Capsule().fill(hover ? KP.chipStrong : KP.chip)
                }
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.96 : hover ? 1.03 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.62), value: hover)
                .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
        }
    }
}

/// A round icon button (the row arrows, the player's controls).
struct KPIconButtonStyle: ButtonStyle {
    /// nil: the size tier's control height (next to capsules); a fixed value for the top bar, rows and sheets.
    var diameter: CGFloat? = nil
    var filled = true

    @Environment(\.kpMetrics) private var metrics
    @Environment(\.kpOnPicture) private var onPicture

    func makeBody(configuration: Configuration) -> some View {
        let diameter = diameter ?? metrics.control
        return KPHoverable { hover in
            configuration.label
                .font(.system(size: diameter * 0.4, weight: .semibold))
                .foregroundStyle(hover ? KP.fg : KP.fg80)
                .frame(width: diameter, height: diameter)
                .background {
                    if onPicture && filled { Circle().fill(.regularMaterial) }
                    Circle().fill(filled ? (hover ? KP.chipStrong : KP.chip) : (hover ? KP.chip : .clear))
                }
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed ? 0.9 : hover && filled ? 1.06 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.62), value: hover)
                .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
        }
    }
}

/// A choice in a row of choices (voice-over, season, episode, quality): the chosen one is white.
struct KPPill: View {
    let title: String
    /// A quieter second part after the title (a voice-over's popularity «42%», «с рекламой»).
    var detail: String? = nil
    var selected = false
    var dimmed = false
    var progress: Double? = nil
    let action: () -> Void

    @State private var hover = false
    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(verbatim: title)
                    .font(KP.font(metrics.pillFont, selected ? .semibold : .medium))
                if let detail, !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(KP.font(metrics.pillFont - 1.5, .medium).monospacedDigit())
                        .opacity(0.55)
                }
            }
                .lineLimit(1)
                .foregroundStyle(selected ? KP.ink : dimmed ? KP.fg38 : KP.fg)
                .padding(.horizontal, metrics.pillPaddingH)
                .padding(.vertical, metrics.pillPaddingV)
                .background {
                    Capsule().fill(selected ? KP.fg : hover ? KP.chipStrong : KP.chip)
                }
                .overlay(alignment: .bottom) {
                    if let progress, progress > 0, !selected {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(KP.accent)
                                .frame(width: max(4, proxy.size.width * min(1, progress)), height: 3)
                        }
                        .frame(height: 3)
                        .padding(.horizontal, 12)
                        .offset(y: -3)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .kpHover($hover)
        .animation(.snappy(duration: 0.15), value: hover)
    }
}

/// Hover state for button styles (a ButtonStyle can't hold @State itself).
struct KPHoverable<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content
    @State private var hover = false

    var body: some View {
        content(hover).kpHover($hover)
    }
}

/// What a button without a name does, under it as soon as the pointer is there (the system's tooltip keeps one waiting).
/// What's below on the page has to be drawn before it (zIndex).
private struct KPHint: ViewModifier {
    let text: String

    @State private var hover = false

    func body(content: Content) -> some View {
        content
            .onHover { hover = $0 }
            .overlay(alignment: .bottom) {
                if hover {
                    Text(verbatim: text)
                        .font(KP.font(12.5, .semibold))
                        .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: .textColor)))
                        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
                        .fixedSize()
                        // 8 points under the button, and moved left where the page's right edge would cut it.
                        .visualEffect { hint, proxy in
                            let edge = proxy.bounds(of: .scrollView)?.maxX ?? .infinity
                            return hint.offset(x: min(0, edge - 12 - proxy.size.width), y: proxy.size.height + 8)
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.12), value: hover)
            // The button's menu or list opens in the same place.
            .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in hover = false }
            .onReceive(NotificationCenter.default.publisher(for: NSPopover.willShowNotification)) { _ in hover = false }
            .accessibilityHint(Text(verbatim: text))
    }
}

extension View {
    /// A name that shows at once under the pointer, for a button that is only an icon.
    func kpHint(_ text: String) -> some View { modifier(KPHint(text: text)) }
}

// MARK: - Small pieces

/// A small rounded label over a poster or in a line of facts («IMDb 7.8», «16+», «Сериал»).
struct KPBadge: View {
    let text: String
    var color: Color = .black.opacity(0.62)
    var foreground: Color = .white

    var body: some View {
        Text(verbatim: text)
            .font(KP.font(11, .semibold))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color))
    }
}

/// A rating in the facts line: the source's name dim, the number bright.
struct KPRatingChip: View {
    let source: String
    let value: String

    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        HStack(spacing: 5) {
            Text(verbatim: source).foregroundStyle(KP.fg55)
            Text(verbatim: value).foregroundStyle(KP.fg)
        }
        .font(KP.font(metrics.facts - 0.5, .semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(KP.chip))
    }
}

/// «Кино» white, «Зал» in the sun's gradient, the app's mark before them.
struct KPLogo: View {
    var height: CGFloat = 26
    var mark: Image?

    var body: some View {
        HStack(spacing: height * 0.28) {
            if let mark {
                mark
                    .resizable()
                    .interpolation(.high)
                    .frame(width: height * 1.35, height: height * 1.35)
                    .padding(-height * 0.12)
            }
            HStack(spacing: 0) {
                Text(verbatim: "Кино").foregroundStyle(KP.fg)
                Text(verbatim: "Зал").foregroundStyle(KP.sunGradient)
            }
            .font(KP.font(height * 0.86, .heavy))
            .tracking(-height * 0.02)
        }
    }
}

/// The section heading over a row or a grid.
struct KPSectionTitle: View {
    let title: String
    var count: Int? = nil

    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: title)
                .font(KP.font(metrics.section, .bold))
                .foregroundStyle(KP.fg)
            if let count {
                Text(verbatim: "\(count)")
                    .font(KP.font(metrics.sectionCount, .medium))
                    .foregroundStyle(KP.fg38)
            }
        }
    }
}

/// A section title that opens the full list: «Далее ›». The chevron brightens under the pointer.
struct KPSectionLink: View {
    let title: String
    var count: Int? = nil
    let action: () -> Void

    @Environment(\.kpMetrics) private var metrics
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                KPSectionTitle(title: title, count: count)
                KPTitleChevron(hover: hover)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .kpHover($hover)
        .animation(.easeOut(duration: 0.15), value: hover)
        .accessibilityLabel(Text(verbatim: "\(title), все"))
    }
}

/// Apple TV's arrow at a row's or a banner's edge: a tall, thin chevron on a narrow glass pill (`backed`: the pill is
/// always there, as on rows; otherwise only under the pointer, as on the banner).
struct KPEdgeArrow: View {
    let left: Bool
    let help: String
    var backed = true
    /// The chevron's colour where there's no pill under it (over a picture: white).
    var tint: Color = KP.fg
    let action: () -> Void

    @State private var hover = false

    var body: some View {
        let pill = backed || hover
        Button(action: action) {
            Image(systemName: left ? "chevron.left" : "chevron.right")
                .font(.system(size: 26, weight: .light))
                .scaleEffect(x: 0.7, y: 1.1)
                .foregroundStyle(pill ? KP.fg80 : tint)
                .shadow(color: pill || tint != .white ? .clear : .black.opacity(0.35), radius: 4)
                .frame(width: 30, height: 56)
                .background {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(.regularMaterial)
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(KP.fg.opacity(hover ? 0.08 : 0)))
                        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                        .opacity(pill ? 1 : 0)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .kpHover($hover)
        .animation(.easeOut(duration: 0.15), value: hover)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// The chevron after a section title («Далее ›», «Сезон 2 ›»), as Apple TV's: as tall as the title, grey, darker under
/// the pointer.
struct KPTitleChevron: View {
    let hover: Bool
    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        Image(systemName: "chevron.right")
            .font(KP.font(metrics.section * 0.9, .semibold))
            .foregroundStyle(hover ? KP.fg : KP.fg55)
            .offset(x: hover ? 2 : 0)
    }
}

/// A section title that opens a menu of choices, in «Далее ›»'s look: «Сезон 2 ›» with the seasons, as on Apple TV.
struct KPSectionMenu<Items: View>: View {
    let title: String
    @ViewBuilder var items: () -> Items

    @Environment(\.kpMetrics) private var metrics
    @State private var hover = false

    var body: some View {
        Menu {
            items()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                KPSectionTitle(title: title)
                KPTitleChevron(hover: hover)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .kpHover($hover)
        .animation(.easeOut(duration: 0.15), value: hover)
    }
}

/// A small select beside a title: «2 сезон ⌃⌄».
struct KPSelect<Items: View>: View {
    let title: String
    @ViewBuilder var items: () -> Items

    var body: some View {
        Menu {
            items()
        } label: {
            HStack(spacing: 10) {
                Text(verbatim: title)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(KP.fg55)
            }
        }
        .menuStyle(.button)
        .buttonStyle(KPSecondaryButtonStyle(size: 13))
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// «Сезон 2 ›» over a series' episodes (its page, the player's panel), as on Apple TV: the title opens the other
/// seasons, the one shown ticked; a single season is just its title.
struct KPSeasonMenu: View {
    let seasons: [MovieSeason]
    let current: MovieSeason
    let select: (MovieSeason) -> Void

    var body: some View {
        let title = LayoutMath.seasonTitle(current.name)
        if seasons.count > 1 {
            KPSectionMenu(title: title) {
                ForEach(seasons) { season in
                    Button {
                        if season != current { select(season) }
                    } label: {
                        if season == current {
                            Label(LayoutMath.seasonTitle(season.name), systemImage: "checkmark")
                        } else {
                            Text(verbatim: LayoutMath.seasonTitle(season.name))
                        }
                    }
                }
            }
        } else {
            KPSectionTitle(title: title)
        }
    }
}

extension View {
    /// The app's background behind a screen.
    func kpScreenBackground() -> some View {
        background(KP.bg.ignoresSafeArea())
    }

    /// A screen under the top bar: no system toolbar or back button (they live in the top bar and in the screen's
    /// own header), the app's background.
    func kpScreenChrome() -> some View {
        // Not .toolbar(.hidden, for: .windowToolbar): that takes the window's close/minimise buttons with it.
        toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .navigationBarBackButtonHidden()
            .background(KP.bg)
    }
}

