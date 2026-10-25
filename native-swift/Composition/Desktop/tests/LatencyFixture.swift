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

// App-local events exercise NSButton's tracking/action path without injecting global input.
func clickLocally(_ button: NSButton) {
    guard button.isEnabled, !button.isHiddenOrHasHiddenAncestor, let window = button.window else { return }
    let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
    func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    }
    NSApp.postEvent(event(.leftMouseUp), atStart: true)
    button.mouseDown(with: event(.leftMouseDown))
}

func rasterLatency(_ view: NSView) throws -> (layout: Double, paint: Double) {
    let start = ProcessInfo.processInfo.systemUptime
    view.layoutSubtreeIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
    let layout = ProcessInfo.processInfo.systemUptime
    view.cacheDisplay(in: view.bounds, to: bitmap)
    return (layout - start, ProcessInfo.processInfo.systemUptime - layout)
}
