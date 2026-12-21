import AppKit
@testable import AppShell

private final class Round7PreferencesFixture: ShellNotchPreferences { var notchEnabled = true }

/// Audit round 7 of the tabbed notch. 1: a press waiting for its answer looks unresolved in both tabs: its circle drawn
/// dimmed (not operable) under a thin turning arc (a still dashed ring with Reduce Motion) and «guardando…» muted after its
/// details, the row keeping its height. 2: `settle(…, queued: true)` (accepted locally, reaching the origin later)
/// releases the press, shows the state asked for and a muted «pendiente de sincronizar» in the refusal's slot, announced
/// once, until the task changes away from it, is pressed again or a later answer arrives without `queued`. 3: after a
/// timeout, a late answer updates the row only if no new press happened since; while a newer press waits it is ignored.
/// 4: the refusal line with production's own texts. Frames go to the run directory as notch-ronda7-*.png.
func notchRound7Checks(_ root: URL, _ checks: Checks) throws {
    var running = ShellPresentation(phase: "running", clock: "32:10", objective: "Bloque de Budgy · pagos", worked: "27 min", mode: "timer", today: "Hoy 2 h 10")
    running.progress = "27:50 de 60:00"; running.fraction = 27.8 / 60; running.planned = "60 min"
    var completed: [String] = [], announced: [String] = []
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = NSView(frame: window.contentLayoutRect)
    NotchKeyboard.keyOverride = { $0 === window }
    NotchAnnouncer.heard = { announced.append($0) }
    let spinAngle = NotchCheck.spinAngle, reduceMotion = NotchCheck.reduceMotion
    // A fixed angle, so the frames of the turning arc are the same on every run.
    NotchCheck.spinAngle = { .pi / 3 }; NotchCheck.reduceMotion = { false }
    defer { NotchKeyboard.keyOverride = nil; NotchAnnouncer.heard = nil; NotchCheck.spinAngle = spinAngle; NotchCheck.reduceMotion = reduceMotion }
    let green = NSColor(srgbRed: 0.37, green: 0.84, blue: 0.63, alpha: 1), violet = NSColor(srgbRed: 0.61, green: 0.55, blue: 1, alpha: 1)
    // The scene as production builds it: the block's checklist and today's tasks share ids; «Nueva tarea» is off (Diseño B).
    let stripe = ShellNotchTask(id: "t1", title: "Conectar pagos con Stripe", detail: "Budgy · Todoist", done: false, tint: green)
    let copy = ShellNotchTask(id: "t2", title: "Revisar el copy de precios", detail: "Budgy · Todoist", done: false, tint: green)
    let landing = ShellNotchTask(id: "t3", title: "Maquetar la landing", detail: "CutMax · Notion", done: false, tint: violet)
    var feed = ShellNotchFeed()
    feed.activeTaskID = "t1"; feed.blockTask = stripe.title; feed.nextBlock = "16:00 · Escribir memoria"; feed.canCreate = false
    feed.switchTitle = "Cambiar a esta tarea"
    feed.blockTasks = [stripe, copy, landing]
    feed.tasks = [stripe, copy, landing, ShellNotchTask(id: "t4", title: "Responder a Lucía", detail: "Personal · Todoist", done: false, tint: green),
        ShellNotchTask(id: "t5", title: "Enviar la factura de noviembre", detail: "Personal · Todoist", done: false, tint: green)]
    func makeView() -> ShellNotchView {
        var state = ShellNotchState(notchWidth: 185, notchHeight: 32, presentation: running)
        state.tabsEnabled = true; state.tab = .block; state.hover(true)
        var events = ShellNotchEvents()
        events.complete = { completed.append($0) }; events.extend = {}; events.discard = {}; events.delete = { _ in }; events.switchTask = { _ in }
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
    func blockEntry(_ id: String) -> (index: Int, entry: NotchBlockRows.Entry)? {
        guard let rows = view.blockList?.rows, let index = rows.entries.firstIndex(where: { $0.task.id == id }) else { return nil }
        return (index, rows.entries[index])
    }
    /// The circle drawn alone at 1×: the alpha of a pixel inside its fill (clear of the tick).
    func fillAlpha(done: Bool, saving: Bool) -> CGFloat {
        let check = NotchCheck(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        check.tint = green; check.done = done; check.saving = saving
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 22, pixelsHigh: 22, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = check.bounds.size; check.cacheDisplay(in: check.bounds, to: rep)
        return rep.colorAt(x: done ? 6 : 3, y: done ? 8 : 11)?.alphaComponent ?? -1
    }

    // 1. Saving cue: a press in Bloque marks the row in both tabs, dimmed, with the arc and «guardando…».
    let rowsBefore = view.blockListContentHeight
    blockCircle("t2")!.performClick(nil); resize()
    let pendingBlock = blockEntry("t2")
    let pendingLayout = pendingBlock.map { view.blockList!.rows.layout($0.index) }
    let blockTexts = drawnTexts(view)
    try checks.expect("Bloque: the pending row's circle is drawn saving, its arc turning, «guardando…» after the title (\(pendingLayout?.suffix ?? "-"))",
        completed == ["t2"] && blockCircle("t2")?.saving == true && blockCircle("t2")?.spin != nil && pendingBlock?.entry.saving == true
            && pendingLayout?.suffix == NotchTasksView.savingText && blockTexts.contains(NotchTasksView.savingText)
            && blockCircle("t3")?.saving == false && blockCircle("t3")?.spin == nil)
    try checks.expect("Bloque: the pending row keeps its height (no line comes) and its name says «guardando…»",
        view.blockListContentHeight == rowsBefore
            && blockCircle("t2")?.accessibilityLabel() == "Revisar el copy de precios, Budgy · Todoist. " + NotchTasksView.savingText)
    try checks.expect("The circle waiting for its answer is drawn dimmed, done or open (fill alpha \(fillAlpha(done: true, saving: true)) vs \(fillAlpha(done: true, saving: false)))",
        fillAlpha(done: true, saving: true) < 0.5 && fillAlpha(done: true, saving: false) > 0.9
            && fillAlpha(done: false, saving: true) < 0.5 && fillAlpha(done: false, saving: false) > 0.9)
    try snapshot(view, root.appendingPathComponent("notch-ronda7-block-pending-saving.png"))
    view.state.tab = .tasks; resize()
    let tasks = view.tasksView!
    let tasksTexts = drawnTexts(view)
    // «Hechas» stays folded (the default): the pending row stays among the open ones until its answer (round 8).
    try checks.expect("Tareas: the same pending row stays among the open rows with «Hechas» folded, saving, «guardando…» after its details, its name says so",
        tasks.doneFolded && tasks.rows.contains { $0.row == .task(feed.tasks[1]) }
            && circle("t2")?.saving == true && circle("t2")?.done == true && circle("t2")?.spin != nil
            && tasksTexts.contains("Budgy · Todoist · " + NotchTasksView.savingText)
            && circle("t2")?.accessibilityLabel() == "Revisar el copy de precios, Budgy · Todoist. " + NotchTasksView.savingText
            && circle("t4")?.saving == false)
    circle("t4")!.performClick(nil); resize()
    try snapshot(view, root.appendingPathComponent("notch-ronda7-tasks-pending-saving.png"))
    // Reduce Motion: the cue stands still (no redraws), the circle still dimmed.
    NotchCheck.reduceMotion = { true }
    view.settle(taskID: "t4", done: true); resize()
    circle("t5")!.performClick(nil); resize()
    try checks.expect("Reduce Motion: a still dashed ring, nothing turning", circle("t5")?.saving == true && circle("t5")?.spin == nil)
    NotchCheck.reduceMotion = { false }
    view.settle(taskID: "t5", done: false, refusal: "Notion: sin conexión"); resize()
    view.settle(taskID: "t2", done: true); resize()
    try checks.expect("The answer ends the saving cue in both tabs (no circle left turning)",
        !tasks.circles.contains { $0.saving || $0.spin != nil } && !view.blockChecks.contains { $0.saving || $0.spin != nil }
            && !drawnTexts(view).contains { $0.contains(NotchTasksView.savingText) })

    // 2. Queued: accepted locally, «pendiente de sincronizar» (muted) until confirmed or changed.
    view = makeView(); resize()
    view.state.tab = .tasks; resize()
    var queuedTasks = view.tasksView!
    announced = []
    circle("t3")!.performClick(nil); resize()
    let pendingHeight = view.state.contentHeight
    view.settle(taskID: "t3", done: true, queued: true); resize()
    let queuedTexts = drawnTexts(view)
    // «Hechas» folded (the default): the answered row goes under it, and its header says what still waits.
    try checks.expect("settle(queued:) releases the press; the row goes under the folded «Hechas», whose header says «· 1 pendiente de sincronizar» (\(pendingHeight) → \(view.state.contentHeight))",
        queuedTasks.doneFolded && queuedTasks.pending.isEmpty && circle("t3") == nil && view.marks.queued["t3"] == true
            && queuedTexts.contains("· 1 pendiente de sincronizar") && !queuedTexts.contains { $0.hasPrefix("⚠︎") }
            && view.state.contentHeight == pendingHeight - Double(NotchTasksView.rowHeight) + Double(NotchTasksView.groupHeight))
    let fold = queuedTasks.keyViews.first { $0 is NotchFoldButton }
    try checks.expect("VoiceOver hears it once, and the folded «Hechas» reads «Hechas, 1, 1 pendiente de sincronizar» (\(announced), \(fold?.accessibilityLabel() ?? "-"))",
        announced == ["«Maquetar la landing» hecha, pendiente de sincronizar"] && fold?.accessibilityLabel() == "Hechas, 1, 1 pendiente de sincronizar")
    queuedTasks.doneFolded = false; resize()
    let unfoldedTexts = drawnTexts(view)
    try checks.expect("Unfolded, the row itself shows the state asked for and «pendiente de sincronizar» on its second line, in its name; the header summary goes",
        circle("t3")?.done == true && circle("t3")?.saving == false && unfoldedTexts.contains(NotchQueuedLine.text)
            && !unfoldedTexts.contains("· 1 pendiente de sincronizar")
            && circle("t3")?.accessibilityLabel() == "Maquetar la landing, CutMax · Notion. " + NotchQueuedLine.text)
    queuedTasks.doneFolded = true; resize()
    var agreed = feed
    agreed.tasks[2].done = true; agreed.blockTasks[2].done = true
    view.feed = agreed; resize()
    try checks.expect("The list agreeing with the queued state keeps the note", view.marks.queued["t3"] == true && drawnTexts(view).contains("· 1 pendiente de sincronizar"))
    view.settle(taskID: "t3", done: true, queued: true); resize()
    try checks.expect("A second queued answer for the same state is not announced again", announced.count == 1)
    try snapshot(view, root.appendingPathComponent("notch-ronda7-tasks-queued.png"))
    view.state.tab = .block; resize()
    let queuedEntry = blockEntry("t3")
    let queuedLayout = queuedEntry.map { view.blockList!.rows.layout($0.index) }
    try checks.expect("Bloque: the same note on the line under the title, muted, the row taller by it",
        queuedEntry?.entry.queued == true && queuedLayout?.queued == true && queuedLayout?.error == nil
            && view.blockList!.rows.rowHeight(queuedEntry!.index) == ShellNotchView.blockTaskRow + NotchRefusalLine.height
            && drawnTexts(view).contains(NotchQueuedLine.text))
    try snapshot(view, root.appendingPathComponent("notch-ronda7-block-queued.png"))
    view.settle(taskID: "t3", done: true); resize()
    try checks.expect("A later answer without queued (synced) takes the note away, unannounced",
        view.marks.queued["t3"] == nil && view.blockList!.rows.rowHeight(blockEntry("t3")!.index) == ShellNotchView.blockTaskRow && announced.count == 1)
    view.state.tab = .tasks; resize()
    queuedTasks = view.tasksView!
    circle("t4")!.performClick(nil); resize()
    view.settle(taskID: "t4", done: true, queued: true); resize()
    agreed.tasks[3].done = true; view.feed = agreed; resize()
    var undone = agreed; undone.tasks[3].done = false
    view.feed = undone; resize()
    try checks.expect("The task changing away from the queued state (undone) takes the note away", view.marks.queued["t4"] == nil && queuedTasks.isQueued(undone.tasks[3]) == false)
    circle("t5")!.performClick(nil); resize()
    view.settle(taskID: "t5", done: true, queued: true); resize()
    try checks.expect("Queued for another task: a note of its own", view.marks.queued["t5"] == true)
    // Under the folded «Hechas» now: pressed again through the list (as its circle does).
    queuedTasks.toggle("t5"); resize()
    try checks.expect("Pressing the row again takes the note away while the new press waits", view.marks.queued["t5"] == nil && view.marks.isPending("t5"))
    view.settle(taskID: "t5", done: false, refusal: "Notion: sin conexión", queued: true); resize()
    try checks.expect("A refusal never reads as queued", view.marks.queued["t5"] == nil && queuedTasks.refusals["t5"] == "Notion: sin conexión")

    // The surface passes `queued` through.
    let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let surface = SystemNotchSurface(preferences: Round7PreferencesFixture(), screen: { nil }, present: { _ in }, makeWindow: { panel }, reduceMotion: { true },
                                     watchesScreenCapture: false) { _ in }
    surface.tabsEnabled = true; surface.update(running); surface.updateFeed(feed)
    surface.view.marks.press("t2", wanted: true)
    surface.settleTask("t2", done: true, queued: true)
    try checks.expect("SystemNotchSurface.settleTask(_:done:refusal:queued:) reaches the notch",
        surface.view.marks.queued["t2"] == true && !surface.view.marks.isPending("t2"))
    surface.settleTask("t2", done: true)
    try checks.expect("…and a plain settleTask clears it", surface.view.marks.queued["t2"] == nil)
    surface.stop()

    // 3. Late answers: after a timeout, an answer updates the row only if no new press happened since.
    view = makeView(); resize()
    view.state.tab = .tasks; resize()
    let late = view.tasksView!
    view.marks.timeout = 0.15
    circle("t5")!.performClick(nil); resize()
    RunLoop.current.run(until: Date().addingTimeInterval(0.4)); resize()
    try checks.expect("No answer in time: «Sin respuesta», one answer owed", late.refusals["t5"] == NotchTaskMarks.noAnswer && view.marks.owed["t5"]?.count == 1)
    circle("t5")!.performClick(nil); resize()
    let generation = view.marks.generations["t5"]
    view.settle(taskID: "t5", done: false, refusal: "Todoist no da permiso: revisa la conexión en Ajustes"); resize()
    try checks.expect("The old press's late answer does not resolve the newer press: still pending, saving, no refusal",
        late.pending == ["t5"] && view.marks.isPending("t5") && late.refusals["t5"] == nil && view.marks.owed["t5"] == nil && generation == 2)
    view.settle(taskID: "t5", done: true); resize()
    try checks.expect("The newer press's own answer resolves it", late.pending.isEmpty && !view.marks.isPending("t5") && view.marks.shown("t5", feed: false))
    circle("t4")!.performClick(nil); resize()
    RunLoop.current.run(until: Date().addingTimeInterval(0.4)); resize()
    view.settle(taskID: "t4", done: true); resize()
    try checks.expect("With no press since the timeout, the late answer updates the row («Sin respuesta» goes, done shown)",
        late.refusals["t4"] == nil && view.marks.shown("t4", feed: false) && view.marks.owed["t4"] == nil)
    circle("t3")!.performClick(nil); resize()
    RunLoop.current.run(until: Date().addingTimeInterval(0.4)); resize()
    view.marks.timeout = 30
    let start = Date()
    view.marks.now = { start.addingTimeInterval(view.marks.lateWindow + 5) }
    circle("t3")!.performClick(nil); resize()
    view.settle(taskID: "t3", done: true); resize()
    try checks.expect("An owed answer older than lateWindow is forgotten: the newer press takes the answer",
        late.pending.isEmpty && view.marks.shown("t3", feed: false) && view.marks.owed["t3"] == nil)
    view.marks.now = Date.init

    // 4. The refusal line with production's own texts, whole, in both tabs.
    view = makeView(); resize()
    view.state.tab = .tasks; resize()
    let real = view.tasksView!
    let permission = "Todoist no da permiso: revisa la conexión en Ajustes", gone = "Ya no existe en Notion"
    circle("t2")!.performClick(nil); resize()
    view.settle(taskID: "t2", done: false, refusal: permission); resize()
    circle("t3")!.performClick(nil); resize()
    view.settle(taskID: "t3", done: false, refusal: gone); resize()
    let realTexts = drawnTexts(view)
    try checks.expect("Tareas: both production refusals read whole on their lines (\(realTexts.filter { $0.hasPrefix("⚠︎") }))",
        realTexts.contains("⚠︎ " + permission) && realTexts.contains("⚠︎ " + gone) && real.refusals.count == 2)
    try snapshot(view, root.appendingPathComponent("notch-ronda7-tasks-refusal-real.png"))
    view.state.tab = .block; resize()
    let rows = view.blockList!.rows
    let permissionLayout = rows.layout(blockEntry("t2")!.index), goneLayout = rows.layout(blockEntry("t3")!.index)
    try checks.expect("Bloque: both read whole under their titles (\(permissionLayout.error ?? "-"), \(goneLayout.error ?? "-"))",
        permissionLayout.error == "⚠︎ " + permission && goneLayout.error == "⚠︎ " + gone && !permissionLayout.queued)
    try snapshot(view, root.appendingPathComponent("notch-ronda7-block-refusal-real.png"))
    window.contentView!.subviews.forEach { $0.removeFromSuperview() }
    try checks.expect("Round 7 checks stay hidden and inactive", !window.isVisible && !NSApp.isActive && !panel.isVisible)
}
