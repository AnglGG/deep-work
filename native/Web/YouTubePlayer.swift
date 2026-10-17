import AppKit
import WebKit

/// Owns only Deep Work's invisible player; never controls another app.
@MainActor
final class YouTubePlayer: NSObject, WKNavigationDelegate {
    private let stub: String?
    private var web: WKWebView?
    private var window: NSWindow?
    var connectionUnavailable = false
    var onFailure: (() -> Void)?

    init(embeddedAPI: String?) {
        stub = embeddedAPI
    }

    var acceptsEmbeddedCommands: Bool { stub != nil }

    var playback: YouTubePlayback {
        YouTubePlayback(
            connectionTimeout: stub == nil ? 18 : 2,
            load: { [self] playlistID in load(playlistID) },
            evaluate: { [self] script, reply in web?.evaluateJavaScript(script, completionHandler: reply) },
            stop: { [self] in stop() }
        )
    }

    private func load(_ playlistID: String) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 320, height: 200), configuration: config)
        view.navigationDelegate = self
        web = view
        let host = NSWindow(
            contentRect: NSRect(x: -5000, y: -5000, width: 320, height: 200), styleMask: [.borderless],
            backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.alphaValue = 0
        host.ignoresMouseEvents = true
        host.contentView = view
        window = host
        host.orderFrontRegardless()
        let api =
            stub.map { "<script>\(connectionUnavailable ? "" : $0)</script>" }
            ?? "<script src='https://www.youtube.com/iframe_api'></script>"
        let policy =
            stub == nil
            ? ""
            : "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'unsafe-inline'\">"
        let html = """
            <!doctype html><html><head>\(policy)</head><body><div id="p"></div><script>
            var player,ready=false,playerError=0,playerEnded=false;
            function onYouTubeIframeAPIReady(){player=new YT.Player('p',{width:320,height:200,
            playerVars:{listType:'playlist',list:'\(playlistID)',autoplay:0,playsinline:1,origin:'https://deepwork.local'},
            events:{onReady:function(){ready=true;},onError:function(e){playerError=e.data;},onStateChange:function(e){if(e.data===0)playerEnded=true;}}});}
            </script>\(api)</body></html>
            """
        view.loadHTMLString(html, baseURL: URL(string: "https://deepwork.local/"))

    }

    private func stop() {
        web?.stopLoading()
        web?.navigationDelegate = nil
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
        web = nil
        window = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        onFailure?()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        onFailure?()
    }
}
