import AppKit
import SwiftUI

/// The trailer playing in a title's banner, as Apple TV's: without sound, a moment after the page is in, fading in over
/// the picture once it really plays and back out when it ends or holds. It holds while the banner is scrolled away,
/// the window isn't in front or another page is on top.
@MainActor @Observable
final class BannerTrailer {
    /// The video is over the picture.
    private(set) var isShowing = false
    private(set) var isMuted = true
    /// Played to its end: the picture stays.
    private var isFinished = false
    /// In its own full-screen window (see expand): nothing in the page holds it meanwhile.
    private var isExpanded = false

    @ObservationIgnored let id: String
    @ObservationIgnored let player: YouTubePlayer
    @ObservationIgnored private var start: Task<Void, Never>?
    @ObservationIgnored private var reveal: Task<Void, Never>?
    /// The reasons to hold right now (scrolled away, window behind, page covered).
    @ObservationIgnored private var holds = Set<String>()
    @ObservationIgnored private var started = false

    init(id: String) {
        self.id = id
        player = YouTubePlayer(id: id, controls: false, muted: true)
        player.onState = { [weak self] in self?.changed(to: $0) }
    }

    private func changed(to state: YouTubePlayer.State) {
        switch state {
        case .playing:
            reveal?.cancel()
            // A beat after it really plays: the first frames are there, no black flash.
            reveal = Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, !isFinished, !isExpanded else { return }
                withAnimation(.easeInOut(duration: 0.9)) { isShowing = true }
            }
        case .paused, .ended:
            // YouTube draws its own things over a still video: the picture is back instead.
            reveal?.cancel()
            if state == .ended { isFinished = true }
            withAnimation(.easeInOut(duration: state == .ended ? 1.2 : 0.3)) { isShowing = false }
        case .unstarted, .buffering, .cued:
            break
        }
    }

    /// Starts after a short pause on the picture (the page settles first), unless something holds it.
    func begin(after delay: Duration = .seconds(2)) {
        guard start == nil else { return }
        start = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            started = true
            resumeIfFree()
        }
    }

    func hold(_ reason: String, _ on: Bool) {
        if on { holds.insert(reason) } else { holds.remove(reason) }
        guard !isExpanded else { return }
        if on { player.pause() } else { resumeIfFree() }
    }

    func toggleMute() {
        isMuted.toggle()
        player.setMuted(isMuted)
    }

    private func resumeIfFree() {
        guard started, holds.isEmpty, !isFinished else { return }
        player.play()
    }

    /// The trailer into its own window, as Apple TV's: it goes on from the same moment, with sound, out of the banner's
    /// place on screen and into full screen. Closing it brings it back to the banner. One that had ended starts over.
    func expand(from bannerRect: CGRect?, in window: NSWindow?, title: String) {
        guard !isExpanded else { return }
        start?.cancel()
        started = true
        isExpanded = true
        let from = TrailerWindow.screenRect(bannerRect, in: window)
        Task {
            let time = isFinished ? 0 : await player.currentTime()
            isFinished = false
            player.pause()
            TrailerWindow.present(id: id, start: time, from: from, title: title) { time in
                self.isExpanded = false
                self.player.seek(to: time)
                self.resumeIfFree()
            }
        }
    }
}

/// The trailer's picture in the banner.
struct BannerTrailerVideo: NSViewRepresentable {
    let player: YouTubePlayer

    func makeNSView(context _: Context) -> NSView { player.webView }
    func updateNSView(_: NSView, context _: Context) {}
}

/// A trailer in a window of its own that opens into full screen, with YouTube's controls; it closes when full screen is
/// left.
@MainActor
enum TrailerWindow {
    private static var current: (window: NSWindow, delegate: Delegate)?

    /// A view's frame in its window (SwiftUI's global space: from the content's top-left) on the screen.
    static func screenRect(_ rect: CGRect?, in window: NSWindow?) -> NSRect? {
        guard let rect, let window else { return nil }
        return LayoutMath.screenRect(rect, content: window.contentRect(forFrameRect: window.frame))
    }

    /// `from`: where the picture is now on screen (the banner); nil: centred on the main window's screen. `onClose` gets
    /// the moment it was left at.
    static func present(id: String, start: Double = 0, from: NSRect?, title: String, onClose: @escaping @MainActor (Double) -> Void = { _ in }) {
        current?.window.close()

        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        let frame = from ?? {
            let area = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            let width = min(1280, area.width * 0.8)
            let size = NSSize(width: width, height: width * 9 / 16)
            return NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
        }()

        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.contentAspectRatio = NSSize(width: 16, height: 9)

        let player = YouTubePlayer(id: id, controls: true, muted: false, start: start)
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
            player.pause()
            Task {
                let time = await player.currentTime()
                // Nothing goes on playing in a window that's gone.
                player.webView.removeFromSuperview()
                onClose(time)
            }
        }
        window.delegate = delegate
        current = (window, delegate)

        window.makeKeyAndOrderFront(nil)
        // A beat on screen where the banner was, then into full screen (the system's own zoom carries it there).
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
