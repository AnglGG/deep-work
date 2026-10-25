import AppKit
@testable import SoundAdapter

// Explicit opt-in; never invoked by offline groups. Public documentation sample, no account.
@MainActor func networkChecks(_ root: URL, _ checks: Checks) throws {
    let player = IFramePlayback()
    try player.volume(0)
    var requested = false, samples: [[String: Any]] = []
    let started = Date()
    player.onChange = {
        let value = player.snapshot
        samples.append(["elapsed": Date().timeIntervalSince(started), "connected": value.connected,
            "loading": value.loading, "playing": value.playing, "error": value.error,
            "errorCode": value.errorCode, "trackID": value.trackID, "time": value.currentTime])
        if value.connected && !value.loading && !requested {
            requested = true
            try? player.play()
        }
    }
    defer { player.pause(); player.cancelConnection(); player.onChange = nil }
    try player.connect("https://www.youtube.com/watch?v=M7lc1UVf-VE")
    while Date().timeIntervalSince(started) < 25 && !player.snapshot.playing && player.snapshot.error.isEmpty {
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }
    var diagnostic = "", inspected = false
    player.web?.evaluateJavaScript("JSON.stringify({state:p.getPlayerState(),want:want,visibility:document.visibilityState,loaded:p.getVideoLoadedFraction()})") { value, error in
        diagnostic = value as? String ?? error?.localizedDescription ?? ""; inspected = true
    }
    let inspectDeadline = Date().addingTimeInterval(2)
    while !inspected && Date() < inspectDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
    let report: [String: Any] = ["samples": samples, "outputVolume": 0, "diagnostic": diagnostic, "hostVisible": player.webHost?.isVisible ?? false,
        "scope": "production IFrame, public network, nonpersistent WKWebView, no window or account"]
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        .write(to: root.appendingPathComponent("youtube-network.json"))
    try checks.expect("Public YouTube IFrame reaches playing with muted output", player.snapshot.playing)
}
