import AppKit
import Darwin
import DesktopComposition
import NativeApp
import AppShell
import Sessions
@testable import HistoryUI
@testable import SessionUI

@MainActor func latencyChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    var samples: [[String: Any]] = []
    defer {
        let report: [String: Any] = ["scope": "local NSButton tracking, real composition, hidden window raster; no compositor claim",
            "samples": samples]
        try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: root.appendingPathComponent("interaction-latency.json"))
    }
    for count in [100, 1000] {
        let directory = root.appendingPathComponent("\(count)")
        try seedLatency(directory, count: count)
        let clock = Clock(), runtime = try NativeRuntime(directory: directory, clock: clock, service: CalendarServiceFake())
        let desktop = try DesktopApplication(runtime: runtime, clock: clock, engine: Engine(),
            factories: ShellAdapterFactories(pulse: { ShellTimerPulse() }))
        let host = ShellWindowController(host: desktop.shell)
        defer { desktop.shell.stop() }
        try desktop.start(); desktop.shell.view.layoutSubtreeIfNeeded()
        let originalRows = desktop.history.content.subviews.compactMap { $0 as? HistoryRow }
        for mode in ["stopwatch", "timer", "stopwatch", "timer"] {
            let button = find(mode == "timer" ? "Temporizador" : "Cronómetro", in: desktop.session)!
            let start = ProcessInfo.processInfo.systemUptime
            let cpu = Darwin.clock()
            clickLocally(button)
            let action = ProcessInfo.processInfo.systemUptime - start
            let paint = try rasterLatency(desktop.shell.view)
            samples.append(["records": count, "mode": mode, "actionMs": action * 1000,
                "layoutMs": paint.layout * 1000, "rasterMs": paint.paint * 1000,
                "cpuMs": Double(Darwin.clock() - cpu) / Double(CLOCKS_PER_SEC) * 1000,
                "inputToRasterMs": (action + paint.layout + paint.paint) * 1000])
            try check("\(count) real mode button commits \(mode)", runtime.sessions.snapshot().configuration.mode == mode)
            try check("\(count) settings-only interaction creates zero false effects", try runtime.document.pendingSessionEffects().isEmpty)
            try check("Hidden mode transition schedules no animation", desktop.session.modeHighlight.layer?.animationKeys()?.isEmpty != false)
            // A one-second stall watchdog catches the reproduced multi-second freeze; it is not a frame-rate target.
            try check("\(count) mode action has no one-second main-thread stall", action < 1)
        }
        try check("Hidden History is not rebuilt on mode changes", originalRows.allSatisfy { $0.superview != nil })
        desktop.shell.navigate(.history); desktop.history.layoutSubtreeIfNeeded()
        let row = desktop.history.content.subviews.compactMap { $0 as? HistoryRow }.first!
        let detail = row.subviews.first { $0.identifier?.rawValue.hasPrefix("details-") == true }!
        host.window.makeFirstResponder(detail)
        let offset = NSPoint(x: 0, y: 350)
        desktop.history.scroll.contentView.scroll(to: offset)
        desktop.refresh()
        try check("History refresh preserves focused row and scroll", host.window.firstResponder === detail
            && desktop.history.scroll.contentView.bounds.origin == offset && row.superview != nil)
        desktop.shell.navigate(.session)
        for title in ["50", "Empezar    ⌘ ↵", "Pausar", "Continuar", "Terminar", "Deshacer"] {
            clock.now += 2000; desktop.shell.view.layoutSubtreeIfNeeded()
            let start = ProcessInfo.processInfo.systemUptime
            clickLocally(find(title, in: desktop.session)!)
            let action = ProcessInfo.processInfo.systemUptime - start
            samples.append(["records": count, "action": title, "actionMs": action * 1000])
            try check("\(count) \(title) has no one-second main-thread stall", action < 1)
        }
        try check("Real lifecycle and Undo restore paused identity", runtime.sessions.snapshot().active?.phase == "paused"
            && runtime.sessions.records().count == count)
        try check("Latency fixture never presents or activates", !host.window.isVisible && !NSApp.isActive)
    }
}
