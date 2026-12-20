import AppKit
@testable import AppShell

/// Audit round 3 of the tabbed notch: every task row answers without a pointer what it answers with one (VoiceOver's custom
/// actions «Completar»/«Reabrir», the switch and «Borrar»; on a focused row ⌫ deletes, S switches, Space/Return completes or
/// reopens, and the row shows its ring, bin and switch); a done circle reopens its task; focus follows its task by id when
/// the list reorders; the scrolled checklist keeps a band for each fade and whole rows between them; and the panel's
/// accessibility help lists its keys. Frames go to the run directory as notch-rows-*.png.
func notchRowActionChecks(_ root: URL, _ checks: Checks) throws {
    var running = ShellPresentation(phase: "running", clock: "32:10", objective: "Bloque de Budgy · pagos", worked: "27 min", mode: "timer", today: "Hoy 2 h 10")
    running.progress = "27:50 de 60:00"; running.fraction = 27.8 / 60; running.planned = "60 min"
    var state = ShellNotchState(notchWidth: 185, notchHeight: 32, presentation: running)
    state.tabsEnabled = true; state.tab = .tasks; state.hover(true)
    var completed: [String] = [], deleted: [String] = [], switched: [String] = []
    var events = ShellNotchEvents()
    events.complete = { completed.append($0) }; events.extend = {}; events.discard = {}
    events.delete = { deleted.append($0) }; events.switchTask = { switched.append($0) }
    let view = ShellNotchView(state: state) { _ in }
    view.events = events
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = NSView(frame: window.contentLayoutRect); window.contentView!.addSubview(view)
    NotchKeyboard.keyOverride = { $0 === window }
    defer { NotchKeyboard.keyOverride = nil }
    func resize() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded(); view.layout() }
    /// A key to the focused control; `layout: false` looks at the moment right after it, before the next layout pass.
    func press(_ characters: String, code: UInt16, layout: Bool = true) {
        (window.firstResponder as NSResponder?)?.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
        if layout { resize() }
    }
    let green = NSColor(srgbRed: 0.37, green: 0.84, blue: 0.63, alpha: 1), violet = NSColor(srgbRed: 0.61, green: 0.55, blue: 1, alpha: 1)
    var feed = ShellNotchFeed()
    feed.activeTaskID = "a"; feed.blockTask = "Conectar pagos con Stripe"; feed.switchTitle = "Cambiar a esta tarea"; feed.canCreate = true
    feed.tasks = [ShellNotchTask(id: "a", title: "Conectar pagos con Stripe", detail: "Budgy · Todoist", done: false, tint: green),
        ShellNotchTask(id: "b", title: "Tests del webhook", detail: "Budgy · Todoist", done: false, tint: green),
        ShellNotchTask(id: "c", title: "Revisar la maqueta del notch", detail: "Deep Work · Notion", done: false, tint: violet),
        ShellNotchTask(id: "d", title: "Carrusel de lanzamiento", detail: "Budgy · Todoist", done: true, tint: green)]
    view.feed = feed; resize()
    let tasks = view.tasksView!
    tasks.doneFolded = false; resize()
    func circles() -> [NotchCheck] { tasks.circles }
    func circle(_ id: String) -> NotchCheck? { circles().first { $0.taskID == id } }
    func actions(_ id: String) -> [String] { circle(id)?.accessibilityCustomActions()?.map(\.name) ?? [] }
    func perform(_ name: String, on id: String) -> Bool { circle(id)?.accessibilityCustomActions()?.first { $0.name == name }?.handler?() ?? false }

    // 1. VoiceOver: each row's circle carries the row's actions, the same a pointer gets.
    try checks.expect("VoiceOver actions per row: the active task «Completar · Borrar», another «Completar · Cambiar a esta tarea · Borrar», a done one «Reabrir» (\(["a", "b", "c", "d"].map(actions)))",
        actions("a") == ["Completar", "Borrar"] && actions("b") == ["Completar", "Cambiar a esta tarea", "Borrar"]
            && actions("c") == ["Completar", "Cambiar a esta tarea", "Borrar"] && actions("d") == ["Reabrir"])
    try checks.expect("A done circle is an enabled checkbox (value 1) named by its task and origin, in the Tab loop; open ones have value 0",
        circle("d")?.isEnabled == true && circle("d")?.accessibilityRole() == .checkBox && circle("d")?.accessibilityValue() as? NSNumber == 1
            && circle("d")?.accessibilityLabel() == "Carrusel de lanzamiento, Budgy · Todoist"
            && circle("b")?.accessibilityLabel() == "Tests del webhook, Budgy · Todoist" && circle("b")?.accessibilityValue() as? NSNumber == 0
            && circle("a")?.accessibilityLabel() == "Conectar pagos con Stripe, Budgy · Todoist, en curso" && view.keyViews.contains { $0 === circle("d") })
    try checks.expect("Each circle's help names its keys (\(circle("b")?.accessibilityHelp() ?? ""))",
        circle("b")?.accessibilityHelp() == "Espacio o Retorno: completar · ⌫: borrar (se puede deshacer) · S: cambiar a esta tarea"
            && circle("d")?.accessibilityHelp() == "Espacio o Retorno: reabrir")
    let help = view.accessibilityHelp() ?? ""
    try checks.expect("The open panel's accessibility help lists its keys: ⌘⇧B, ⌃⌥B, Tab, Espacio, ⌫, S and Esc",
        ["⌘⇧B", "⌃⌥B", "Tab", "Espacio", "⌫", "S cambia", "Esc"].allSatisfy { help.contains($0) })

    // 2. Keyboard: the focused row shows its ring, wash, bin and switch; S switches, ⌫ deletes.
    window.makeFirstResponder(circle("b"))
    resize()
    try checks.expect("A focused row shows its ring and, as on hover, its bin and switch",
        tasks.focusedID == "b" && tasks.highlightedID == "b" && NotchKeyboard.showsFocus(circle("b")!) && !tasks.trash.isHidden && tasks.trash.taskID == "b"
            && !tasks.swap.isHidden && tasks.swap.taskID == "b" && tasks.swap.toolTip == "Cambiar a esta tarea (S)"
            && tasks.trash.frame.minY >= NotchTasksView.rowHeight && tasks.trash.frame.maxY <= 2 * NotchTasksView.rowHeight)
    try snapshot(view, root.appendingPathComponent("notch-rows-tasks-focused.png"))
    press("s", code: 1)
    try checks.expect("S on a focused row switches the block to it once", switched == ["b"] && deleted.isEmpty && completed.isEmpty)
    press("\u{7f}", code: 51)
    try checks.expect("⌫ on a focused row deletes its task once and hides the row at once", deleted == ["b"] && !tasks.tasks.contains { $0.id == "b" })
    try checks.expect("…focus stays in the list, on the row that took its place («c»), which now shows the bin",
        (window.firstResponder as? NotchCheck)?.taskID == "c" && tasks.highlightedID == "c" && tasks.trash.taskID == "c")
    feed.tasks.remove(at: 1); feed.undo = ShellNotchUndoNotice(text: "borrada", detail: "Tests del webhook")
    view.feed = feed; resize()
    try checks.expect("…and the footer offers «Tests del webhook · borrada» with «Deshacer»", !tasks.undoButton.isHidden)
    try snapshot(view, root.appendingPathComponent("notch-rows-tasks-deleted.png"))
    feed.undo = nil; view.feed = feed; resize()

    // 3. Completing moves a row to «Hechas» once answered: focus follows it there by id; Space on it reopens it and focus
    // comes back.
    window.makeFirstResponder(circle("a")); resize()
    let firstCircle = circle("a")
    press(" ", code: 49)
    try checks.expect("Space on «a» completes it; while its answer is on its way the row stays first, drawn done, with the focus (round 8)",
        completed == ["a"] && tasks.pending == ["a"] && (window.firstResponder as? NotchCheck)?.taskID == "a"
            && window.firstResponder === firstCircle && (window.firstResponder as? NotchCheck)?.done == true
            && tasks.rows.first.map { if case .task(let task) = $0.row { task.id == "a" } else { false } } == true)
    press(" ", code: 49)
    try checks.expect("Space again while that change is on its way writes nothing", completed == ["a"])
    feed.tasks[0].done = true; view.feed = feed; resize()
    try checks.expect("The feed showing it done does not release the press (round 6): only the answer does", tasks.pending == ["a"])
    view.settle(taskID: "a", done: true); resize()
    try checks.expect("Confirmed done: it moves under «Hechas», the focus with it (another circle); its checkbox reads «Conectar pagos con Stripe, Budgy · Todoist», value 1",
        (window.firstResponder as? NotchCheck)?.taskID == "a" && window.firstResponder !== firstCircle
            && circle("a")?.accessibilityLabel() == "Conectar pagos con Stripe, Budgy · Todoist"
            && circle("a")?.accessibilityValue() as? NSNumber == 1
            && actions("a") == ["Reabrir"])
    press("\r", code: 36)
    try checks.expect("Return on the done circle reopens it (composition's complete), drawn open at once, focus following it back up",
        completed == ["a", "a"] && tasks.reopening == ["a"] && circle("a")?.done == false && (window.firstResponder as? NotchCheck)?.taskID == "a"
            && tasks.rows.first.map { if case .task(let task) = $0.row { task.id == "a" } else { false } } == true)
    feed.tasks[0].done = false; view.feed = feed; resize()
    try checks.expect("The feed agreeing keeps the mark until the answer", tasks.reopening == ["a"] && circle("a")?.done == false)
    view.settle(taskID: "a", done: false); resize()
    try checks.expect("Once the organizer answers, the local mark goes", tasks.reopening.isEmpty && circle("a")?.done == false)
    try checks.expect("VoiceOver's «Borrar» deletes too", perform("Borrar", on: "c") && deleted == ["b", "c"])
    try checks.expect("VoiceOver's «Completar» completes", perform("Completar", on: "a") && completed == ["a", "a", "a"])
    window.makeFirstResponder(nil)

    // 4. Bloque: a done circle reopens; focus follows its task by id across the reorder.
    view.state.tab = .block
    feed.tasks = []; feed.blockTask = "Conectar pagos con Stripe"; feed.activeTaskID = "t1"; feed.nextBlock = "16:00 · Escribir memoria"
    let titles = ["Conectar pagos con Stripe", "Tests del webhook", "Revisar la maqueta del notch", "Carrusel de lanzamiento"]
    func blockFeed(done: Set<String>) -> ShellNotchFeed {
        var f = feed
        f.blockTasks = (1...4).map { ShellNotchTask(id: "t\($0)", title: titles[$0 - 1], detail: "", done: done.contains("t\($0)"), tint: green) }
        return f
    }
    completed = []
    view.feed = blockFeed(done: ["t4"]); resize()
    func blockCircles() -> [NotchCheck] { view.blockChecks.filter { !$0.isHidden } }
    try checks.expect("Bloque: a done circle is an enabled checkbox with value 1 in the Tab loop",
        blockCircles().map(\.taskID) == ["t1", "t2", "t3", "t4"] && blockCircles()[3].isEnabled
            && blockCircles()[3].accessibilityLabel() == "Carrusel de lanzamiento" && blockCircles()[3].accessibilityRole() == .checkBox
            && blockCircles()[3].accessibilityValue() as? NSNumber == 1 && view.keyViews.contains { $0 === blockCircles()[3] })
    window.makeFirstResponder(blockCircles()[1])
    press(" ", code: 49)
    try checks.expect("Bloque: Space on «Tests del webhook» completes it, drawn done at once", completed == ["t2"] && blockCircles()[1].done)
    view.feed = blockFeed(done: ["t2", "t4"]); view.settle(taskID: "t2", done: true); resize()
    try checks.expect("Bloque: when it moves down with the done ones, the focus follows it by id (row 3), not the row it was on",
        blockCircles().map(\.taskID) == ["t1", "t3", "t2", "t4"] && window.firstResponder === blockCircles()[2]
            && blockCircles()[2].accessibilityLabel() == "Tests del webhook" && blockCircles()[2].accessibilityValue() as? NSNumber == 1)
    press(" ", code: 49)
    try checks.expect("Bloque: Space on the done circle reopens it through composition's complete", completed == ["t2", "t2"] && !blockCircles()[2].done)
    view.feed = blockFeed(done: ["t4"]); view.settle(taskID: "t2", done: false); resize()
    try checks.expect("Bloque: reopened, it goes back up and the focus with it", window.firstResponder === blockCircles()[1] && blockCircles()[1].taskID == "t2")
    window.makeFirstResponder(nil)

    // 5. The unfolded, scrolled checklist: a band for each fade inside the list, whole rows between them.
    var long = feed
    long.blockTasks = (1...12).map { ShellNotchTask(id: "t\($0)", title: "Tarea \($0)", detail: "", done: false, tint: green) }
    view.feed = long; resize()
    (view.buttons["moreTasks"] as! NotchTextButton).performClick(nil); resize()
    let list = view.blockList!, row = ShellNotchView.blockTaskRow, fade = NotchBlockList.fade
    let viewport = list.frame.height - 2 * fade
    try checks.expect("Scrolling list: a \(fade) pt band at each end, a viewport of \(list.visibleRows) whole rows between them (\(list.frame.height))",
        view.blockListScrolls && list.inset == fade && viewport.truncatingRemainder(dividingBy: row) == 0 && list.visibleRows == Int(viewport / row)
            && list.rows.frame.height == 12 * row + 2 * fade && view.blockChecks[0].frame.minY == fade + 1 && list.rows.titleRect(0).minY == fade + 4)
    try checks.expect("At the top no fade covers the first row, the bottom fade lies over the band past the last whole row",
        list.scrollable == (false, true) && view.blockChecks[0].frame.minY >= list.contentView.bounds.minY + fade
            && view.blockChecks[list.visibleRows - 1].frame.maxY <= list.contentView.bounds.maxY - fade)
    list.contentView.scroll(to: NSPoint(x: 0, y: 4 * row + 9)); list.reflectScrolledClipView(list.contentView)
    list.restOnRow(animated: false)
    let visible = list.contentView.bounds
    try checks.expect("After a scroll the list rests on whole rows: rows 5–\(4 + list.visibleRows) wholly between the fades (\(visible))",
        visible.minY == 4 * row && list.scrollable == (true, true)
            && view.blockChecks[4].frame.minY >= visible.minY + fade && view.blockChecks[4 + list.visibleRows - 1].frame.maxY <= visible.maxY - fade)
    try snapshot(view, root.appendingPathComponent("notch-rows-block-scrolled.png"))
    window.makeFirstResponder(view.blockChecks[10])
    let revealed = list.contentView.bounds
    try checks.expect("Focusing a row below brings it wholly above the bottom fade, by whole rows (\(revealed))",
        revealed.minY.truncatingRemainder(dividingBy: row) == 0 && view.blockChecks[10].frame.maxY <= revealed.maxY - fade
            && view.blockChecks[10].frame.minY >= revealed.minY + fade)
    window.makeFirstResponder(view.blockChecks[1])
    let back = list.contentView.bounds
    try checks.expect("…and a row above, wholly under the top fade's band (\(back))", back.minY == row && view.blockChecks[1].frame.minY >= back.minY + fade)
    window.makeFirstResponder(nil)
    (view.buttons["moreTasks"] as! NotchTextButton).performClick(nil); resize()
    try checks.expect("Folded again, the list fits: no bands, rows from the top", list.inset == 0 && view.blockChecks[0].frame.minY == 1
        && list.rows.frame.height == CGFloat(view.blockListRows) * row)
    try checks.expect("Row actions stay hidden and inactive", !window.isVisible && !NSApp.isActive)
}
