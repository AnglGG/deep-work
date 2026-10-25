import AppKit
import DesktopComposition
import NativeApp
import AppShell
import Sessions
@testable import SessionUI
@testable import AppShell

@MainActor func visibleLatencyChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let directory = root.appendingPathComponent("state")
    try seedLatency(directory, count: 1000)
    let clock = Clock(), service = CalendarServiceFake()
    let runtime = try NativeRuntime(directory: directory, clock: clock, service: service)
    let desktop = try DesktopApplication(runtime: runtime, clock: clock, engine: Engine(),
        factories: ShellAdapterFactories(pulse: { ShellTimerPulse() }))
    let panel = LatencyPanel(contentRect: NSRect(x: 24, y: 24, width: 560, height: 660),
        styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.title = "Deep Work · fixture aislada"; panel.isFloatingPanel = false; panel.hidesOnDeactivate = false
    panel.contentView = desktop.shell.view; panel.isReleasedWhenClosed = false
    if let screen = NSScreen.main { panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - 584, y: screen.visibleFrame.minY + 24)) }
    let probe = MotionProbe(session: desktop.session)
    defer { probe.stop(); desktop.shell.stop(); panel.orderOut(nil) }
    DispatchQueue.global().asyncAfter(deadline: .now() + 45) { exit(74) }
    desktop.shell.windowVisible = true; desktop.shell.applicationActive = true
    try desktop.start(); panel.orderFrontRegardless()
    var variants: [[String: Any]] = []
    for compact in [false, true] { for dark in [false, true] {
        let name = "\(dark ? "dark" : "light")-\(compact ? 420 : 560)"
        panel.setContentSize(NSSize(width: compact ? 420 : 560, height: compact ? 520 : 660))
        desktop.shell.chooseAppearance(dark ? .dark : .light)
        desktop.session.selectMode("timer"); desktop.shell.view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.24))
        probe.samples = []; probe.start(panel)
        let handler = probe.measure("stopwatch") { clickLocally(find("Cronómetro", in: desktop.session)!) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.04))
        _ = probe.measure("timer") { clickLocally(find("Temporizador", in: desktop.session)!) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.04))
        _ = probe.measure("stopwatch") { clickLocally(find("Cronómetro", in: desktop.session)!) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.26))
        probe.stop()
        try check(name + " rapid reversal settles on confirmed final mode", desktop.session.sessionMode == "stopwatch"
            && desktop.session.modeHighlight.layer?.animation(forKey: "selection") == nil)
        try check(name + " display-link observes intermediate capsule positions", probe.samples.contains {
            abs(($0["capsuleX"] as! Double) - ($0["targetX"] as! Double)) > 1 })
        var captured = false
        for mode in ["timer", "stopwatch"] {
            clickLocally(find(mode == "timer" ? "Temporizador" : "Cronómetro", in: desktop.session)!)
            for (index, delay) in [0.01, 0.06, 0.2].enumerated() {
                RunLoop.current.run(until: Date().addingTimeInterval(delay))
                captured = try captureFixtureWindow(panel, to: root.appendingPathComponent(name + "-\(mode)-\(index).png")) || captured
            }
        }
        variants.append(["name": name, "handlerMs": handler, "actions": probe.actions,
            "frames": probe.samples, "windowCapture": captured])
        desktop.session.modeHighlight.reduceMotion = { true }; desktop.shell.view.reduceMotion = { true }
        clickLocally(find("Temporizador", in: desktop.session)!)
        try check(name + " reduced motion has no capsule movement", desktop.session.modeHighlight.layer?.animation(forKey: "selection") == nil)
        desktop.session.modeHighlight.reduceMotion = { false }; desktop.shell.view.reduceMotion = { false }
        if !compact && !dark { try visibleInteractionChecks(desktop, panel, clock, service, root, check) }
        clickLocally(find("♪ Música      ⌄", in: desktop.shell.view)!)
        desktop.shell.view.closeSound()
        clickLocally(find("♪ Música      ⌄", in: desktop.shell.view)!)
        RunLoop.current.run(until: Date().addingTimeInterval(0.18))
        try check(name + " interrupted panel dismissal cannot hide reopened panel", desktop.shell.view.soundPresented)
        desktop.shell.view.closeSound()
        for target in [ShellDestination.history, .calendar, .session, .history, .session] { desktop.shell.navigate(target) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        try check(name + " rapid navigation remains operable", desktop.shell.destination == .session && !NSApp.isActive && !panel.isKeyWindow)
    } }
    try JSONSerialization.data(withJSONObject: ["scope": "visible nonactivating isolated panel; CADisplayLink callbacks and Core Animation presentation positions, not GPU frame presentation counts",
        "variants": variants], options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent("visible-latency.json"))
}
