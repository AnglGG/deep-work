import WebKit
@testable import SoundAdapter

@MainActor func identityChecks(_ checks: Checks) throws {
    func view() -> WKWebView {
        let config = WKWebViewConfiguration(); config.websiteDataStore = .nonPersistent()
        return WKWebView(frame: .zero, configuration: config)
    }
    let player = IFramePlayback(), current = view(), pending = view(), stale = view()
    player.web = current; player.candidate = pending; player.pendingURL = "new-source"
    player.state.sourceURL = "confirmed-source"; player.state.connected = true
    player.state.loading = true; player.state.playing = true
    let old: [String: Any] = ["ready": true, "playing": true, "id": "aaaaaaaaaaa", "playlist": ["aaaaaaaaaaa"], "time": 12.0]
    player.receiveStatus(old, from: current)
    try checks.expect("Current playback reports cannot end a replacement connection",
        player.snapshot.loading && player.candidate === pending && player.snapshot.sourceURL == "confirmed-source")
    player.receiveStatus(old, from: stale)
    player.receiveStatus(old, from: nil)
    try checks.expect("Unrelated and released message sources cannot promote or cancel a candidate",
        player.snapshot.loading && player.candidate === pending)
    player.receiveStatus(["ready": true, "playing": false, "id": "bbbbbbbbbbb", "playlist": ["bbbbbbbbbbb"]], from: pending)
    try checks.expect("Only confirmed candidate promotes identity and releases loading",
        player.candidate == nil && player.web === pending && !player.snapshot.loading && player.snapshot.sourceURL == "new-source" && player.snapshot.trackID == "bbbbbbbbbbb")
}
