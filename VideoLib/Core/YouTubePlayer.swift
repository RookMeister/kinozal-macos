import AppKit
import WebKit

/// A trailer as the site has it, a YouTube video, in YouTube's own embedded player (its terms, and AVPlayer can't play
/// it).
@MainActor
final class YouTubePlayer: NSObject {
    let webView: WKWebView

    private let id: String
    private var isReady = false
    private var wantsPlay = false

    init(id: String) {
        self.id = id

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: configuration)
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

    private func run(_ script: String) {
        webView.evaluateJavaScript("\(script); 0") { _, _ in }
    }

    fileprivate func received(_ body: Any) {
        guard let message = body as? [String: Any], message["ready"] != nil else { return }
        isReady = true
        run("p.unMute()")
        if wantsPlay { run("p.playVideo()") }
    }

    private static let origin = URL(string: "https://\(Bundle.main.bundleIdentifier ?? "com.kinozal.mac")")!

    private var page: String {
        """
        <!doctype html><html><head><meta charset="utf-8"><meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;height:100%;overflow:hidden;background:#000}
        #p{position:absolute;border:0;inset:0;width:100%;height:100%}
        #e{display:none;height:100%;align-items:center;justify-content:center;color:#aaa;font:16px -apple-system}</style></head>
        <body><div id="p"></div><div id="e">Не удалось открыть трейлер: YouTube недоступен</div><script>
        var p, send = m => webkit.messageHandlers.player.postMessage(m);
        function onYouTubeIframeAPIReady() {
          p = new YT.Player('p', { videoId: '\(id)', host: 'https://www.youtube-nocookie.com',
            playerVars: { controls: 1, fs: 0, rel: 0, iv_load_policy: 3, playsinline: 1, hl: 'ru', origin: '\(Self.origin.absoluteString)' },
            events: { onReady: () => send({ ready: 1 }) } });
        }
        </script><script src="https://www.youtube.com/iframe_api" onerror="document.getElementById('e').style.display='flex'"></script></body></html>
        """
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
