import Foundation
import AppKit
import WebKit

// The only WebKit surface: an invisible IFrame player, without product UI or rules.
@MainActor public final class IFramePlayback: NSObject, YouTubePlaybackDriver, WKScriptMessageHandler, WKNavigationDelegate {
    var web: WKWebView?
    var webHost: NSWindow?
    var candidateHost: NSWindow?
    var state = AdapterPlayback()
    var pendingURL = ""
    var candidate: WKWebView?
    var singleVideo = false
    var metadataTask: URLSessionDataTask?
    var pendingTitle = ""
    var volumeValue = 20.0
    public var onChange: (() -> Void)?
    public var snapshot: AdapterPlayback { state }
    public override init() { super.init() }
    func command(_ text: String) {
        guard let target = web else { return }
        // Player methods return their JS player object; WK cannot serialize that result.
        target.evaluateJavaScript("(function(){" + text + ";return null;})()") { [weak self] _, error in
            guard let self, self.web === target else { return }
            if let error { self.state.error = error.localizedDescription; self.onChange?() }
        }
    }
    public func play() throws { command("want=true;if(p){p.playVideo()}") }
    public func pause() { command("want=false;if(p){p.pauseVideo()}") }
    public func volume(_ value: Double) throws {
        volumeValue = value.isFinite ? min(100, max(0, value)) : 0
        command("if(p){p.setVolume(\(volumeValue))}")
    }
    public func seek(_ time: Double) throws {
        guard time.isFinite else { return }
        command("if(p){p.seekTo(\(max(0, time)),true)}")
    }
    public func select(id: String, index: Int) throws {
        guard index >= 0, id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return }
        command("err=0;ended=false;" + (singleVideo ? "if(p){p.seekTo(0,true)}" : "if(p){p.playVideoAt(\(index))}"))
    }

}
@MainActor final class WeakIFrame: NSObject, WKScriptMessageHandler {
    weak var target: IFramePlayback?
    init(_ target: IFramePlayback) { self.target = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
