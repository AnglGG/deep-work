import Foundation
import AppKit
import WebKit

extension IFramePlayback {
    public func cancelConnection() {
        metadataTask?.cancel()
        candidate?.stopLoading(); candidate = nil
        candidateHost?.contentView = nil; candidateHost = nil
        state.loading = false; state.error = ""; onChange?()
    }
    public func connect(_ url: String) throws {
        if state.sourceURL == url, state.connected { onChange?(); return }
        guard let parts = URLComponents(string: url), parts.scheme == "https",
              parts.host == "www.youtube.com", ["/playlist", "/watch"].contains(parts.path) else {
            throw AdapterFailure.invalidSource
        }
        let items = parts.queryItems ?? []
        let list = items.first(where: { $0.name == "list" })?.value
        let video = items.first(where: { $0.name == "v" })?.value
        guard let id = list ?? video, id.range(of: "^[A-Za-z0-9_-]{10,100}$", options: .regularExpression) != nil else {
            throw AdapterFailure.invalidSource
        }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.userContentController.add(WeakIFrame(self), name: "status")
        let candidate = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 270), configuration: configuration)
        self.candidate?.stopLoading()
        self.candidate = candidate
        candidate.navigationDelegate = self
        // WebKit needs an attached view to start media. The host is never ordered onscreen.
        let host = NSWindow(contentRect: candidate.frame, styleMask: .borderless, backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.contentView = candidate
        candidateHost?.contentView = nil; candidateHost = host
        pendingURL = url
        pendingTitle = ""
        if list != nil { loadPlaylistTitle(url) }

        state.loading = true; state.error = ""
        candidate.loadHTMLString(Self.html(id: id, list: list != nil), baseURL: URL(string: "https://deepwork.local/"))
        onChange?()
    }
}
