import AppKit
import Sessions
@testable import AppShell

private final class Round8PreferencesFixture: ShellNotchPreferences { var notchEnabled = true }

/// Audit round 8 of the notch. 1: `SystemNotchSurface.finishOverride`: the notch's «Terminar bloque» calls it instead of
/// sending `.finish` (the host neither finishes the session nor shows its window); nil keeps `.finish`. 2: Bloque switches
/// to a pending row (a click on its title, S on its focused circle, VoiceOver's «Cambiar a esta tarea»), never to a done
/// row or the active one. 3: with «Hechas» folded, a completion waiting for its answer stays among the open rows with its
/// saving cue and moves under «Hechas» on its answer; the folded header counts queued rows («· 1 pendiente de
/// sincronizar»). 4: a later plain answer with the queued state confirms it (the note goes); a newer press keeps waiting.
/// 5: a done row's details at 0.5. Frames go to the run directory as notch-ronda8-*.png.
func notchRound8Checks(_ root: URL, _ checks: Checks) throws {
    var running = ShellPresentation(phase: "running", clock: "32:10", objective: "Bloque de Budgy · pagos", worked: "27 min", mode: "timer", today: "Hoy 2 h 10")
    running.progress = "27:50 de 60:00"; running.fraction = 27.8 / 60; running.planned = "60 min"
    var completed: [String] = [], switched: [String] = [], announced: [String] = []
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 520), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = NSView(frame: window.contentLayoutRect)
    NotchKeyboard.keyOverride = { $0 === window }
    NotchAnnouncer.heard = { announced.append($0) }
    let spinAngle = NotchCheck.spinAngle, reduceMotion = NotchCheck.reduceMotion
    NotchCheck.spinAngle = { .pi / 3 }; NotchCheck.reduceMotion = { false }
    defer { NotchKeyboard.keyOverride = nil; NotchAnnouncer.heard = nil; NotchCheck.spinAngle = spinAngle; NotchCheck.reduceMotion = reduceMotion }
    let green = NSColor(srgbRed: 0.37, green: 0.84, blue: 0.63, alpha: 1), violet = NSColor(srgbRed: 0.61, green: 0.55, blue: 1, alpha: 1)
    let stripe = ShellNotchTask(id: "t1", title: "Conectar pagos con Stripe", detail: "Budgy · Todoist", done: false, tint: green)
    let copy = ShellNotchTask(id: "t2", title: "Revisar el copy de precios", detail: "Budgy · Todoist", done: false, tint: green)
    let landing = ShellNotchTask(id: "t3", title: "Maquetar la landing", detail: "CutMax · Notion", done: false, tint: violet)
    let changelog = ShellNotchTask(id: "t6", title: "Escribir el changelog", detail: "Budgy · Todoist", done: true, tint: green)
    var feed = ShellNotchFeed()
    feed.activeTaskID = "t1"; feed.blockTask = stripe.title; feed.nextBlock = "16:00 · Escribir memoria"; feed.canCreate = false
    feed.switchTitle = "Cambiar a esta tarea"
    feed.blockTasks = [stripe, copy, landing, changelog]
    feed.tasks = [stripe, copy, landing, ShellNotchTask(id: "t4", title: "Responder a Lucía", detail: "Personal · Todoist", done: false, tint: green),
        ShellNotchTask(id: "t5", title: "Enviar la factura de noviembre", detail: "Personal · Todoist", done: false, tint: green)]
    var switchEnabled = true
    func makeView(_ tab: ShellNotchTab = .block) -> ShellNotchView {
        var state = ShellNotchState(notchWidth: 185, notchHeight: 32, presentation: running)
        state.tabsEnabled = true; state.tab = tab; state.hover(true)
        var events = ShellNotchEvents()
        events.complete = { completed.append($0) }; events.extend = {}; events.discard = {}; events.delete = { _ in }
        events.switchTask = switchEnabled ? { switched.append($0) } : nil
        let view = ShellNotchView(state: state) { _ in }
        view.events = events
        window.contentView!.subviews.forEach { $0.removeFromSuperview() }
        window.contentView!.addSubview(view)
        view.feed = feed
        return view
    }
    var view = makeView()
    func resize() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded(); view.layout() }
    resize()
    func press(_ characters: String, code: UInt16) {
        (window.firstResponder as NSResponder?)?.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
        resize()
    }
    func drawnTexts(_ target: NSView) -> [String] {
        var drawn: [String] = []
        NotchText.drawn = { drawn.append($0) }
        defer { NotchText.drawn = nil }
        let rep = target.bitmapImageRepForCachingDisplay(in: target.bounds)!
        target.cacheDisplay(in: target.bounds, to: rep)
        return drawn
    }
    func blockCircle(_ id: String) -> NotchCheck? { view.blockChecks.first { !$0.isHidden && $0.taskID == id } }
    func circle(_ id: String) -> NotchCheck? { view.tasksView?.circles.first { $0.taskID == id } }
    func blockIndex(_ id: String) -> Int? { view.blockList?.rows.entries.firstIndex { $0.task.id == id } }
    func actions(_ check: NotchCheck?) -> [String] { check?.accessibilityCustomActions()?.map(\.name) ?? [] }
    func perform(_ name: String, on check: NotchCheck?) -> Bool { check?.accessibilityCustomActions()?.first { $0.name == name }?.handler?() ?? false }
    /// A click on Bloque's row `id` at `x` (rows' coordinates), sent as the window would: to the view under the point.
    @discardableResult func clickBlockRow(_ id: String, x: CGFloat = 80) -> NSView? {
        guard let rows = view.blockList?.rows, let index = blockIndex(id) else { return nil }
        let point = NSPoint(x: x, y: rows.rowTop(index) + 12)
        let target = view.hitTest(window.contentView!.convert(point, from: rows))
        let event = NSEvent.mouseEvent(with: .leftMouseDown, location: rows.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        // A control's mouseDown would start its own tracking loop: only the hit is looked at.
        if !(target is NSControl) { target?.mouseDown(with: event) }
        resize()
        return target
    }

    // 2. Bloque: switching to a pending row.
    let rows = view.blockList!.rows
    try checks.expect("Bloque: the pending rows other than the active one are switchable; the active and the done rows are not (\(rows.entries.map { "\($0.task.id):\($0.switchable)" }))",
        rows.entries.map(\.task.id) == ["t1", "t2", "t3", "t6"] && rows.entries.map(\.switchable) == [false, true, true, false])
    let hit = clickBlockRow("t2")
    try checks.expect("A click on «Revisar el copy de precios»'s title reaches the rows and switches the block to it, once, completing nothing",
        hit === rows && switched == ["t2"] && completed.isEmpty)
    clickBlockRow("t1"); clickBlockRow("t6")
    try checks.expect("A click on the active row's title or a done row's switches nothing", switched == ["t2"] && completed.isEmpty)
    let circleHit = clickBlockRow("t3", x: 11)
    try checks.expect("A click on a row's circle is its circle's (no switch)", circleHit is NotchCheck && switched == ["t2"])
    completed = []
    rows.hover(at: NSPoint(x: 80, y: rows.rowTop(blockIndex("t3")!) + 12))
    try checks.expect("The pointer over a switchable row highlights it: a wash, the switch symbol, its tooltip «Cambiar a esta tarea»; the title gives way",
        rows.highlighted(blockIndex("t3")!) && rows.toolTip == "Cambiar a esta tarea"
            && rows.layout(blockIndex("t3")!).titleRect.width == rows.titleRect(blockIndex("t3")!).width - NotchBlockRows.switchRoom)
    rows.hover(at: NSPoint(x: 80, y: rows.rowTop(blockIndex("t1")!) + 12))
    try checks.expect("…the active row never highlights", rows.hoveredID == nil && !rows.highlighted(blockIndex("t1")!) && rows.toolTip == nil)
    window.makeFirstResponder(blockCircle("t3")); resize()
    let focusedIndex = blockIndex("t3")!
    try checks.expect("Bloque: the focused pending row shows its ring and the switch; VoiceOver offers «Completar» and «Cambiar a esta tarea» (\(actions(blockCircle("t3"))))",
        NotchKeyboard.showsFocus(blockCircle("t3")!) && rows.entries[focusedIndex].keyFocus && rows.highlighted(focusedIndex)
            && actions(blockCircle("t3")) == ["Completar", "Cambiar a esta tarea"]
            && blockCircle("t3")?.accessibilityHelp() == "Espacio o Retorno: completar · S: cambiar a esta tarea")
    try snapshot(view, root.appendingPathComponent("notch-ronda8-block-switch-focused.png"))
    press("s", code: 1)
    try checks.expect("S on the focused pending row switches the block to it", switched == ["t2", "t3"] && completed.isEmpty)
    // Straight to the circles' key handling: an unhandled key would go on up the chain to a beep.
    let s = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                             characters: "s", charactersIgnoringModifiers: "s", isARepeat: false, keyCode: 1)!
    let activeS = blockCircle("t1")?.keyAction?(s), doneS = blockCircle("t6")?.keyAction?(s)
    try checks.expect("S on the active row or a done row does nothing; their actions carry no switch (\(actions(blockCircle("t1"))), \(actions(blockCircle("t6"))))",
        activeS == false && doneS == false && switched == ["t2", "t3"] && actions(blockCircle("t1")) == ["Completar"] && actions(blockCircle("t6")) == ["Reabrir"]
            && blockCircle("t6")?.accessibilityHelp() == "Espacio o Retorno: reabrir")
    window.makeFirstResponder(nil); resize()
    try checks.expect("VoiceOver's «Cambiar a esta tarea» switches too", perform("Cambiar a esta tarea", on: blockCircle("t2")) && switched == ["t2", "t3", "t2"])
    try checks.expect("VoiceOver's «Completar» on a Bloque row presses its circle", perform("Completar", on: blockCircle("t2")) && completed == ["t2"] && view.marks.isPending("t2"))
    resize()
    clickBlockRow("t2")
    try checks.expect("A row waiting for its answer is no longer switchable (click, action)", switched == ["t2", "t3", "t2"]
        && !rows.entries[blockIndex("t2")!].switchable && !actions(blockCircle("t2")).contains("Cambiar a esta tarea"))
    view.settle(taskID: "t2", done: false); resize()
    var noSwitch = feed; noSwitch.switchTitle = nil
    view.feed = noSwitch; resize()
    clickBlockRow("t3")
    try checks.expect("Without composition's switch title, nothing switches and the actions stay «Completar»",
        switched == ["t2", "t3", "t2"] && actions(blockCircle("t3")) == ["Completar"] && !rows.entries.contains { $0.switchable })
    switchEnabled = false; view = makeView(); resize()
    clickBlockRow("t3")
    try checks.expect("Without `events.switchTask`, nothing switches", switched == ["t2", "t3", "t2"] && !view.blockList!.rows.entries.contains { $0.switchable })
    switchEnabled = true

    // 3. Tareas with «Hechas» folded: a completion waiting for its answer stays visible among the open rows.
    view = makeView(.tasks); resize()
    let tasks = view.tasksView!
    let restHeight = view.state.contentHeight
    completed = []
    circle("t2")!.performClick(nil); resize()
    var optimistic = feed; optimistic.tasks[1].done = true; optimistic.blockTasks[1].done = true
    view.feed = optimistic; resize()
    let savingTexts = drawnTexts(view)
    try checks.expect("Folded «Hechas»: the pressed row stays among the open rows, drawn done with its saving cue and «guardando…», even with the feed's optimistic «hecha»; the panel keeps its height",
        tasks.doneFolded && completed == ["t2"] && circle("t2")?.saving == true && circle("t2")?.done == true && circle("t2")?.spin != nil
            && savingTexts.contains("Budgy · Todoist · " + NotchTasksView.savingText)
            && !tasks.rows.contains { if case .group = $0.row { true } else { false } } && view.state.contentHeight == restHeight)
    try snapshot(view, root.appendingPathComponent("notch-ronda8-tasks-saving-folded.png"))
    view.settle(taskID: "t2", done: true); resize()
    try checks.expect("On its answer it moves under the folded «Hechas 1»", circle("t2") == nil && tasks.rows.contains { $0.row == .group(done: 1) }
        && !drawnTexts(view).contains { $0.contains(NotchTasksView.savingText) })
    // A reopen of a done row still moves up at once (it was visible under an unfolded «Hechas»).
    tasks.doneFolded = false; resize()
    circle("t2")!.performClick(nil); resize()
    try checks.expect("A reopen waiting for its answer shows among the open rows at once («Hechas» empties)", circle("t2")?.done == false
        && circle("t2")?.saving == true && !tasks.rows.contains { if case .group = $0.row { true } else { false } })
    view.settle(taskID: "t2", done: false); resize()
    view.feed = feed; resize()
    tasks.doneFolded = true; resize()
    // Three done, one of them queued: the folded header says so.
    for id in ["t2", "t4"] { circle(id)!.performClick(nil); resize(); view.settle(taskID: id, done: true); resize() }
    var three = feed; three.tasks[1].done = true; three.tasks[3].done = true; three.blockTasks[1].done = true
    view.feed = three; resize()
    announced = []
    circle("t3")!.performClick(nil); resize()
    view.settle(taskID: "t3", done: true, queued: true); resize()
    let headerTexts = drawnTexts(view)
    let fold = tasks.keyViews.first { $0 is NotchFoldButton }
    try checks.expect("Folded «Hechas 3» over one queued row reads «Hechas 3 · 1 pendiente de sincronizar», for VoiceOver too (\(fold?.accessibilityLabel() ?? "-"))",
        tasks.doneFolded && tasks.rows.contains { $0.row == .group(done: 3) } && headerTexts.contains("· 1 pendiente de sincronizar")
            && fold?.accessibilityLabel() == "Hechas, 3, 1 pendiente de sincronizar" && fold?.accessibilityHelp() == "Mostrar u ocultar las hechas"
            && announced == ["«Maquetar la landing» hecha, pendiente de sincronizar"])
    try snapshot(view, root.appendingPathComponent("notch-ronda8-tasks-queued-folded-header.png"))
    try checks.expect("The plural: «2 pendientes de sincronizar»", NotchTasksView.queuedSummary(2) == "2 pendientes de sincronizar"
        && NotchTasksView.queuedSummary(1) == "1 pendiente de sincronizar")
    var counted = three; counted.moreTasks = 2
    view.feed = counted; resize()
    let groupY = tasks.rows.first { if case .group = $0.row { true } else { false } }!.y
    let summaryRect = tasks.groupLayout(count: 3, y: groupY).summary ?? .zero
    try checks.expect("With «+2 más en Deep Work» on the same line the summary stays clear of it (\(summaryRect))",
        summaryRect.width > 0 && summaryRect.maxX <= tasks.bounds.width - NotchText.width("+2 más en Deep Work", size: 12, weight: .regular) - 8
            && drawnTexts(view).contains("+2 más en Deep Work"))
    view.feed = three; resize()
    tasks.doneFolded = false; resize()
    try checks.expect("Unfolded, the header drops the summary (the row shows its own note)",
        tasks.foldedQueuedSummary == nil && drawnTexts(view).contains(NotchQueuedLine.text) && !drawnTexts(view).contains("· 1 pendiente de sincronizar"))

    // 5. A done row's details at 0.5 (was 0.4), its title still struck through at 0.5.
    func row(_ id: String) -> (row: NotchTasksView.Row, y: CGFloat) { tasks.rows.first { if case .task(let task) = $0.row { task.id == id } else { false } }! }
    tasks.scroll.reveal(NSRect(x: 0, y: row("t2").y, width: tasks.bounds.width, height: NotchTasksView.rowHeight)); resize()
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = view.bounds.size; view.cacheDisplay(in: view.bounds, to: rep)
    /// The brightest pixel of a row's details line («Budgy · Todoist», white at its alpha over black).
    func detailBrightness(_ id: String) -> CGFloat {
        let meta = view.convert(NSRect(x: 34, y: row(id).y + 25, width: 100, height: 16), from: tasks.scroll.rows)
        var brightest: CGFloat = 0
        for y in Int(meta.minY * 2)..<Int(meta.maxY * 2) { for x in Int(meta.minX * 2)..<Int(meta.maxX * 2) { brightest = max(brightest, rep.colorAt(x: x, y: y)?.redComponent ?? 0) } }
        return brightest
    }
    let doneDetail = detailBrightness("t2"), openDetail = detailBrightness("t5")
    try checks.expect("A done row's details are drawn at 0.5 of white (\(doneDetail) vs an open row's 0.6: \(openDetail)), above the old 0.4",
        NotchTasksView.doneDetailAlpha == 0.5 && openDetail > 0.4 && doneDetail / openDetail > 0.75 && doneDetail / openDetail < 0.92)
    try snapshot(view, root.appendingPathComponent("notch-ronda8-tasks-done-details.png"))
    tasks.doneFolded = true; resize()

    // 4. Confirmation: a later plain answer with the queued state clears the note, unannounced.
    view.settle(taskID: "t3", done: true); resize()
    try checks.expect("settle(done: <queued>, refusal: nil, queued: false) confirms: the note and the header summary go, nothing announced",
        view.marks.queued["t3"] == nil && view.marks.unconfirmed["t3"] == nil && tasks.foldedQueuedSummary == nil
            && !drawnTexts(view).contains("· 1 pendiente de sincronizar") && announced.count == 1)
    // Queued, then pressed again (reopen): the old write's confirmation is not the new press's answer.
    circle("t5")!.performClick(nil); resize()
    view.settle(taskID: "t5", done: true, queued: true); resize()
    try checks.expect("Queued «Enviar la factura»: its note is kept for confirmation", view.marks.queued["t5"] == true && view.marks.unconfirmed["t5"] == true)
    try checks.expect("Pressed again (reopen) while queued", tasks.toggle("t5") && view.marks.pending["t5"] == false && view.marks.queued["t5"] == nil)
    view.settle(taskID: "t5", done: true); resize()
    try checks.expect("The queued write's confirmation arrives: the reopen still waits for its own answer, nothing announced",
        view.marks.isPending("t5") && view.marks.unconfirmed["t5"] == nil && announced.count == 2)
    view.settle(taskID: "t5", done: false); resize()
    try checks.expect("…and its own answer resolves it", !view.marks.isPending("t5") && view.marks.settled["t5"] == nil && !view.marks.shown("t5", feed: false))
    // A queued state the origin answers otherwise is an answer, not a confirmation.
    circle("t5")!.performClick(nil); resize()
    view.settle(taskID: "t5", done: true, queued: true); resize()
    view.settle(taskID: "t5", done: false); resize()
    try checks.expect("A plain answer with the other state is no confirmation: the note goes and the origin's state shows",
        view.marks.queued["t5"] == nil && view.marks.unconfirmed["t5"] == nil && view.marks.settled["t5"] == nil && !view.marks.shown("t5", feed: false))

    // 1. «Terminar bloque» with `finishOverride`: no `.finish`, no window; nil keeps `.finish`.
    var sent: [ShellAction] = [], overrides = 0
    let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let surface = SystemNotchSurface(preferences: Round8PreferencesFixture(), screen: { nil }, present: { _ in }, makeWindow: { panel }, reduceMotion: { true },
                                     watchesScreenCapture: false) { sent.append($0) }
    surface.view.state.notchWidth = 185; surface.view.state.notchHeight = 32
    surface.tabsEnabled = true; surface.update(running); surface.updateFeed(feed)
    surface.view.state.hover(true)
    func layoutSurface() {
        surface.view.frame.size = NSSize(width: surface.view.state.width, height: surface.view.state.height)
        surface.view.layoutSubtreeIfNeeded(); surface.view.layout()
    }
    layoutSurface()
    let finish = surface.view.buttons["finish"]!
    finish.performClick(nil)
    try checks.expect("Without finishOverride the notch's «Terminar bloque» sends .finish, as before", sent == [.finish] && surface.finishOverride == nil)
    surface.finishOverride = { overrides += 1 }
    finish.performClick(nil)
    _ = finish.accessibilityPerformPress()
    try checks.expect("With finishOverride, a click and VoiceOver's press call it and send nothing (\(overrides), \(sent))",
        overrides == 2 && sent == [.finish] && surface.view.finishOverride != nil)
    // What composition does then: the block ends and its notice («Bloque terminado» with «Deshacer») shows in the notch.
    surface.update(ShellPresentation(phase: "ready", clock: "0:00", objective: "", worked: "", mode: "timer", today: ""))
    surface.showNotice(ShellNotchNotice(text: "Bloque terminado", fold: ShellNotchView.undoFold, onOpen: {}, onFold: {}))
    surface.view.state.hover(false); layoutSurface()
    let noticeTexts = drawnTexts(surface.view)
    try checks.expect("After Terminar through the override the notch shows composition's notice with «Deshacer»",
        surface.view.state.noticeInWings && noticeTexts.contains("Bloque terminado")
            && surface.view.buttons["noticeUndo"]?.isHidden == false && !panel.isVisible)
    try snapshot(surface.view, root.appendingPathComponent("notch-ronda8-finish-override-notice.png"))
    surface.finishOverride = nil
    try checks.expect("Setting it back to nil restores .finish", surface.view.finishOverride == nil)
    surface.stop()

    // The same through a real host: the notch's action is `ShellHost.perform`.
    let directory = root.appendingPathComponent("round8-finish"); try seed(directory)
    let clock = Clock(), owner = try makeSessions(storage: FailingSessions(directory), clock: clock)
    let hostPanel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    var hostSurface: SystemNotchSurface?
    let host = try ShellHost(commands: owner, reading: owner, clock: clock, appearance: makeShellAppearanceStorage(directory: directory),
        slots: ShellSlots(session: ShellContent(view: NSView()), history: ShellContent(view: NSView()), calendar: ShellContent(view: NSView()), sound: ShellContent(view: NSView())),
        factories: ShellAdapterFactories(pulse: { Pulse() }, surfaces: { action in
            let made = SystemNotchSurface(preferences: Round8PreferencesFixture(), screen: { nil }, present: { _ in }, makeWindow: { hostPanel },
                                          reduceMotion: { true }, watchesScreenCapture: false, action: action)
            hostSurface = made; return [made]
        }))
    var shows = 0
    host.onShow = { shows += 1 }
    host.start(); defer { host.stop() }
    host.perform(.toggle)
    guard let notch = hostSurface else { throw NSError(domain: "round8: no notch surface", code: 1) }
    notch.view.state.hover(true); notch.view.frame.size = NSSize(width: notch.view.state.width, height: notch.view.state.height); notch.view.layout()
    clock.now += 60000; host.pulse()
    var finished = 0
    notch.finishOverride = { finished += 1 }
    notch.view.buttons["finish"]!.performClick(nil)
    try checks.expect("Host: with the override, the notch's Terminar neither finishes the session nor shows the window",
        finished == 1 && owner.snapshot().active != nil && shows == 0)
    notch.finishOverride = nil
    notch.view.state.hover(true); notch.view.layout()
    notch.view.buttons["finish"]!.performClick(nil)
    try checks.expect("Host: without it, Terminar finishes the session and shows the window, as before", owner.snapshot().active == nil && shows == 1)
    window.contentView!.subviews.forEach { $0.removeFromSuperview() }
    try checks.expect("Round 8 checks stay hidden and inactive", !window.isVisible && !NSApp.isActive && !panel.isVisible && !hostPanel.isVisible)
}
