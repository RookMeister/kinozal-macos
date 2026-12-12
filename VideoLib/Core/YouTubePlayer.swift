import AppKit
import WebKit

/// A trailer as the site has it, a YouTube video, in YouTube's own embedded player (its terms, and AVPlayer can't play
/// it). `controls` off: only the picture, filling the view, with YouTube's title and logo past its edges.
@MainActor
final class YouTubePlayer: NSObject {
    enum State: Int {
        case unstarted = -1, ended = 0, playing = 1, paused = 2, buffering = 3, cued = 5
    }

    let webView: WKWebView
    var onState: ((State) -> Void)?

    private let id: String
    private let controls: Bool
    private let start: Double
    private var muted: Bool
    private var isReady = false
    private var wantsPlay = false

    init(id: String, controls: Bool, muted: Bool, start: Double = 0) {
        self.id = id
        self.controls = controls
        self.muted = muted
        self.start = start

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        webView = controls ? WKWebView(frame: .zero, configuration: configuration) : PictureView(frame: .zero, configuration: configuration)
        super.init()
        configuration.userContentController.add(Listener(self), name: "player")
        webView.uiDelegate = self
        webView.underPageBackgroundColor = .black
    }

    /// Nothing is asked of YouTube before this.
    func play() {
        wantsPlay = true
        if webView.url == nil {
            // YouTube plays embeds only for a page with an address; an app gives its own name.
            webView.loadHTMLString(page, baseURL: Self.origin)
        } else if isReady {
            run("p.playVideo()")
        }
    }

    func pause() {
        wantsPlay = false
        if isReady { run("p.pauseVideo()") }
    }

    func setMuted(_ muted: Bool) {
        self.muted = muted
        if isReady { run(muted ? "p.mute()" : "p.unMute()") }
    }

    func seek(to seconds: Double) {
        if isReady { run("p.seekTo(\(seconds), true)") }
    }

    func currentTime() async -> Double {
        guard isReady else { return start }
        return await (try? webView.evaluateJavaScript("p.getCurrentTime()") as? Double) ?? start
    }

    private func run(_ script: String) {
        webView.evaluateJavaScript("\(script); 0") { _, _ in }
    }

    fileprivate func received(_ body: Any) {
        guard let message = body as? [String: Any] else { return }
        if message["ready"] != nil {
            isReady = true
            run(muted ? "p.mute()" : "p.unMute()")
            if wantsPlay { run("p.playVideo()") }
        } else if let state = (message["state"] as? Int).flatMap(State.init) {
            onState?(state)
        }
    }

    private static let origin = URL(string: "https://\(Bundle.main.bundleIdentifier ?? "com.kinozal.mac")")!

    private var page: String {
        // The picture alone covers the view and 60 pt more on each side: YouTube's title and logo stay out of sight.
        let size = controls
            ? "inset:0;width:100%;height:100%"
            : "left:50%;top:50%;transform:translate(-50%,-50%);width:calc(max(100vw,177.78vh) + 214px);height:calc(max(56.25vw,100vh) + 120px)"
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;height:100%;overflow:hidden;background:#000}
        #p{position:absolute;border:0;\(size)}
        #e{display:none;height:100%;align-items:center;justify-content:center;color:#aaa;font:16px -apple-system}</style></head>
        <body><div id="p"></div><div id="e">Не удалось открыть трейлер: YouTube недоступен</div><script>
        var p, send = m => webkit.messageHandlers.player.postMessage(m);
        function onYouTubeIframeAPIReady() {
          p = new YT.Player('p', { videoId: '\(id)', host: 'https://www.youtube-nocookie.com',
            playerVars: { controls: \(controls ? 1 : 0), disablekb: \(controls ? 0 : 1), fs: 0, rel: 0, iv_load_policy: 3, playsinline: 1, start: \(Int(start)), hl: 'ru', origin: '\(Self.origin.absoluteString)' },
            events: { onReady: () => send({ ready: 1 }), onStateChange: e => send({ state: e.data }) } });
        }
        </script><script src="https://www.youtube.com/iframe_api" onerror="document.getElementById('e').style.display='flex'"></script></body></html>
        """
    }

    /// Clicks go to the page under it.
    private final class PictureView: WKWebView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override var acceptsFirstResponder: Bool { false }
    }

    /// The web view keeps its listener for good: this one doesn't keep the player.
    private final class Listener: NSObject, WKScriptMessageHandler {
        weak var player: YouTubePlayer?
        init(_ player: YouTubePlayer) { self.player = player }

        func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
            player?.received(message.body)
        }
    }
}

extension YouTubePlayer: WKUIDelegate {
    /// «Смотреть на YouTube» opens in the browser.
    func webView(_: WKWebView, createWebViewWith _: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures _: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, url.scheme == "https" { NSWorkspace.shared.open(url) }
        return nil
    }
}
