import AppKit
import Sessions
import SessionUI
import Infrastructure
@testable import AppShell

func hostChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("host"); try seed(directory)
    let clock = Clock(), store = FailingSessions(directory)
    let owner = try makeSessions(storage: store, clock: clock)
    let appearance = FailingAppearance(makeShellAppearanceStorage(directory: directory))
    let screen = try SessionScreen(commands: owner, reading: owner, dark: false, chrome: .shellOwned)
    let pulse = Pulse(), surface = Surface()
    var forcedSoundPauses = 0
    var refreshes = 0, themes: [Bool] = [], actions: [ShellAction] = [], sounds = 0
    let content = ShellContent(view: screen, refresh: { screen.refresh(); refreshes += 1 }, appearance: { themes.append($0) })
    let proxy = PublishingCommands(owner)
    let host = try ShellHost(commands: proxy, reading: owner, clock: clock, appearance: appearance,
        slots: ShellSlots(session: content, history: ShellContent(view: NSView()), calendar: ShellContent(view: NSView()),
            sound: ShellContent(view: NSView(), refresh: { sounds += 1 })),
        factories: ShellAdapterFactories(pulse: { pulse }, surfaces: { _ in [surface] }), action: { actions.append($0) })
    proxy.published = { [weak host] in host?.update(ShellStatus(phase: "running", clock: "", objective: "")) }
    let window = ShellWindowController(host: host)
    host.view.layoutSubtreeIfNeeded()
    try checks.expect("Host factories create no status item, pulse or visible window automatically", pulse.starts == 0 && surface.values.isEmpty && !window.window.isVisible)
    host.view.needsLayout = false
    host.view.sessionOverlayPresented = false
    try checks.expect("Equal session overlay assignment does not invalidate shell layout", !host.view.needsLayout)
    host.view.sessionOverlayPresented = true
    try checks.expect("Changed session overlay invalidates shell layout", host.view.needsLayout)
    host.view.sessionOverlayPresented = false
    host.soundPresentation = ShellSoundPresentation(source: "youtube", youtube: [ShellSoundChoice(id: "saved", title: "Guardada")])
    host.start(); host.start()
    try checks.expect("New notch receives saved library before any playback pulse", surface.sound == host.soundPresentation)
    try checks.expect("Ready shell has no idle timer", pulse.starts == 0)
    host.forceSoundPause = { forcedSoundPauses += 1 }
    host.objective = { "Primer recorrido" }
    try checks.expect("Local Command Return follows session intent", host.view.performKeyEquivalent(with: key("\r", window: window.window)))
    try checks.expect("Start reaches real Sessions owner", owner.snapshot().active?.objective == "Primer recorrido" && pulse.starts == 1)
    clock.now += 16000; pulse.callback?()
    try checks.expect("Single shell pulse checkpoints confirmed elapsed time", owner.snapshot().active?.checkpointAt != nil && owner.snapshot().elapsedMs == 16000)
    let before = refreshes, miniBefore = host.view.mini.title
    clock.now += 1000; pulse.callback?()
    try checks.expect("Inactive host throttles expensive session render without losing time", refreshes == before && owner.snapshot().elapsedMs == 17000 && host.view.mini.title == miniBefore)
    host.view.buttons[1].performClick(nil)
    try checks.expect("Real navigation button shows injected History without resizing", host.destination == .history && !host.view.mini.isHidden && window.window.contentView!.bounds.size == NSSize(width: 560, height: 660))
    host.view.mini.performClick(nil)
    try checks.expect("Mini clock returns to Session", host.destination == .session)
    host.view.music.performClick(nil)
    try checks.expect("Music action loads Sound slot without presenting a fixture window", sounds == 1 && host.view.soundPresented && host.slots.sound.view.superview === host.view.soundOverlay && !window.window.isVisible)
    host.view.performKeyEquivalent(with: key("3", window: window.window))
    try checks.expect("Local shortcut selects Calendar slot", host.destination == .calendar)
    host.view.performKeyEquivalent(with: key("d", window: window.window))
    try checks.expect("Distraction forwards through incoming session feature port", actions.contains(.distraction))
    try checks.expect("Text editing keeps its undo and session shortcuts", !host.handleKey(key("z", window: window.window), editingText: true) && !host.handleKey(key("\r", window: window.window), editingText: true))
    let saved = owner.snapshot().active
    let choice = host.makeOptionsMenu().items[0].submenu!.items[2]
    choice.target?.perform(choice.action, with: choice)
    try checks.expect("Appearance menu action persists only appearance and preserves session", host.appearance == .dark && themes.last == true && owner.snapshot().active == saved)
    appearance.fails = true; host.chooseAppearance(.light)
    try checks.expect("Appearance failure rolls back visible theme and announces retry", host.appearance == .dark && !host.view.notice.stringValue.isEmpty)
    appearance.fails = false
    var undone = false
    host.offerUndo("Eliminado", action: { undone = true }); host.view.undoButton.performClick(nil)
    try checks.expect("Notice Undo executes its actual handler once", undone && host.undoAction == nil)
    host.offerUndo("Caduca", action: { undone = false }); clock.now += 8000; host.pulse()
    try checks.expect("Undo expires on the single injected clock", host.undoAction == nil && host.view.undoButton.isHidden)
    store.fails = true
    try checks.expect("Failed close keeps app alive and does not acknowledge termination", !host.close() && window.shouldTerminate() == .terminateCancel)
    store.fails = false
    try checks.expect("Sleep pauses and persists before acknowledging lifecycle", host.suspend() && owner.snapshot().active?.phase == "paused" && forcedSoundPauses > 0)
    let paused = owner.snapshot().elapsedMs
    clock.now += 3600000; host.foreground()
    try checks.expect("Wake never resumes or counts suspension time", owner.snapshot().elapsedMs == paused && owner.snapshot().active?.phase == "paused")
    host.perform(.toggle); clock.now += 1000; host.perform(.finish)
    try checks.expect("Finish publishes native completion without another record owner", owner.records().count == 1 && host.presentation.phase == "finished" && host.presentation.statusTitle.hasPrefix("✓"))
    try checks.expect("Successful termination stops sole timer and surfaces", window.shouldTerminate() == .terminateNow && surface.stopped && pulse.callback == nil)
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("state.json"))) as! [String: Any]
    try checks.expect("Legacy settings and compensation envelope survive shell persistence", json["foreign"] as? String == "retained" && (json["calendarDeletions"] as? [[String: String]])?.first?["id"] == "keep")
    try checks.expect("All local actions keep fixture hidden and inactive", !window.window.isVisible && !NSApp.isActive)
}
