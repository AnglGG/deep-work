import AppKit
import QuartzCore
@testable import SessionUI
@testable import AppShell

@MainActor final class MotionProbe: NSObject {
    let session: SessionScreen
    var link: CADisplayLink?
    var samples: [[String: Any]] = []
    var actions: [[String: Any]] = []
    var began = ProcessInfo.processInfo.systemUptime
    var observedButton: NSButton?
    init(session: SessionScreen) { self.session = session }
    func start(_ window: NSWindow) {
        began = ProcessInfo.processInfo.systemUptime
        actions = []
        link = window.displayLink(target: self, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
    }
    func stop() { link?.invalidate(); link = nil }
    func measure(_ name: String, action: () -> Void) -> Double {
        let start = ProcessInfo.processInfo.systemUptime
        action()
        let end = ProcessInfo.processInfo.systemUptime
        actions.append(["name": name, "startMs": (start - began) * 1000, "endMs": (end - began) * 1000])
        return (end - start) * 1000
    }
    @objc func frame(_ link: CADisplayLink) {
        let layer = session.modeHighlight.layer
        samples.append(["elapsedMs": (ProcessInfo.processInfo.systemUptime - began) * 1000,
            "displayTimestamp": link.timestamp, "targetTimestamp": link.targetTimestamp,
            "capsuleX": Double(layer?.presentation()?.position.x ?? layer?.position.x ?? 0),
            "targetX": Double(layer?.position.x ?? 0), "highlighted": observedButton?.isHighlighted ?? false,
            "mode": session.sessionMode])
    }
}

// This fixture is explicitly opt-in; the ordinary verification runner remains fully hidden.
final class LatencyPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor func captureFixtureWindow(_ window: NSWindow, to path: URL) throws -> Bool {
    if CommandLine.arguments.contains("--no-window-captures") { return false }
    guard CGPreflightScreenCaptureAccess() else { return false }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    process.arguments = ["-x", "-o", "-l", String(window.windowNumber), path.path]
    try process.run(); process.waitUntilExit()
    return process.terminationStatus == 0
}
