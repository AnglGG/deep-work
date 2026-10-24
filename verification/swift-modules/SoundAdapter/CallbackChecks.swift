import Foundation
import WebKit
@testable import SoundAdapter

@MainActor func callbackChecks(_ c: Checks) throws {
    func view() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        return WKWebView(frame: .zero, configuration: config)
    }
    let player = IFramePlayback(), current = view(), pending = view(), stale = view()
    player.web = current; player.candidate = pending
    player.state.connected = true; player.state.playing = true; player.state.loading = true
    player.state.sourceURL = "confirmed"; player.state.trackID = "aaaaaaaaaaa"
    player.state.currentTime = 42; player.pendingURL = "pending"
    var changes = 0
    player.onChange = { changes += 1 }
    let error = NSError(domain: "offline-navigation", code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "Navigation failed"])
    player.webViewWebContentProcessDidTerminate(stale)
    try c.expect("Replaced web termination is ignored", changes == 0 && player.snapshot.playing && player.snapshot.connected)
    player.webView(stale, didFailProvisionalNavigation: nil, withError: error)
    try c.expect("Replaced navigation failure is ignored", changes == 0 && player.candidate === pending)
    player.webView(current, didFailProvisionalNavigation: nil, withError: error)
    try c.expect("Current navigation failure preserves another candidate and playback",
                 player.candidate === pending && player.snapshot.loading && player.snapshot.playing && player.snapshot.connected)
    try c.expect("Current navigation error remains relevant", player.snapshot.error == "Navigation failed" && changes == 1)
    player.webViewWebContentProcessDidTerminate(pending)
    try c.expect("Candidate termination releases candidate but preserves current playback",
                 player.candidate == nil && player.web === current && player.snapshot.playing && player.snapshot.connected && !player.snapshot.loading)
    try c.expect("Candidate termination preserves confirmed identity and position",
                 player.snapshot.sourceURL == "confirmed" && player.snapshot.trackID == "aaaaaaaaaaa" && player.snapshot.currentTime == 42)
    try c.expect("Candidate termination reports interruption", !player.snapshot.error.isEmpty && changes == 2)
    player.webViewWebContentProcessDidTerminate(pending)
    player.webView(pending, didFailProvisionalNavigation: nil, withError: error)
    try c.expect("Cancelled candidate late callbacks are ignored", changes == 2)
    let next = view(); player.candidate = next; player.state.loading = true
    player.webViewWebContentProcessDidTerminate(current)
    try c.expect("Current termination disconnects only current and retains candidate intent",
                 !player.snapshot.connected && !player.snapshot.playing && player.snapshot.loading && player.candidate === next && changes == 3)
    player.webView(next, didFailProvisionalNavigation: nil, withError: error)
    try c.expect("Candidate navigation failure releases it and reports its error",
                 player.candidate == nil && !player.snapshot.loading && player.snapshot.error == "Navigation failed" && changes == 4)
    let cancelled = view(); player.candidate = cancelled; player.state.loading = true
    player.cancelConnection()
    let afterCancel = changes
    player.webViewWebContentProcessDidTerminate(cancelled)
    player.webView(cancelled, didFailProvisionalNavigation: nil, withError: error)
    try c.expect("Explicit cancellation ignores late failures without restoring an error",
                 changes == afterCancel && player.snapshot.error.isEmpty && !player.snapshot.loading)
}
