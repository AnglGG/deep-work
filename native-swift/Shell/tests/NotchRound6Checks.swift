import AppKit
@testable import AppShell

/// Audit round 6 of the tabbed notch. Interaction: one pending operation per task, shared by Bloque and Tareas: set on a
/// press, kept through any feed (composition's optimistic «hecha», the list back as it was), released only by `settle`;
/// while pending the row shows the state asked for in both tabs and takes no other press (pointer, keyboard, VoiceOver); a
/// press never answered is released after `marks.timeout` with «Sin respuesta». Visuals: a refusal has its own line under
/// the row (Bloque under the title, Tareas under title and origin), the row's whole width, in the muted warning colour,
/// until the row changes or is pressed again; the title keeps its line. Frames go to the run directory as notch-ronda6-*.png.
func notchRound6Checks(_ root: URL, _ checks: Checks) throws {
    var running = ShellPresentation(phase: "running", clock: "32:10", objective: "Bloque de Budgy · pagos", worked: "27 min", mode: "timer", today: "Hoy 2 h 10")
    running.progress = "27:50 de 60:00"; running.fraction = 27.8 / 60; running.planned = "60 min"
    var state = ShellNotchState(notchWidth: 185, notchHeight: 32, presentation: running)
    state.tabsEnabled = true; state.tab = .block; state.hover(true)
    var completed: [String] = [], announced: [String] = []
    var events = ShellNotchEvents()
    events.complete = { completed.append($0) }; events.extend = {}; events.discard = {}; events.delete = { _ in }; events.switchTask = { _ in }
    let view = ShellNotchView(state: state) { _ in }
    view.events = events
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = NSView(frame: window.contentLayoutRect); window.contentView!.addSubview(view)
    NotchKeyboard.keyOverride = { $0 === window }
    NotchAnnouncer.heard = { announced.append($0) }
    defer { NotchKeyboard.keyOverride = nil; NotchAnnouncer.heard = nil }
    func resize() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded(); view.layout() }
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
    view.feed = feed; resize()
    func blockCircle(_ id: String) -> NotchCheck? { view.blockChecks.first { !$0.isHidden && $0.taskID == id } }
    func focused() -> String? { (window.firstResponder as? NotchCheck)?.taskID }

    // 1. A press in Bloque: pending for that task in both tabs, through an optimistic feed and the list coming back.
    let blockHeight = view.state.contentHeight
    blockCircle("t2")!.performClick(nil); resize()
    try checks.expect("Bloque: a press asks once and draws the state asked for", completed == ["t2"] && view.blockPending["t2"] == true && blockCircle("t2")?.done == true)
    var optimistic = feed
    optimistic.blockTasks[1].done = true; optimistic.tasks[1].done = true
    view.feed = optimistic; resize()
    try checks.expect("Composition's optimistic «hecha» does not release the press", view.blockPending["t2"] == true && blockCircle("t2")?.done == true)
    blockCircle("t2")!.performClick(nil); resize()
    window.makeFirstResponder(blockCircle("t2")); press(" ", code: 49)
    try checks.expect("While pending, a second click or Space on the Bloque row asks nothing", completed == ["t2"])
    view.state.tab = .tasks; resize()
    let tasks = view.tasksView!
    tasks.doneFolded = false; resize()
    func circle(_ id: String) -> NotchCheck? { tasks.circles.first { $0.taskID == id } }
    try checks.expect("Tareas shares the press: its «Revisar el copy de precios» shows done and pending", tasks.pending == ["t2"] && circle("t2")?.done == true)
    circle("t2")!.performClick(nil); resize()
    window.makeFirstResponder(circle("t2")); press("\r", code: 36)
    let voiceOver = circle("t2")?.accessibilityCustomActions()?.first { $0.name == "Reabrir" || $0.name == "Completar" }
    let voiceOverActed = voiceOver?.handler?() ?? true
    resize()
    try checks.expect("Tareas: while pending, a click, Return and VoiceOver's action on the same task ask nothing (VoiceOver acted \(voiceOverActed))",
        completed == ["t2"] && !voiceOverActed && circle("t2")?.done == true && focused() == "t2")
    try snapshot(view, root.appendingPathComponent("notch-ronda6-tasks-pending-second-press.png"))
    circle("t4")!.performClick(nil); resize()
    try checks.expect("Another task's row still takes its press", completed == ["t2", "t4"] && tasks.pending == ["t2", "t4"])
    view.settle(taskID: "t4", done: true); feed.tasks[3].done = true; resize()
    // The write fails: composition takes back its «hecha» first (the list as it was), then answers.
    view.feed = feed; resize()
    try checks.expect("The list coming back as it was keeps the press pending (shown done)", tasks.pending == ["t2"] && circle("t2")?.done == true)
    let reason = "Todoist no deja completarla: la tarea es de un proyecto compartido sin permiso de edición"
    view.settle(taskID: "t2", done: false, refusal: reason); resize()
    try checks.expect("settle releases it in both tabs, open again, announced once", tasks.pending.isEmpty && view.blockPending.isEmpty
        && circle("t2")?.done == false && announced == ["No se pudo completar «Revisar el copy de precios»: " + reason])

    // 2. Tareas: the refusal on its own line under title and origin, the row's whole width; the panel grows by the line.
    let rowTop = tasks.rows.first { if case .task(let task) = $0.row { task.id == "t2" } else { false } }!.y
    let next = tasks.rows.first { if case .task(let task) = $0.row { task.id == "t3" } else { false } }!.y
    let line = tasks.refusalRect(y: rowTop)
    let texts = drawnTexts(view)
    let drawn = texts.first { $0.hasPrefix("⚠︎ ") } ?? ""
    try checks.expect("Tareas: the refusal has its own line under the details, from the title's edge to the row's end (\(line), «\(drawn)»)",
        line.minX == 34 && line.width == tasks.bounds.width - 34 && line.minY >= rowTop + 25 + 16 && line.maxY <= next
            && next - rowTop == NotchTasksView.rowHeight + NotchRefusalLine.height && NotchText.width(drawn, size: 12, weight: .regular) <= line.width
            && texts.contains("Revisar el copy de precios") && texts.contains("Budgy · Todoist")
            && circle("t2")?.accessibilityLabel() == "Revisar el copy de precios, Budgy · Todoist. " + reason)
    let refusedTasksHeight = view.state.contentHeight
    try snapshot(view, root.appendingPathComponent("notch-ronda6-tasks-refusal-line.png"))

    // Bloque: the same refusal under the title, the whole width; the title keeps its line; the next row moves down by it.
    view.state.tab = .block; resize()
    let rows = view.blockList!.rows
    let index = rows.entries.firstIndex { $0.task.id == "t2" }!
    let layout = rows.layout(index)
    let blockTexts = drawnTexts(view)
    try checks.expect("Bloque: the refusal sits on its own line under the title, the row's whole width (\(layout.errorRect), «\(layout.error ?? "-")»)",
        layout.errorRect.minY >= layout.titleRect.maxY && layout.errorRect.minX == NotchBlockRows.titleLeft
            && layout.errorRect.maxX == rows.bounds.width - 8 && layout.titleRect.width == rows.bounds.width - NotchBlockRows.titleLeft - 8
            && blockTexts.contains("Revisar el copy de precios") && blockTexts.contains(layout.error ?? "?")
            && rows.rowHeight(index) == ShellNotchView.blockTaskRow + NotchRefusalLine.height
            && blockCircle("t3")!.frame.minY == rows.rowTop(index + 1) + 1 && rows.rowTop(index + 1) == rows.rowTop(index) + rows.rowHeight(index)
            && view.state.contentHeight == blockHeight + Double(NotchRefusalLine.height))
    try snapshot(view, root.appendingPathComponent("notch-ronda6-block-refusal-line.png"))
    // A row change elsewhere (an identical list, another task) keeps it; pressing the row again clears it at once.
    var other = feed; other.blockTasks[2].done = true; other.tasks[2].done = true
    view.feed = other; resize()
    try checks.expect("Another task changing keeps the refusal", view.blockRefusals["t2"] == reason)
    view.feed = feed; resize()
    blockCircle("t2")!.performClick(nil); resize()
    try checks.expect("Pressing the row again clears the refusal's line and the panel is back to its height",
        completed.last == "t2" && view.blockRefusals["t2"] == nil && view.state.contentHeight == blockHeight && rows.layout(index).error == nil)
    view.settle(taskID: "t2", done: true); resize()
    var confirmed = feed; confirmed.blockTasks[1].done = true; confirmed.tasks[1].done = true
    view.feed = confirmed; resize()
    // A refusal goes when its task changes in the list too.
    view.state.tab = .tasks; resize()
    let base = view.state.contentHeight
    circle("t3")!.performClick(nil); resize()
    view.settle(taskID: "t3", done: false, refusal: "Notion: sin conexión"); resize()
    try checks.expect("A refusal of the Notion task names Notion and shows in Tareas; the panel grows by its line (\(base) → \(view.state.contentHeight), first \(refusedTasksHeight))",
        tasks.refusals["t3"] == "Notion: sin conexión" && view.state.contentHeight == base + Double(NotchRefusalLine.height))
    var moved = confirmed; moved.tasks[2].done = true; moved.blockTasks[2].done = true
    view.feed = moved; resize()
    try checks.expect("…and goes once the task changes in the list (done elsewhere)", tasks.refusals["t3"] == nil)

    // 3. No answer: the press is released after the timeout with «Sin respuesta»; a late answer still counts.
    view.marks.timeout = 0.15
    announced = []
    circle("t5")!.performClick(nil); resize()
    try checks.expect("A press waiting for its answer", tasks.pending == ["t5"])
    RunLoop.current.run(until: Date().addingTimeInterval(0.4)); resize()
    try checks.expect("No answer in time: released, back to the list's state, «Sin respuesta» on its line, announced (\(announced))",
        tasks.pending.isEmpty && circle("t5")?.done == false && tasks.refusals["t5"] == NotchTaskMarks.noAnswer
            && drawnTexts(view).contains("⚠︎ " + NotchTaskMarks.noAnswer) && announced == ["No se pudo completar «Enviar la factura de noviembre»: Sin respuesta"])
    circle("t5")!.performClick(nil); resize()
    try checks.expect("After the timeout the row takes a press again", completed.last == "t5" && tasks.pending == ["t5"] && tasks.refusals["t5"] == nil)
    // Round 7 rule: the first answer after a timeout is the timed-out press's own (owed), so it does not resolve the
    // newer press; the next answer does.
    view.settle(taskID: "t5", done: false); resize()
    try checks.expect("The late answer of the timed-out press leaves the newer press waiting", tasks.pending == ["t5"])
    view.settle(taskID: "t5", done: true); resize()
    RunLoop.current.run(until: Date().addingTimeInterval(0.3)); resize()
    try checks.expect("An answer in time cancels the timeout: no «Sin respuesta» later", tasks.refusals["t5"] == nil && tasks.pending.isEmpty)
    view.marks.timeout = 30
    try checks.expect("Round 6 checks stay hidden and inactive", !window.isVisible && !NSApp.isActive)
}
