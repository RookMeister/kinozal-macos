import AppKit
import SwiftUI

/// Whether a list is being scrolled. Content moving under a still pointer would otherwise light up every card it
/// passes (a ring, a shadow, a spring each); cards ignore the pointer coming in while this is on. One object for the
/// window, so its identity never changes and reading it in a closure invalidates nothing.
@MainActor @Observable
final class KPScrollState {
    private(set) var isScrolling = false

    /// What moves now: a row inside a page reports too, and its stop isn't the page's.
    @ObservationIgnored private var moving: Set<UUID> = []
    /// Where the pointer was as the scrolling went on: until it really moves, what came under it doesn't count.
    @ObservationIgnored private var restingPointer: CGPoint?

    func set(_ scroller: UUID, moving isMoving: Bool) {
        if isMoving { moving.insert(scroller) } else { moving.remove(scroller) }
        restingPointer = NSEvent.mouseLocation
        if isScrolling == moving.isEmpty { isScrolling = !moving.isEmpty }
    }

    /// The pointer was moved by hand, nothing is scrolling: what's under it was pointed at.
    var isPointing: Bool {
        guard !isScrolling else { return false }
        if let restingPointer, restingPointer == NSEvent.mouseLocation { return false }
        restingPointer = nil
        return true
    }
}

extension EnvironmentValues {
    @Entry var kpScrollState: KPScrollState? = nil
}

extension View {
    /// Whether the pointer is here; what glides in under a still pointer while a list scrolls doesn't count until the
    /// pointer moves (leaving always does). `endsOnScroll`: over as soon as a list starts moving.
    func kpHover(_ hover: Binding<Bool>, endsOnScroll: Bool = false) -> some View {
        modifier(KPHover(hover: hover, endsOnScroll: endsOnScroll))
    }

    /// Tells the window's scroll state when this scroll view starts and stops moving.
    func kpReportsScrolling() -> some View {
        modifier(KPReportsScrolling())
    }
}

private struct KPHover: ViewModifier {
    @Binding var hover: Bool
    let endsOnScroll: Bool
    @Environment(\.kpScrollState) private var scrollState

    func body(content: Content) -> some View {
        content
            .onContinuousHover { phase in
                switch phase {
                case .active:
                    if !hover, scrollState?.isPointing != false { hover = true }
                case .ended:
                    if hover { hover = false }
                }
            }
            // Read only under the pointer: the other cards don't follow the scrolling.
            .onChange(of: endsOnScroll && hover && scrollState?.isScrolling == true) { _, ends in
                if ends { hover = false }
            }
    }
}

private struct KPReportsScrolling: ViewModifier {
    @Environment(\.kpScrollState) private var scrollState
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onScrollPhaseChange { _, phase in
                scrollState?.set(id, moving: phase.isScrolling)
            }
            // Gone mid-scroll (another page opened): it won't say it stopped.
            .onDisappear { scrollState?.set(id, moving: false) }
    }
}
