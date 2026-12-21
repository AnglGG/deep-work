import AppKit
import Sessions
import SessionUI
import Infrastructure
import MotionSystem
import QuartzCore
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
    try checks.expect("The main window draws in Display P3, the space the session dial renders its frames in",
        window.window.colorSpace?.cgColorSpace?.name == CGColorSpace.displayP3)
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
    let savedMotion = MotionSystem.Motion.policy
    MotionSystem.Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
    host.view.closeSound()
    host.view.select(.history)
    let stretch = host.view.selection.layer?.animation(forKey: "selection") as? CAAnimationGroup
    try checks.expect("Navigation capsule stretches to the chosen tab while the content enters",
        stretch != nil && host.view.slots.history.view.layer?.animation(forKey: MotionSystem.Motion.revealKey) != nil
        && host.view.buttons.allSatisfy { !$0.drawsSelection })
    host.view.select(.history)
    try checks.expect("Selecting the tab already shown keeps its entrance",
        host.view.slots.history.view.layer?.animation(forKey: MotionSystem.Motion.revealKey) != nil)
    host.view.select(.session)
    let entering = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 20)); host.slots.session.view.addSubview(entering)
    MotionSystem.Motion.reveal(entering, delay: 0.3)
    host.view.select(.history)
    try checks.expect("Leaving a screen settles the entrances still running in it", entering.layer?.animation(forKey: MotionSystem.Motion.revealKey) == nil)
    entering.removeFromSuperview(); host.view.select(.session)
    host.view.showSound()
    let sound = host.view.soundOverlay.layer?.animation(forKey: MotionSystem.Motion.revealKey) as? CAAnimationGroup
    try checks.expect("Sound panel grows out of Music with final model opacity", sound != nil && host.view.soundOverlay.alphaValue == 1
        && sound?.animations?.contains { ($0 as? CAPropertyAnimation)?.keyPath == "transform" } == true)
    // Open → close → reopen mid-flight: each fade continues from what is drawn, never from a jump.
    func spin(_ seconds: Double) { CATransaction.flush(); RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
    func parts(_ layer: CALayer?) -> [String: CABasicAnimation] {
        let group = layer?.animation(forKey: MotionSystem.Motion.fadeKey) as? CAAnimationGroup
        return Dictionary((group?.animations ?? []).compactMap { $0 as? CABasicAnimation }.map { ($0.keyPath ?? "", $0) }, uniquingKeysWith: { a, _ in a })
    }
    // Poll in small steps so a loaded machine still samples a frame that is genuinely mid-entrance.
    func drawnOffset() -> Bool {
        host.view.soundOverlay.layer?.presentation().map { !CATransform3DIsIdentity($0.transform) } == true
    }
    var moving = false
    for _ in 0..<20 where !moving { spin(0.005); moving = drawnOffset() }
    host.view.transition(host.view.soundOverlay, to: 0, duration: 0.4) // long enough to stay mid-fade on a loaded machine
    let closing = parts(host.view.soundOverlay.layer)
    let held = (closing["transform"]?.fromValue as? NSValue)?.caTransform3DValue
    try checks.expect("Closing during the entrance hands over to a single fade", host.view.soundOverlay.layer?.animation(forKey: MotionSystem.Motion.revealKey) == nil
        && host.view.soundOverlay.alphaValue == 0 && closing["opacity"] != nil)
    try checks.expect("Closing mid-entrance holds the drawn offset, with no live blur",
        moving && held.map { !CATransform3DIsIdentity($0) } == true && closing["transform"]?.toValue as? NSValue == closing["transform"]?.fromValue as? NSValue
        && host.view.soundOverlay.contentFilters.isEmpty)
    spin(0.02)
    spin(0.01)
    host.view.transition(host.view.soundOverlay, to: 1, duration: 0.14)
    let reopening = parts(host.view.soundOverlay.layer)
    let reopenFrom = (reopening["opacity"]?.fromValue as? NSNumber)?.doubleValue ?? -1
    try checks.expect("Reopening mid-close fades up from the drawn opacity and glides the offset home",
        reopenFrom > 0 && reopenFrom < 1 && host.view.soundOverlay.alphaValue == 1
        && reopening["transform"].map { ($0.toValue as? NSValue).map { CATransform3DIsIdentity($0.caTransform3DValue) } == true } == true)
    MotionSystem.Motion.settle(host.view)
    try checks.expect("Settling ends a handed-over fade at once (Reduce Motion, minimise, leaving)",
        host.view.soundOverlay.layer?.animation(forKey: MotionSystem.Motion.fadeKey) == nil && host.view.soundOverlay.contentFilters.isEmpty)
    host.view.transition(host.view.soundOverlay, to: 1, duration: 0.14)
    spin(0.3)
    try checks.expect("The handed-over blur is removed once the fade completes", host.view.soundOverlay.contentFilters.isEmpty)
    host.view.closeSound()
    try checks.expect("Closing the sound panel clears its entrance and blur", host.view.soundOverlay.isHidden
        && host.view.soundOverlay.layer?.animation(forKey: MotionSystem.Motion.revealKey) == nil && host.view.soundOverlay.contentFilters.isEmpty)
    host.view.finishSoundDismissal(generation: host.view.soundGeneration)
    // Opened and closed in one turn (a double press): the panel was never drawn, so its close cannot flash it in.
    // (The test window is never shown, so closeSound would end at once; drive the fade it starts directly.)
    host.view.showSound(); host.view.transition(host.view.soundOverlay, to: 0, duration: 0.1)
    let unseenClose = ((host.view.soundOverlay.layer?.animation(forKey: MotionSystem.Motion.fadeKey) as? CAAnimationGroup)?.animations?
        .compactMap { $0 as? CABasicAnimation }.first { $0.keyPath == "opacity" }?.fromValue as? NSNumber)?.floatValue
    try checks.expect("Closing the sound panel before its first frame never shows it", unseenClose == 0)
    host.view.closeSound()
    MotionSystem.Motion.policy = savedMotion
    host.view.finishSoundDismissal(generation: host.view.soundGeneration)
    host.view.showSound()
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
    host.settingsTitle = "Ajustes…"
    try checks.expect("The settings menu item uses the host's title", host.makeOptionsMenu().items.contains { $0.title == "Ajustes…" }
        && host.makeMenu().items[0].submenu!.items.contains { $0.title == "Ajustes…" && $0.keyEquivalent == "," })
    host.settingsTitle = "Calendario…"
    store.fails = true
    try checks.expect("Failed close keeps app alive and does not acknowledge termination", !host.close() && window.shouldTerminate() == .terminateCancel)
    store.fails = false
    try checks.expect("Sleep pauses and persists before acknowledging lifecycle", host.suspend() && owner.snapshot().active?.phase == "paused" && forcedSoundPauses > 0)
    let paused = owner.snapshot().elapsedMs
    clock.now += 3600000; host.foreground()
    try checks.expect("Wake never resumes or counts suspension time", owner.snapshot().elapsedMs == paused && owner.snapshot().active?.phase == "paused")
    host.perform(.toggle); host.perform(.rest)
    let resting = host.presentation
    clock.now += 60000; host.refresh()
    try checks.expect("«Descanso» pauses through the session commands and counts the break down in the notch",
        owner.snapshot().active?.phase == "paused" && resting.rest == "quedan 5:00" && host.presentation.rest == "quedan 4:00"
            && host.presentation.progress.contains(" de ") && host.presentation.progressMinutes.hasSuffix(" min"))
    clock.now += 4 * 60000 + 1; host.pulse()
    try checks.expect("An elapsed break clears its deadline and pulse while leaving the session paused with resume available",
        host.restUntil == nil && host.presentation.rest == nil && owner.snapshot().active?.phase == "paused"
            && host.presentation.phase == "paused" && pulse.callback == nil && owner.snapshot().elapsedMs == paused)
    host.perform(.toggle)
    try checks.expect("«Seguir» ends the break", owner.snapshot().active?.phase == "running" && host.presentation.rest == nil)
    clock.now += 1000; host.perform(.finish)
    try checks.expect("Finish publishes native completion without another record owner", owner.records().count == 1 && host.presentation.phase == "finished")
    try checks.expect("Successful termination stops sole timer and surfaces", window.shouldTerminate() == .terminateNow && surface.stopped && pulse.callback == nil)
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("state.json"))) as! [String: Any]
    try checks.expect("Legacy settings and compensation envelope survive shell persistence", json["foreign"] as? String == "retained" && (json["calendarDeletions"] as? [[String: String]])?.first?["id"] == "keep")
    let singleSession = NSView(), singleHistory = NSView(), singleCalendar = NSView()
    let singleHost = try ShellHost(commands: proxy, reading: owner, clock: clock, appearance: appearance,
        slots: ShellSlots(session: ShellContent(view: singleSession), history: ShellContent(view: singleHistory),
            calendar: ShellContent(view: singleCalendar), sound: ShellContent(view: NSView())),
        factories: ShellAdapterFactories(pulse: { Pulse() }, surfaces: { _ in [] }))
    singleHost.singleScreen = true
    let singleWindow = ShellWindowController(host: singleHost)
    try checks.expect("Single-screen organizer uses sRGB backing stores and unmounts unused legacy views",
        singleWindow.window.colorSpace?.cgColorSpace?.name == CGColorSpace.sRGB
            && singleSession.superview == nil && singleHistory.superview == nil
            && singleHost.view.header.superview == nil && singleHost.view.soundOverlay.superview == nil
            && singleCalendar.superview === singleHost.view)
    try checks.expect("All local actions keep fixture hidden and inactive", !window.window.isVisible && !singleWindow.window.isVisible && !NSApp.isActive)
}
