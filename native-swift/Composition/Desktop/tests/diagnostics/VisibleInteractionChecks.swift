import AppKit
import DesktopComposition
import Sessions
import CalendarDomain
@testable import SessionUI
@testable import AppShell

@MainActor func visibleInteractionChecks(_ desktop: DesktopApplication, _ panel: NSWindow,
    _ clock: Clock, _ service: CalendarServiceFake, _ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let probe = MotionProbe(session: desktop.session), button = find("Cronómetro", in: desktop.session)!
    desktop.session.selectMode("timer"); probe.observedButton = button; probe.start(panel)
    let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
    func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 1)!
    }
    var uncommittedWhilePressed = false
    let release = Timer(timeInterval: 0.08, repeats: false) { _ in
        MainActor.assumeIsolated {
            uncommittedWhilePressed = desktop.session.sessionMode == "timer"
            NSApp.postEvent(event(.leftMouseUp), atStart: true)
        }
    }
    RunLoop.main.add(release, forMode: .common)
    button.mouseDown(with: event(.leftMouseDown))
    RunLoop.current.run(until: Date().addingTimeInterval(0.24)); probe.stop()
    let pressFrames = probe.samples
    try check("Visible press gives feedback before durable mode selection", uncommittedWhilePressed
        && pressFrames.contains { $0["highlighted"] as? Bool == true } && desktop.session.sessionMode == "stopwatch")
    desktop.session.selectMode("timer")
    clickLocally(find("Editar minutos", in: desktop.session)!)
    let dial = desktop.session.dial
    dial.feedback = { _ in }; dial.editor.stringValue = "37"
    guard let editor = dial.editor.currentEditor() as? NSTextView else { throw NSError(domain: "Native field editor missing", code: 1) }
    editor.keyDown(with: localKey("\r", panel))
    try check("Visible native editor Return commits exact duration", desktop.session.durationMinutes == 37 && dial.editor.isHidden)
    probe.samples = []; probe.start(panel)
    dial.reduceMotion = false
    dial.mouseDown(with: ringEvent(.leftMouseDown, 70, dial))
    dial.mouseDragged(with: ringEvent(.leftMouseDragged, 74, dial))
    dial.mouseUp(with: ringEvent(.leftMouseUp, 74, dial))
    RunLoop.current.run(until: Date().addingTimeInterval(0.25)); probe.stop()
    let dialFrames = probe.samples
    try check("Visible dial settles without leaving work queued", dial.motion == nil && dial.angle == Double(dial.minutes * 2))
    dial.reduceMotion = true
    dial.mouseDown(with: ringEvent(.leftMouseDown, 70, dial)); dial.mouseDragged(with: ringEvent(.leftMouseDragged, 74, dial))
    dial.mouseUp(with: ringEvent(.leftMouseUp, 74, dial))
    try check("Reduced-motion dial settles immediately", dial.motion == nil)
    dial.reduceMotion = false
    clickLocally(find("Empezar    ⌘ ↵", in: desktop.session)!)
    clock.now += 2000; probe.samples = []; probe.start(panel)
    RunLoop.current.run(until: Date().addingTimeInterval(1.1)); probe.stop()
    let pulseFrames = probe.samples
    try check("Real Shell timer refreshes visible active session", desktop.session.dial.active && !pulseFrames.isEmpty)
    for title in ["Pausar", "Continuar", "Terminar", "Deshacer", "Terminar"] {
        clock.now += 1000; desktop.shell.view.layoutSubtreeIfNeeded(); clickLocally(find(title, in: desktop.session)!)
    }
    try check("Visible finish feedback follows durable record", desktop.runtime.sessions.snapshot().active == nil
        && desktop.session.message == "Guardado" && desktop.runtime.sessions.records().count == 1001)
    let file = root.appendingPathComponent("state/state.json"), backup = root.appendingPathComponent("state/confirmed.json")
    try FileManager.default.moveItem(at: file, to: backup)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    defer { if FileManager.default.fileExists(atPath: backup.path) {
        try? FileManager.default.removeItem(at: file); try? FileManager.default.moveItem(at: backup, to: file)
    } }
    clickLocally(find("Cronómetro", in: desktop.session)!)
    try check("Visible failed configuration keeps confirmed mode and honest error", desktop.session.sessionMode == "timer"
        && desktop.session.message == "No se ha podido guardar. Mantén la app abierta.")
    _ = try captureFixtureWindow(panel, to: root.appendingPathComponent("visible-durable-error.png"))
    try FileManager.default.removeItem(at: file); try FileManager.default.moveItem(at: backup, to: file)
    service.events = [CalendarEvent(eventID: "fixture-agenda", calendarID: "work", title: "Bloque de prueba",
        start: CalendarDates.text(Date(timeIntervalSince1970: clock.now / 1000 + 1800)),
        end: CalendarDates.text(Date(timeIntervalSince1970: clock.now / 1000 + 3600)))]
    try desktop.runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
    desktop.runtime.calendar.refresh(); desktop.shell.perform(.agenda)
    desktop.session.layoutSubtreeIfNeeded()
    try check("Calendar shortcut reveals chosen blocks without duplicate Agenda", desktop.shell.destination == .calendar && desktop.session.contextFooter == nil)
    try check("Mode capsule keeps the same region as its option", desktop.session.modeHighlight.superview === desktop.session.buttons["timer"]?.superview
        && desktop.session.modeHighlight.frame == desktop.session.buttons["timer"]?.frame)
    desktop.shell.navigate(.session)
    try desktop.runtime.calendar.configure(enabled: false, destination: "work", visibleIDs: ["work"])
    try JSONSerialization.data(withJSONObject: ["press": pressFrames, "dial": dialFrames, "pulse": pulseFrames], options: [.prettyPrinted, .sortedKeys])
        .write(to: root.appendingPathComponent("visible-interactions.json"))
}
