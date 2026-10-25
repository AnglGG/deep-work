import AppKit
import WebKit

/// Offline reference renderer. Never enters the product or contacts external services.
@MainActor final class LegacyParityHost: NSObject, WKURLSchemeHandler, WKNavigationDelegate {
    var web: WKWebView!
    var window: NSWindow!
    var loaded = false
    let source: URL
    init(size: NSSize, dark: Bool, seed: String) {
        source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("web")
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(WKUserScript(source: seed, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        super.init()
        configuration.setURLSchemeHandler(self, forURLScheme: "parity")
        web = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
        window = NSWindow(contentRect: web.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        web.navigationDelegate = self
        window.isReleasedWhenClosed = false; window.contentView = web
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        web.load(URLRequest(url: URL(string: "parity://app/index.html")!))
    }
    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let path = task.request.url!.path
        do {
            let data = try Data(contentsOf: source.appendingPathComponent(path))
            let mime = path.hasSuffix(".js") ? "text/javascript" : path.hasSuffix(".css") ? "text/css" : "text/html"
            task.didReceive(URLResponse(url: task.request.url!, mimeType: mime, expectedContentLength: data.count, textEncodingName: "utf-8"))
            task.didReceive(data); task.didFinish()
        } catch { task.didFailWithError(error) }
    }
    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded = true }
    func run(_ script: String) throws -> Any {
        let loadDeadline = Date().addingTimeInterval(10)
        while !loaded && Date() < loadDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        guard loaded else { throw NSError(domain: "legacy-navigation-timeout", code: 1) }
        var outcome: Result<Any, Error>?
        web.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { outcome = $0 }
        let deadline = Date().addingTimeInterval(10)
        while outcome == nil && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        guard let outcome else { throw NSError(domain: "legacy-reference-timeout", code: 1) }
        return try outcome.get()
    }
    func capture(_ url: URL) throws {
        _ = try run("document.getAnimations().forEach(a=>a.finish());return true;")
        var finished = false, failure: Error?
        web.takeSnapshot(with: nil) { image, error in
            do {
                guard let data = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
                      let png = bitmap.representation(using: .png, properties: [:]) else {
                    throw error ?? CocoaError(.fileWriteUnknown)
                }
                try png.write(to: url)
            } catch { failure = error }
            finished = true
        }
        let deadline = Date().addingTimeInterval(10)
        while !finished && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        if let failure { throw failure }
        guard finished else { throw NSError(domain: "legacy-snapshot-timeout", code: 1) }
    }
}
