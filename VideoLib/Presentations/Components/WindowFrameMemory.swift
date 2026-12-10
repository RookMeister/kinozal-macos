import AppKit
import SwiftUI

/// Remembers a window's size and place between launches: put it in the window's content. The scene's restoration
/// stays off (pages aren't brought back) and SwiftUI then opens the window at its default size whatever it saved, so
/// the frame is kept here, in the app's defaults, and put back once the window is on screen.
struct WindowFrameMemory: NSViewRepresentable {
    /// The defaults key the frame is kept under.
    let name: String

    /// The main window's name (its frame's key).
    static let mainWindow = "KinoZalMainWindow"

    private static func key(_ name: String) -> String { "WindowFrame." + name }

    func makeNSView(context: Context) -> NSView {
        Anchor(key: Self.key(name))
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    /// The content size the window was last left at (the scene opens at it, see VideoLibApp). nil: never saved.
    static func savedSize(name: String) -> CGSize? {
        guard let saved = UserDefaults.standard.string(forKey: key(name)) else { return nil }
        let frame = NSRectFromString(saved)
        guard frame.width > 0, frame.height > 0 else { return nil }
        // The saved frame includes the title bar, which the scene's size doesn't; with a hidden title bar it's all content.
        return frame.size
    }

    private final class Anchor: NSView {
        let key: String
        private weak var tracked: NSWindow?
        private var observers: [NSObjectProtocol] = []
        /// Not saving until the saved frame is back (SwiftUI's own sizing on opening would overwrite it).
        private var restored = false

        init(key: String) {
            self.key = key
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else {
                // Out of its window: stop listening.
                observers.forEach(NotificationCenter.default.removeObserver)
                observers = []
                tracked = nil
                return
            }
            guard window !== tracked else { return }
            tracked = window
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = [NSWindow.didResizeNotification, NSWindow.didMoveNotification, NSWindow.willCloseNotification].map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.save() }
                }
            }
            // After SwiftUI has placed the window at its default size: the saved frame goes over it.
            DispatchQueue.main.async { [weak self] in
                self?.restore()
            }
        }

        private func restore() {
            defer { restored = true }
            guard let window = tracked, let saved = UserDefaults.standard.string(forKey: key) else { return }
            // Still on a screen (a display may be gone since): otherwise on the main one, at the same size.
            guard let frame = LayoutMath.restoredFrame(
                NSRectFromString(saved), minSize: window.minSize,
                screens: NSScreen.screens.map(\.visibleFrame), main: NSScreen.main?.visibleFrame
            ) else { return }
            window.setFrame(frame, display: true)
        }

        private func save() {
            guard restored, let window = tracked, !window.styleMask.contains(.fullScreen) else { return }
            UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: key)
        }
    }
}
