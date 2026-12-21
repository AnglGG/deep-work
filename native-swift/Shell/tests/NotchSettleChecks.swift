import AppKit
@testable import AppShell

/// Audit round 4 of the tabbed notch. P0: composition answers each press of a task's circle (`ShellNotchView.settle`), so a
/// refused reopen (or completion) whose feed comes back identical releases its pending mark, shows the origin's reason in
/// the row and keeps the focus there, in Tareas and in Bloque. P1: the circles are checkboxes (value 0/1) named by their
/// task with its project and origin, and VoiceOver hears a value change only when a task's state really changes. P2: an
/// unfolded «Hechas» under more open tasks than room scrolls, so every done task it counts can be reached by pointer,
/// keyboard and VoiceOver (round 5: open tasks past the room scroll too, folded or not). Frames go to the run directory as notch-settle-*.png.
func notchSettleChecks(_ root: URL, _ checks: Checks) throws {
    var running = ShellPresentation(phase: "running", clock: "32:10", objective: "Bloque de Budgy · pagos", worked: "27 min", mode: "timer", today: "Hoy 2 h 10")
    running.progress = "27:50 de 60:00"; running.fraction = 27.8 / 60; running.planned = "60 min"
    var state = ShellNotchState(notchWidth: 185, notchHeight: 32, presentation: running)
    state.tabsEnabled = true; state.tab = .tasks; state.hover(true)
    var completed: [String] = [], announced: [String] = [], changed: [String] = []
    var events = ShellNotchEvents()
    events.complete = { completed.append($0) }; events.extend = {}; events.discard = {}; events.delete = { _ in }; events.switchTask = { _ in }
    let view = ShellNotchView(state: state) { _ in }
    view.events = events
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = NSView(frame: window.contentLayoutRect); window.contentView!.addSubview(view)
    NotchKeyboard.keyOverride = { $0 === window }
    NotchAnnouncer.heard = { announced.append($0) }
    NotchAnnouncer.valueChanged = { changed.append(($0 as? NotchCheck)?.taskID ?? "?") }
    defer { NotchKeyboard.keyOverride = nil; NotchAnnouncer.heard = nil; NotchAnnouncer.valueChanged = nil }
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
    var feed = ShellNotchFeed()
    feed.activeTaskID = "a"; feed.blockTask = "Conectar pagos con Stripe"; feed.switchTitle = "Cambiar a esta tarea"
    feed.tasks = [ShellNotchTask(id: "a", title: "Conectar pagos con Stripe", detail: "Budgy · Todoist", done: false, tint: green),
        ShellNotchTask(id: "b", title: "Revisar el copy", detail: "Budgy · Todoist", done: false, tint: green),
        ShellNotchTask(id: "c", title: "Revisar el copy", detail: "CutMax · Notion", done: false, tint: violet),
        ShellNotchTask(id: "d", title: "Carrusel de lanzamiento", detail: "Budgy · Todoist", done: true, tint: green)]
    view.feed = feed; resize()
    let tasks = view.tasksView!
    tasks.doneFolded = false; resize()
    func circle(_ id: String) -> NotchCheck? { tasks.circles.first { $0.taskID == id } }
    func value(_ check: NotchCheck?) -> Int? { (check?.accessibilityValue() as? NSNumber)?.intValue }
    func focused() -> String? { (window.firstResponder as? NotchCheck)?.taskID }

    // P1. Checkboxes: same-title tasks read apart by project and origin; values 0/1.
    try checks.expect("Tareas' circles are checkboxes; two «Revisar el copy» read apart (\(circle("b")?.accessibilityLabel() ?? "") / \(circle("c")?.accessibilityLabel() ?? ""))",
        tasks.circles.allSatisfy { $0.accessibilityRole() == .checkBox } && circle("b")?.accessibilityLabel() == "Revisar el copy, Budgy · Todoist"
            && circle("c")?.accessibilityLabel() == "Revisar el copy, CutMax · Notion" && value(circle("b")) == 0 && value(circle("d")) == 1
            && circle("d")?.accessibilityLabel() == "Carrusel de lanzamiento, Budgy · Todoist")
    changed = []
    resize(); view.feed = feed; resize()
    try checks.expect("Laying out again or an equal feed announces no value change", changed.isEmpty)

    // P0 Tareas. A reopen the origin refuses, with the feed back identical: settle releases it and shows why.
    window.makeFirstResponder(circle("d")); resize()
    press("\r", code: 36)
    try checks.expect("Return on the done «Carrusel de lanzamiento» reopens it: asked once, drawn open, focus on its row, value 0 announced once",
        completed == ["d"] && tasks.reopening == ["d"] && value(circle("d")) == 0 && focused() == "d" && changed == ["d"])
    view.feed = feed; resize()
    press("\r", code: 36)
    try checks.expect("The feed comes back identical: the circle still waits for its answer and a second press asks nothing",
        completed == ["d"] && tasks.reopening == ["d"])
    let reason = "Todoist no respondió: sin conexión"
    view.settle(taskID: "d", done: true, refusal: reason); resize()
    let refusedTexts = drawnTexts(view)
    try checks.expect("settle(refusal:) releases the mark: done again (value 1, announced), the reason on its own line in the row",
        tasks.reopening.isEmpty && tasks.refusals["d"] == reason && value(circle("d")) == 1 && changed == ["d", "d"]
            && refusedTexts.contains("⚠︎ " + reason) && circle("d")?.accessibilityLabel() == "Carrusel de lanzamiento, Budgy · Todoist. " + reason)
    try checks.expect("…the focus stays on that row and VoiceOver hears «No se pudo reabrir «Carrusel de lanzamiento»: …» once (\(announced))",
        focused() == "d" && NotchKeyboard.showsFocus(circle("d")!) && announced == ["No se pudo reabrir «Carrusel de lanzamiento»: " + reason])
    try snapshot(view, root.appendingPathComponent("notch-settle-tasks-refused.png"))
    view.feed = feed; resize()
    try checks.expect("An identical feed keeps the reason", tasks.refusals["d"] == reason)
    press(" ", code: 49)
    try checks.expect("The circle takes the next press at once; pressing again clears the reason", completed == ["d", "d"] && tasks.reopening == ["d"] && tasks.refusals["d"] == nil)
    // Success answered before the feed shows it: the circle shows the answer and takes presses; the feed then agrees.
    view.settle(taskID: "d", done: false); resize()
    try checks.expect("settle(done: false) on success: no mark, drawn open while the feed still says done, no announcement",
        tasks.reopening.isEmpty && tasks.pending.isEmpty && value(circle("d")) == 0 && announced.count == 1 && focused() == "d")
    feed.tasks[3].done = false; view.feed = feed; resize()
    try checks.expect("…and the feed agreeing changes nothing more", value(circle("d")) == 0 && tasks.reopening.isEmpty && changed.filter { $0 == "d" }.count == 3)
    // A completion refused: its row goes back open with the reason and the verb says «completar».
    window.makeFirstResponder(circle("b")); press(" ", code: 49)
    try checks.expect("Space completes «Revisar el copy» (Budgy)", completed.last == "b" && tasks.pending == ["b"])
    view.settle(taskID: "b", done: false, refusal: "sin permiso"); resize()
    try checks.expect("A refused completion: open again with its reason, focus on it, «No se pudo completar «Revisar el copy»: sin permiso»",
        tasks.pending.isEmpty && value(circle("b")) == 0 && tasks.refusals["b"] == "sin permiso" && focused() == "b"
            && announced.last == "No se pudo completar «Revisar el copy»: sin permiso")
    var moved = feed; moved.tasks[1].done = true; view.feed = moved; resize()
    try checks.expect("The task changing elsewhere drops the reason", tasks.refusals["b"] == nil)
    view.feed = feed; resize()
    window.makeFirstResponder(nil)

    // P2. «Hechas» under more open tasks than room: unfolded, the rows scroll and every done task is reachable.
    var crowded = ShellNotchFeed()
    crowded.activeTaskID = "o1"; crowded.switchTitle = "Cambiar a esta tarea"
    crowded.tasks = (1...7).map { ShellNotchTask(id: "o\($0)", title: "Pendiente \($0)", detail: "Budgy · Todoist", done: false, tint: green) }
        + (1...5).map { ShellNotchTask(id: "h\($0)", title: "Hecha \($0)", detail: "CutMax · Notion", done: true, tint: violet) }
    tasks.doneFolded = true
    view.feed = crowded; resize()
    try checks.expect("Folded, seven open tasks past the room scroll: seven rows, then «Hechas 5», nothing counted as hidden",
        tasks.scrolls && tasks.circles.count == 7 && tasks.rows.last?.row == .group(done: 5) && tasks.hiddenCount == 0
            && CGFloat(view.state.contentHeight) == CGFloat(ShellNotchState.maxContentHeight))
    let fold = tasks.scroll.rows.subviews.first { $0 is NotchFoldButton } as! NSButton
    fold.performClick(nil); resize()
    let scroll = tasks.scroll, band = NotchBlockList.fade
    func visible(_ check: NotchCheck) -> Bool {
        let row = check.frame.insetBy(dx: 0, dy: -12), shown = scroll.contentView.bounds
        return row.minY >= shown.minY + band - 0.5 && row.maxY <= shown.maxY - band + 0.5
    }
    let doneCircles = tasks.circles.filter(\.done)
    let rests = tasks.rows.map { $0.y - band }
    try checks.expect("Unfolded: the rows scroll, «Hechas» goes up and all five done tasks show wholly between the fades (\(scroll.contentView.bounds))",
        tasks.scrolls && scroll.maxOffset > 0 && doneCircles.count == 5 && doneCircles.allSatisfy(visible)
            && fold.frame.minY >= scroll.contentView.bounds.minY && scroll.scrollable == (true, false) && tasks.hiddenCount == 0
            && rests.contains(scroll.offset) && rests.contains(scroll.maxOffset))
    let keys = view.keyViews
    try checks.expect("Tab reaches all seven open and five done circles and «Hechas», in the rows' order",
        keys.filter { $0 is NotchCheck }.count == 12 && keys.contains { $0 === fold }
            && keys.compactMap { ($0 as? NotchCheck)?.taskID } == (1...7).map { "o\($0)" } + (1...5).map { "h\($0)" })
    try snapshot(view, root.appendingPathComponent("notch-settle-tasks-hechas-scrolled.png"))
    let firstOpen = tasks.circles.first { $0.taskID == "o1" }!, lastDone = tasks.circles.first { $0.taskID == "h5" }!
    try checks.expect("The first open row is scrolled out of view before it takes focus", !visible(firstOpen))
    window.makeFirstResponder(firstOpen); resize()
    try checks.expect("Focus on it brings it wholly into view (\(scroll.offset))", visible(firstOpen) && scroll.offset == 0)
    let secondDone = tasks.circles.first { $0.taskID == "h2" }!
    window.makeFirstResponder(secondDone); resize()
    try checks.expect("Focus moving down to a row below brings it in and rests on a row's top, not mid-row (\(scroll.offset))",
        visible(secondDone) && rests.contains(scroll.offset) && scroll.offset > 0 && scroll.offset < scroll.maxOffset)
    window.makeFirstResponder(lastDone); resize()
    try checks.expect("Focus on the last done one brings it back above the bottom fade (\(scroll.offset))", visible(lastDone) && scroll.offset == scroll.maxOffset)
    window.makeFirstResponder(nil)
    scroll.scroll(to: 30); scroll.restOnRow(animated: false)
    let tops = tasks.rows.map { $0.y - band }
    try checks.expect("After a scroll the rows rest on a row's top (\(scroll.offset))", tops.contains(scroll.offset) || scroll.offset == scroll.maxOffset)
    scroll.scroll(to: 0); resize()
    let point = NSPoint(x: 120, y: band + 20)
    tasks.hover(at: point)
    let atTop = tasks.hoveredID
    scroll.scroll(to: NotchTasksView.rowHeight); tasks.hover(at: point)
    try checks.expect("The pointer finds the row under it as the rows scroll (\(atTop ?? "-") then \(tasks.hoveredID ?? "-"))", atTop == "o1" && tasks.hoveredID == "o2")
    tasks.hover(at: NSPoint(x: 120, y: -40))
    scroll.scroll(to: scroll.maxOffset); fold.performClick(nil); resize()
    try checks.expect("Folded again: the seven open rows still scroll, the end comes back within the shorter rows and rests on a row (\(scroll.offset))",
        tasks.scrolls && tasks.circles.count == 7 && scroll.offset <= scroll.maxOffset && tasks.rows.map { $0.y - band }.contains(scroll.offset))
    scroll.scroll(to: 0)

    // P0 Bloque. The same refused reopen in the block's checklist; P1 checkbox focused.
    view.state.tab = .block
    var block = feed
    block.tasks = []; block.activeTaskID = "t1"; block.nextBlock = "16:00 · Escribir memoria"
    block.blockTasks = [ShellNotchTask(id: "t1", title: "Conectar pagos con Stripe", detail: "Budgy · Todoist", done: false, tint: green),
        ShellNotchTask(id: "t2", title: "Revisar el copy", detail: "Budgy · Todoist", done: false, tint: green),
        ShellNotchTask(id: "t3", title: "Revisar el copy", detail: "CutMax · Notion", done: false, tint: violet),
        ShellNotchTask(id: "t4", title: "Carrusel de lanzamiento", detail: "Budgy · Todoist", done: true, tint: green)]
    view.feed = block; resize()
    func blockCircle(_ id: String) -> NotchCheck? { view.blockChecks.first { !$0.isHidden && $0.taskID == id } }
    try checks.expect("Bloque's circles are checkboxes named by task, project and origin («en curso» on the active one)",
        view.blockChecks.filter { !$0.isHidden }.allSatisfy { $0.accessibilityRole() == .checkBox }
            && blockCircle("t1")?.accessibilityLabel() == "Conectar pagos con Stripe, Budgy · Todoist, en curso"
            && blockCircle("t2")?.accessibilityLabel() == "Revisar el copy, Budgy · Todoist" && blockCircle("t3")?.accessibilityLabel() == "Revisar el copy, CutMax · Notion"
            && value(blockCircle("t4")) == 1 && value(blockCircle("t2")) == 0 && blockCircle("t2")?.accessibilityHelp() == "Espacio o Retorno: completar · S: cambiar a esta tarea")
    window.makeFirstResponder(blockCircle("t3")); resize()
    try snapshot(view, root.appendingPathComponent("notch-settle-block-checkbox-focused.png"))
    try checks.expect("A focused Bloque checkbox shows its ring", NotchKeyboard.showsFocus(blockCircle("t3")!))
    changed = []; completed = []; announced = []
    window.makeFirstResponder(blockCircle("t4")); press(" ", code: 49)
    try checks.expect("Bloque: Space reopens the done «Carrusel de lanzamiento»: asked once, drawn open, value change announced",
        completed == ["t4"] && view.blockPending["t4"] == false && value(blockCircle("t4")) == 0 && changed == ["t4"])
    view.feed = block; resize(); press(" ", code: 49)
    try checks.expect("Bloque: the checklist back identical, a second press asks nothing", completed == ["t4"] && view.blockPending["t4"] == false)
    view.settle(taskID: "t4", done: true, refusal: reason); resize()
    let blockTexts = drawnTexts(view)
    try checks.expect("Bloque: settle(refusal:) releases it, done again, the reason under its title, focus kept, announced once",
        view.blockPending.isEmpty && value(blockCircle("t4")) == 1 && focused() == "t4" && blockTexts.contains("⚠︎ " + reason)
            && blockCircle("t4")?.accessibilityLabel() == "Carrusel de lanzamiento, Budgy · Todoist. " + reason
            && announced == ["No se pudo reabrir «Carrusel de lanzamiento»: " + reason] && changed == ["t4", "t4"])
    try snapshot(view, root.appendingPathComponent("notch-settle-block-refused.png"))
    press(" ", code: 49)
    try checks.expect("Bloque: the next press is taken at once and clears the reason", completed == ["t4", "t4"] && view.blockRefusals["t4"] == nil)
    view.settle(taskID: "t4", done: false); resize()
    try checks.expect("Bloque: settle on success shows the answer before the feed and takes presses", view.blockPending.isEmpty && value(blockCircle("t4")) == 0)
    block.blockTasks[3].done = false; view.feed = block; resize()
    try checks.expect("Bloque: the feed agreeing clears the answer", view.blockSettled.isEmpty && value(blockCircle("t4")) == 0)
    view.settle(taskID: "nada", done: true, refusal: "x")
    try checks.expect("An unknown id changes nothing and announces nothing", announced.count == 1 && view.blockRefusals.isEmpty)
    try checks.expect("Settle checks stay hidden and inactive", !window.isVisible && !NSApp.isActive)
}
