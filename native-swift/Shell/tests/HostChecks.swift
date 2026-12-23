import AppKit
import Sessions
import Infrastructure
@testable import AppShell

func hostChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("host"); try seed(directory)
    let clock = Clock(), store = FailingSessions(directory)
    let owner = try makeSessions(storage: store, clock: clock)
    let pulse = Pulse(), surface = Surface(), screen = NSView()
    var ticks = 0
    let host = try ShellHost(commands: owner, reading: owner, clock: clock,
        content: ShellContent(view: screen, tick: { ticks += 1 }),
        factories: ShellAdapterFactories(pulse: { pulse }, surfaces: { _ in [surface] }))
    let window = ShellWindowController(host: host)
    host.view.layoutSubtreeIfNeeded()
    try checks.expect("The content fills a window with sRGB backing stores (half the memory of a P3 one)",
        window.window.colorSpace?.cgColorSpace?.name == CGColorSpace.sRGB && screen.superview === host.view && screen.frame == host.view.bounds)
    try checks.expect("Host factories create no status item, pulse or visible window automatically", pulse.starts == 0 && surface.values.isEmpty && !window.window.isVisible)
    host.start(); host.start()
    try checks.expect("Ready shell has no idle timer", pulse.starts == 0)
    try checks.expect("Local Command Return follows session intent", host.view.performKeyEquivalent(with: key("\r", window: window.window)))
    try checks.expect("Start reaches real Sessions owner", owner.snapshot().active != nil && pulse.starts == 1)
    clock.now += 16000; pulse.callback?()
    try checks.expect("Single shell pulse checkpoints confirmed elapsed time", owner.snapshot().active?.checkpointAt != nil && owner.snapshot().elapsedMs == 16000)
    let before = ticks
    clock.now += 1000; pulse.callback?()
    try checks.expect("Inactive host throttles the content's render without losing time", ticks == before && owner.snapshot().elapsedMs == 17000)
    try checks.expect("Text editing keeps its undo and session shortcuts", !host.handleKey(key("z", window: window.window), editingText: true) && !host.handleKey(key("\r", window: window.window), editingText: true))
    var undone = false
    for text in ["Hecha en Todoist.", "Bloque movido.", "Bloque creado en Google Calendar."] {
        host.offerUndo(text, action: {}); host.view.layoutSubtreeIfNeeded()
        try checks.expect("The notice is read whole: \(text)", host.view.notice.cell!.expansionFrame(withFrame: host.view.notice.bounds, in: host.view.notice).isEmpty)
    }
    host.offerUndo("Eliminado", action: { undone = true }); host.view.undoButton.performClick(nil)
    try checks.expect("Notice Undo executes its actual handler once", undone && host.undoAction == nil)
    host.offerUndo("Caduca", action: { undone = false }); clock.now += 8000; host.pulse()
    try checks.expect("Undo expires on the single injected clock", host.undoAction == nil && host.view.undoButton.isHidden)
    host.handleKey(key("z", window: window.window))
    try checks.expect("⌘Z still takes back the last change once its notice is gone", !undone && host.view.notice.stringValue == "Deshecho: Caduca")
    host.handleKey(key("z", window: window.window))
    host.forgetUndo()
    var order: [String] = []
    for name in ["A", "B", "C"] { host.offerUndo(name) { order.append(name) } }
    host.handleKey(key("z", window: window.window, flags: [.command, .shift]))
    try checks.expect("⇧⌘Z undoes nothing", order.isEmpty)
    for _ in 0..<3 { host.handleKey(key("z", window: window.window)) }
    try checks.expect("⌘Z again and again goes back in the order things were done", order == ["C", "B", "A"])
    host.handleKey(key("z", window: window.window))
    try checks.expect("With nothing left to undo it says so plainly", host.view.notice.stringValue == "No hay nada que deshacer.")
    var heard: [String] = []; NotchAnnouncer.heard = { heard.append($0) }
    host.notify("Movido."); host.notify("")
    NotchAnnouncer.heard = nil
    try checks.expect("VoiceOver hears each notice, and not its going", heard == ["Movido."])
    host.offerUndo("Antes") { order.append("Antes") }; host.offerUndo("Último") { throw CocoaError(.fileWriteUnknown) }
    host.handleKey(key("z", window: window.window)); let refused = host.view.notice.stringValue
    host.handleKey(key("z", window: window.window))
    try checks.expect("What can no longer be undone is said and never jumped over", refused.hasPrefix("No se ha podido deshacer.") && !order.contains("Antes"))
    order = []; host.forgetUndo()
    let waiting = host.holdUndo(); host.offerUndo("Antes") { order.append("Antes") }
    host.handleKey(key("z", window: window.window)); host.handleKey(key("z", window: window.window))
    try checks.expect("A change not written yet is not jumped over", order == ["Antes"] && host.view.notice.stringValue == "Aún se está guardando. Prueba en un momento.")
    host.forgetUndo(); host.offerUndo("Después") { order.append("Después") }; host.offerUndo("Tarde", id: waiting) { order.append("Tarde") }
    try checks.expect("An answer later than a forgotten order is said without a button", host.view.notice.stringValue == "Tarde" && host.view.undoButton.isHidden)
    host.handleKey(key("z", window: window.window)); host.handleKey(key("z", window: window.window))
    try checks.expect("…and never comes back before what was done since", order == ["Antes", "Después"])
    order = []; host.forgetUndo()
    let series = host.holdUndo(); host.offerUndo("Después") { order.append("Después") }; host.blockUndo("La serie no vuelve.", id: series)
    host.handleKey(key("z", window: window.window)); host.handleKey(key("z", window: window.window))
    try checks.expect("A change with no way back stays where it was made", order == ["Después"] && host.view.notice.stringValue == "No se ha podido deshacer. La serie no vuelve.")
    host.notify("")
    var marked = 0
    host.offer("Sesión terminada", button: "Marcar hecha", action: { marked += 1 })
    host.view.layoutSubtreeIfNeeded()
    try checks.expect("An offered action titles the notice button with what it does",
        host.view.undoButton.title == "Marcar hecha" && !host.view.undoButton.isHidden && host.view.undoButton.frame.width >= 76)
    _ = host.handleKey(key("z", window: window.window))
    try checks.expect("⌘Z never runs an offered action that is not undo", marked == 0 && host.undoAction != nil)
    host.view.undoButton.performClick(nil)
    try checks.expect("The offered button runs its action once", marked == 1 && host.undoAction == nil)
    host.offerUndo("Otra", action: {})
    try checks.expect("A later undo notice restores the «Deshacer» title", host.view.undoButton.title == "Deshacer")
    host.notify("")
    try checks.expect("⌘K stays unhandled without a command panel", !host.handleKey(key("k", window: window.window)))
    var commandK = 0; host.onCommandK = { commandK += 1 }
    try checks.expect("⌘K opens the content's command panel", host.handleKey(key("k", window: window.window)) && commandK == 1)
    host.onCommandK = nil
    store.fails = true
    try checks.expect("Failed close keeps app alive and does not acknowledge termination", !host.close() && window.shouldTerminate() == .terminateCancel)
    store.fails = false
    try checks.expect("Sleep pauses and persists before acknowledging lifecycle", host.suspend() && owner.snapshot().active?.phase == "paused")
    let paused = owner.snapshot().elapsedMs
    clock.now += 3600000; host.foreground()
    try checks.expect("Wake never resumes or counts suspension time", owner.snapshot().elapsedMs == paused && owner.snapshot().active?.phase == "paused")
    host.perform(.toggle)
    try checks.expect("Resuming after the sleep keeps the session", owner.snapshot().active?.phase == "running" && host.presentation.progress.contains(" de "))
    clock.now += 1000; host.perform(.finish)
    try checks.expect("Finish publishes native completion without another record owner", owner.records().count == 1 && host.presentation.phase == "finished")
    try checks.expect("Successful termination stops sole timer and surfaces", window.shouldTerminate() == .terminateNow && surface.stopped && pulse.callback == nil)
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("state.json"))) as! [String: Any]
    try checks.expect("Legacy settings and compensation envelope survive shell persistence", json["foreign"] as? String == "retained" && (json["calendarDeletions"] as? [[String: String]])?.first?["id"] == "keep")
    try checks.expect("All local actions keep fixture hidden and inactive", !window.window.isVisible && !NSApp.isActive)
}
