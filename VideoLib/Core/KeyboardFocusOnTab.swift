import AppKit
import SwiftUI

/// With «Навигация с клавиатуры» on in macOS, a window or sheet hands its first button the focus as it opens, and a
/// ring shows round «Главная», «Премиум» or a sheet's ✕ before any key was pressed. КиноЗал: the ring shows only once
/// Tab (or Shift-Tab) is pressed, and goes again with the next click, as in a browser.
@MainActor @Observable
final class KeyboardFocusOnTab {
    static let shared = KeyboardFocusOnTab()

    /// Tab was pressed since the last click: focus rings are drawn.
    private(set) var isNavigating = false
    @ObservationIgnored private var monitor: Any?

    static func install() {
        shared.start()
    }

    private func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            switch event.type {
            case .keyDown where event.keyCode == 48: // Tab
                if !isNavigating { isNavigating = true }
            case .leftMouseDown, .rightMouseDown:
                if isNavigating { isNavigating = false }
            default:
                break
            }
            return event
        }
    }
}

private struct FocusRingOnTab: ViewModifier {
    private var focus = KeyboardFocusOnTab.shared

    func body(content: Content) -> some View {
        content.focusEffectDisabled(!focus.isNavigating)
    }
}

extension View {
    /// Focus rings inside only after Tab (see `KeyboardFocusOnTab`).
    func kpFocusRingOnTab() -> some View {
        modifier(FocusRingOnTab())
    }
}
