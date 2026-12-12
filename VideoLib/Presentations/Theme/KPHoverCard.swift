import Defaults
import Dependencies
import SwiftUI

extension Defaults.Keys {
    static let hoverCards = Key<Bool>("hover_cards", default: true)
}

/// КиноЗал: the card beside a poster the pointer rests on: what the title is about, its ratings, the cast, without
/// opening its page. One object for the window; the window draws it over everything (a row would cut it off).
@MainActor @Observable
final class KPHoverCard {
    enum Content: Equatable {
        case loading
        case info(QuickInfo)
        /// Why there's nothing to tell.
        case none(String)
    }

    struct Shown: Equatable {
        let id: String
        /// The poster's own caption, there before the site answers.
        let title: String
        var content: Content
        /// The poster's card in the window.
        let frame: CGRect
    }

    private(set) var shown: Shown?

    /// The title the pointer is on, and where.
    @ObservationIgnored private var target: (id: String, frame: CGRect)?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Asked already: a pointer that leaves and comes back doesn't ask twice.
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private let cache = QuickInfoCache.shared
    @ObservationIgnored @Dependency(\.getQuickInfoUseCase) private var getQuickInfoUseCase

    /// The pointer has to stay on the poster this long: then the card comes and the site is asked, not before.
    private static let rest: Duration = .seconds(1)

    func pointerRests(on movieId: String, title: String, frame: CGRect) {
        guard Defaults[.hoverCards], let id = movieId.id, target?.id != id || target?.frame != frame else { return }
        target = (id, frame)
        task?.cancel()
        // Straight from one poster to the next: the last one's card doesn't wait for this one's.
        if shown != nil, shown?.id != id { shown = nil }
        task = Task {
            try? await Task.sleep(for: Self.rest)
            guard !Task.isCancelled else { return }
            let known = cache[id]
            shown = Shown(id: id, title: title, content: known.map(Self.content) ?? .loading, frame: frame)
            if known == nil { load(id) }
        }
    }

    /// Goes on when the pointer leaves: the answer is kept for the next time.
    private func load(_ id: String) {
        guard asked.insert(id).inserted else { return }
        Task {
            let info = try? await getQuickInfoUseCase(id: id)
            asked.remove(id)
            if let info { cache.save(info, for: id) }
            if shown?.id == id { shown?.content = info.map(Self.content) ?? .none("Не удалось загрузить описание") }
        }
    }

    private static func content(_ info: QuickInfo) -> Content {
        info.isEmpty ? .none("Описания пока нет") : .info(info)
    }

    func pointerLeft(_ movieId: String) {
        guard target?.id == movieId.id else { return }
        hide()
    }

    func hide() {
        task?.cancel()
        target = nil
        if shown != nil { shown = nil }
    }
}

extension EnvironmentValues {
    @Entry var kpHoverCard: KPHoverCard? = nil
}

extension View {
    /// Shows the title's card while the pointer rests here; nil: none (a collection's cover).
    func kpHoverCard(_ movieId: String?, title: String?, isHovered: Bool) -> some View {
        modifier(KPHoverCardSource(movieId: movieId, title: title ?? "", isHovered: isHovered))
    }

    /// Draws the window's hover card over this view.
    func kpHoverCardLayer(_ card: KPHoverCard) -> some View {
        overlay { KPHoverCardLayer(card: card) }
    }
}

private struct KPHoverCardSource: ViewModifier {
    let movieId: String?
    let title: String
    let isHovered: Bool

    @Environment(\.kpHoverCard) private var card

    func body(content: Content) -> some View {
        content
            .background {
                // Measured only under the pointer: hundreds of cards don't follow their places while scrolling.
                if isHovered, let movieId, let card {
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { card.pointerRests(on: movieId, title: title, frame: proxy.frame(in: .global)) }
                    }
                }
            }
            // At once, not when the poster has finished shrinking back (the measuring view above goes only then).
            .onChange(of: isHovered) { _, isHovered in
                if !isHovered, let movieId { card?.pointerLeft(movieId) }
            }
            .onDisappear {
                if isHovered, let movieId { card?.pointerLeft(movieId) }
            }
    }
}

private struct KPHoverCardLayer: View {
    let card: KPHoverCard

    @State private var size: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let width: CGFloat = 330

    var body: some View {
        GeometryReader { proxy in
            if let shown = card.shown {
                let window = proxy.frame(in: .global)
                let place = LayoutMath.hoverCardOrigin(
                    card: CGSize(width: Self.width, height: size.height),
                    beside: shown.frame.offsetBy(dx: -window.minX, dy: -window.minY),
                    in: window.size
                )
                KPHoverCardContent(title: shown.title, content: shown.content)
                    .frame(width: Self.width, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                    .offset(x: place.x, y: place.y)
                    // Not before its height is known: it would jump.
                    .opacity(size.height > 0 ? 1 : 0)
                    .id(shown.id)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .animation(.easeOut(duration: 0.16), value: card.shown)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct KPHoverCardContent: View {
    let title: String
    let content: KPHoverCard.Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: heading)
                .font(KP.font(16, .bold))
                .foregroundStyle(KP.fg)
                .lineLimit(2)

            switch content {
            case .loading: placeholder
            case let .info(info): details(info)
            case let .none(message):
                Text(verbatim: message)
                    .font(KP.font(12.5))
                    .foregroundStyle(KP.fg55)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The shape's shadow, not the text's: it isn't worked out again with the content.
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(KP.surface).shadow(color: .black.opacity(0.28), radius: 22, y: 8))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(KP.line))
    }

    private var heading: String {
        if case let .info(info) = content, !info.title.isEmpty { return info.title }
        return title
    }

    /// The shape of what's coming: the ratings, the description, the people.
    private var placeholder: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                KPSkeleton(width: 58, height: 20, radius: 6)
                KPSkeleton(width: 58, height: 20, radius: 6)
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach([290, 280, 296, 270, 288, 284, 170] as [CGFloat], id: \.self) { KPSkeleton(width: $0, height: 9) }
            }
            ForEach([210, 180, 260] as [CGFloat], id: \.self) { KPSkeleton(width: $0, height: 10) }
        }
    }

    @ViewBuilder
    private func details(_ info: QuickInfo) -> some View {
        let ratings: [(String, Float)] = [("IMDb", info.imdb), ("КП", info.kinopoisk), ("Сайт", info.rating)].compactMap { name, value in value.map { (name, $0) } }
        if !ratings.isEmpty {
            HStack(spacing: 6) {
                ForEach(ratings, id: \.0) { name, value in
                    KPBadge(text: "\(name) \(KP.ratingText(value))", color: KP.ratingColor(value))
                }
            }
        }

        if !info.description.isEmpty {
            Text(verbatim: info.description)
                .font(KP.font(12.5))
                .foregroundStyle(KP.fg80)
                .lineLimit(7)
        }

        ForEach(info.rows, id: \.self) { row in
            (Text(verbatim: "\(row.label)  ").foregroundStyle(KP.fg38) + Text(verbatim: row.values.prefix(6).joined(separator: ", ")).foregroundStyle(KP.fg80))
                .font(KP.font(12))
                .lineLimit(2)
        }
    }
}
