import AppKit

/// A trailer in a window of its own that opens into full screen, with YouTube's controls; it closes when full screen is
/// left.
@MainActor
enum TrailerWindow {
    private static var current: (window: NSWindow, delegate: Delegate)?

    static func present(id: String, title: String) {
        current?.window.close()

        let area = (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width = min(1280, area.width * 0.8)
        let height = width * 9 / 16
        let frame = NSRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)

        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.contentAspectRatio = NSSize(width: 16, height: 9)

        let player = YouTubePlayer(id: id)
        window.contentView = player.webView
        player.play()

        // Esc leaves, whatever in the web page has the keyboard.
        let escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak window] event in
            guard event.keyCode == 53, let window, event.window === window else { return event }
            if window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) } else { window.close() }
            return nil
        }

        let delegate = Delegate { closed in
            if current?.window === closed { current = nil }
            if let escape { NSEvent.removeMonitor(escape) }
            // Nothing goes on playing in a window that's gone.
            player.pause()
            Task { player.webView.removeFromSuperview() }
        }
        window.delegate = delegate
        current = (window, delegate)

        window.makeKeyAndOrderFront(nil)
        // A beat on screen, then into full screen (the system's own zoom carries it there).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            if window.isVisible, !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
        }
    }

    final class Delegate: NSObject, NSWindowDelegate {
        let closed: @MainActor (NSWindow) -> Void
        private var wasFullScreen = false

        init(closed: @escaping @MainActor (NSWindow) -> Void) {
            self.closed = closed
        }

        func windowDidEnterFullScreen(_: Notification) {
            wasFullScreen = true
        }

        // Leaving full screen (Esc, the green button) is done with the trailer: the window goes too.
        func windowDidExitFullScreen(_ notification: Notification) {
            guard wasFullScreen, let window = notification.object as? NSWindow else { return }
            window.close()
        }

        func windowWillClose(_ notification: Notification) {
            guard let window = notification.object as? NSWindow else { return }
            MainActor.assumeIsolated { closed(window) }
        }
    }
}
