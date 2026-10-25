import AppKit
import WebKit
@testable import SoundAdapter

@MainActor func commandChecks(_ checks: Checks) throws {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    let web = WKWebView(frame: .zero, configuration: configuration)
    web.loadHTMLString("""
    <script>var played=false,volume=0,want=false;
    var p={playVideo:function(){played=true;return window},pauseVideo:function(){return window},
    setVolume:function(v){volume=v;return window}};</script>
    """, baseURL: nil)
    func boolean(_ source: String) -> Bool {
        var done = false, result = false
        web.evaluateJavaScript(source) { value, _ in result = value as? Bool ?? false; done = true }
        let deadline = Date().addingTimeInterval(2)
        while !done && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        return result
    }
    let deadline = Date().addingTimeInterval(3)
    while !boolean("!!window.p") && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
    let player = IFramePlayback(); player.web = web
    try player.play()
    try checks.expect("IFrame command executes against the actual hidden WKWebView", boolean("played && want"))
    try checks.expect("Player return objects do not become false playback failures", player.snapshot.error.isEmpty)
    try player.volume(0)
    try checks.expect("Volume command discards unsupported player return objects", boolean("volume===0") && player.snapshot.error.isEmpty)
    player.pause()
    try checks.expect("Pause command also discards player result", boolean("!want") && player.snapshot.error.isEmpty)
}
