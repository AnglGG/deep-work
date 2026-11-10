import AppKit
import DesktopComposition
import NativeApp
import AppShell
import Sessions

func seedLatency(_ directory: URL, count: Int) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let formatter = ISO8601DateFormatter()
    let records: [[String: Any]] = (0..<count).map { index in
        let end = Date(timeIntervalSince1970: 1792843200 - Double(index * 21600))
        return ["id": "latency-\(index)", "kind": "deep", "mode": "timer", "phase": "finished",
         "objective": "Proyecto \(index % 20)", "elapsedMs": 1500000, "targetMs": 1500000,
         "startedAt": formatter.string(from: end.addingTimeInterval(-1500)), "endedAt": formatter.string(from: end), "audioPaused": false,
         "legacyExtra": ["keep": true, "list": [1, 2, 3]]]
    }
    let state: [String: Any] = ["version": 1, "settings": ["sound": "silent"], "active": NSNull(), "sessions": records]
    try JSONSerialization.data(withJSONObject: state).write(to: directory.appendingPathComponent("state.json"))
}

// An app-local click through the button's own highlight/action path, without injecting global input.
// (Since the macOS 27 SDK a synthetic mouse-down/up pair no longer reliably runs NSButton's tracking loop.)
func clickLocally(_ button: NSButton) {
    guard button.isEnabled, !button.isHiddenOrHasHiddenAncestor, button.window != nil else { return }
    button.performClick(nil)
}

func rasterLatency(_ view: NSView) throws -> (layout: Double, paint: Double) {
    let start = ProcessInfo.processInfo.systemUptime
    view.layoutSubtreeIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
    let layout = ProcessInfo.processInfo.systemUptime
    view.cacheDisplay(in: view.bounds, to: bitmap)
    return (layout - start, ProcessInfo.processInfo.systemUptime - layout)
}
