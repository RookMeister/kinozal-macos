import AVFoundation
import AVKit
import Combine
import SwiftUI

/// The trailer playing in a title's banner, as Apple TV's: without sound, a moment after the page is in, fading in over
/// the picture once its first frames are there and back out when it ends. It holds while the banner is scrolled away,
/// the window isn't in front or another page is on top.
@MainActor @Observable
final class BannerTrailer {
    /// The video is over the picture.
    private(set) var isShowing = false
    private(set) var isMuted = true
    /// Played to its end: the picture stays.
    fileprivate(set) var isFinished = false
    /// In its own full-screen window (see expand): nothing in the page holds it meanwhile.
    fileprivate(set) var isExpanded = false

    @ObservationIgnored let player: AVPlayer
    @ObservationIgnored private var bag = Set<AnyCancellable>()
    @ObservationIgnored fileprivate var start: Task<Void, Never>?
    /// The reasons to hold right now (scrolled away, window behind, page covered).
    @ObservationIgnored fileprivate var holds = Set<String>()
    @ObservationIgnored fileprivate var started = false

    init(url: URL) {
        let item = AVPlayerItem(url: url)
        // A banner: no need for the top rendition, and less to download.
        item.preferredMaximumResolution = CGSize(width: 1920, height: 1080)
        player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.actionAtItemEnd = .pause

        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, status == .playing, !isShowing, !isFinished, !isExpanded else { return }
                // A beat after it really plays: the first frames are on the layer, no black flash.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    guard self.player.timeControlStatus == .playing, !self.isFinished else { return }
                    withAnimation(.easeInOut(duration: 0.9)) { self.isShowing = true }
                }
            }
            .store(in: &bag)

        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                isFinished = true
                withAnimation(.easeInOut(duration: 1.2)) { isShowing = false }
            }
            .store(in: &bag)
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
        player.isMuted = isMuted
    }

    func stop() {
        start?.cancel()
        guard !isExpanded else { return }
        player.pause()
    }

    private func resumeIfFree() {
        guard started, holds.isEmpty, !isFinished else { return }
        player.play()
    }
}

/// The player's picture, filling its frame (a 16:9 trailer in a 16:9 banner: nothing is cut but at extreme sizes).
struct BannerTrailerVideo: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.player = player
        return view
    }

    func updateNSView(_ view: PlayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }

    final class PlayerView: NSView {
        let playerLayer = AVPlayerLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            playerLayer.videoGravity = .resizeAspectFill
            layer = playerLayer
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        // Clicks go to the page under it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

extension BannerTrailer {
    /// The banner's trailer into its own window, as Apple TV's: the same player goes on from the same frame, with sound,
    /// out of the banner's place on screen and into full screen. Closing it (or leaving full screen) brings it back to
    /// the banner, without sound again. A trailer that had ended starts over.
    func expand(from bannerRect: CGRect?, in window: NSWindow?, title: String) {
        guard !isExpanded else { return }
        start?.cancel()
        started = true
        if isFinished {
            isFinished = false
            player.seek(to: .zero)
        }
        isExpanded = true
        player.isMuted = false
        player.play()
        TrailerWindow.present(player: player, from: TrailerWindow.screenRect(bannerRect, in: window), title: title) { [weak self] in
            guard let self else { return }
            isExpanded = false
            player.isMuted = isMuted
            if holds.isEmpty, !isFinished { player.play() } else { player.pause() }
            if !isFinished, !isShowing { withAnimation(.easeInOut(duration: 0.9)) { isShowing = true } }
        }
    }
}

/// A trailer in a window of its own that opens into full screen (the system player's controls over it); it closes
/// when full screen is left.
@MainActor
enum TrailerWindow {
    private static var current: (window: NSWindow, delegate: Delegate)?

    /// A view's frame in its window (SwiftUI's global space: from the content's top-left) on the screen.
    static func screenRect(_ rect: CGRect?, in window: NSWindow?) -> NSRect? {
        guard let rect, let window else { return nil }
        return LayoutMath.screenRect(rect, content: window.contentRect(forFrameRect: window.frame))
    }

    /// `from`: where the picture is now on screen (the banner); nil: centred on the main window's screen.
    static func present(player: AVPlayer, from: NSRect?, title: String, onClose: @escaping @MainActor () -> Void) {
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

        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.allowsPictureInPicturePlayback = false
        window.contentView = view

        let delegate = Delegate { closed in
            if current?.window === closed { current = nil }
            view.player = nil
            onClose()
        }
        window.delegate = delegate
        current = (window, delegate)

        window.makeKeyAndOrderFront(nil)
        // A beat on screen where the banner was, then into full screen (the system's own zoom carries it there).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            if !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
        }
    }

    final class Delegate: NSObject, NSWindowDelegate {
        let closed: @MainActor (NSWindow) -> Void
        private var wasFullScreen = false

        init(closed: @escaping @MainActor (NSWindow) -> Void) {
            self.closed = closed
        }

        func windowDidEnterFullScreen(_ notification: Notification) {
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
