import AppKit
@testable import AppShell

/// The open notch with tabs (Bloque, Tareas), the resting panel over a physical notch and «Hecha».
func notchTabChecks(_ root: URL, _ checks: Checks) throws {
    var running = ShellPresentation(phase: "running", clock: "42:10", objective: "Conectar pagos con Stripe", worked: "18 min", mode: "timer")
    let ready = ShellPresentation(phase: "ready", clock: "0:00", objective: "", worked: "", mode: "timer")
    var state = ShellNotchState(notchWidth: 180, notchHeight: 32, presentation: ready)
    try checks.expect("Without tabs, no session shows nothing over the notch", !state.resting && !state.present)
    state.tabsEnabled = true
    try checks.expect("Tabs on and a physical notch: a resting panel exactly the notch's size, not «shown»",
        state.resting && state.present && !state.shown && state.width == 180 && state.height == 32)
    state.hover(true)
    try checks.expect("Hovering the resting notch opens Tareas alone (no Bloque)",
        state.isOpen && state.tabs == [.tasks] && state.shownTab == .tasks
            && state.width == ShellNotchState.tabsWidth && state.height == 32 + ShellNotchState.tabBarHeight + state.contentHeight + ShellNotchState.margin)
    state.editing = true; state.hover(false)
    try checks.expect("Typing a task keeps the notch open after the pointer leaves", state.isOpen)
    state.editing = false; state.hover(false)
    var bare = state; bare.notchWidth = 0
    try checks.expect("A screen without a physical notch never rests a panel", !bare.resting && !bare.present)
    running.fraction = 0.45
    state.update(running)
    try checks.expect("A session adds Bloque and starts on it", state.tabs == [.block, .tasks] && state.shownTab == .block && !state.resting)

    var opened: [ShellNotchTab] = [], completed: [String] = [], actions: [ShellAction] = []
    var events = ShellNotchEvents()
    events.opened = { opened.append($0) }; events.complete = { completed.append($0) }
    let view = ShellNotchView(state: state) { actions.append($0) }
    view.events = events
    let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    func resize() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded() }
    var feed = ShellNotchFeed()
    let green = NSColor(srgbRed: 0.37, green: 0.84, blue: 0.63, alpha: 1), violet = NSColor(srgbRed: 0.61, green: 0.55, blue: 1, alpha: 1)
    feed.tasks = [ShellNotchTask(id: "a", title: "Conectar pagos con Stripe", detail: "Budgy · Todoist · 45 min", done: false, tint: green),
        ShellNotchTask(id: "b", title: "Tests del webhook", detail: "Budgy · Todoist · 20 min", done: false, tint: green),
        ShellNotchTask(id: "c", title: "Revisar la maqueta del notch", detail: "Deep Work · Notion", done: false, tint: violet),
        ShellNotchTask(id: "d", title: "Carrusel de lanzamiento", detail: "Budgy · Todoist", done: true, tint: green),
        ShellNotchTask(id: "e", title: "Escribir el changelog", detail: "Budgy · Todoist", done: true, tint: green)]
    feed.canCreate = true
    feed.sky = [NSColor(srgbRed: 1, green: 0.85, blue: 0.45, alpha: 1), NSColor(srgbRed: 1, green: 0.55, blue: 0.4, alpha: 1)]
    view.feed = feed
    resize()
    try snapshot(view, root.appendingPathComponent("notch-tab-folded.png"))
    view.state.hover(true); resize()
    try checks.expect("Opening on Bloque shows Pausar and Terminar (no Descanso) and tells composition", opened.last == .block
        && view.buttons["toggle"]?.isHidden == false && view.buttons["finish"]?.isHidden == false
        && view.tabButtons.count == 2)
    try snapshot(view, root.appendingPathComponent("notch-tab-block.png"))
    var joined = 0
    view.events.join = { joined += 1 }
    view.feed.join = "Reunión semanal con el equipo de CutMax"; resize()
    let join = view.buttons["join"]!, others = ["toggle", "extend", "finish", "more"].compactMap { view.buttons[$0] }.filter { !$0.isHidden }
    try checks.expect("«Unirse» on Bloque covers no control, tab nor the status", !join.isHidden && others.count >= 2
        && (others.map(\.frame) + view.tabButtons.values.map(\.frame) + [view.blockStatusRect]).allSatisfy { !$0.intersects(join.frame) })
    join.performClick(nil)
    try checks.expect("«Unirse» asks once, on a click", joined == 1)
    try snapshot(view, root.appendingPathComponent("notch-tab-join.png"))
    view.tabButtons[.tasks]!.performClick(nil); resize()
    try checks.expect("«Unirse» is on Tareas too", !join.isHidden && join.frame.maxX < view.sessionSummaryLeft)
    view.feed.join = nil; resize()
    try checks.expect("Without a meeting there is no «Unirse»", join.isHidden)
    let tasks = view.tasksView!
    try checks.expect("Tareas: a click on its tab shows the list, hides the session buttons and tells composition",
        view.state.shownTab == .tasks && opened.last == .tasks && !tasks.isHidden && view.buttons["toggle"]?.isHidden == true)
    try checks.expect("Tareas: open tasks first, «Hechas 2» folded, «Nueva tarea» shown",
        tasks.rows.compactMap { if case .task(let task) = $0.row { return task.id } else { return nil } } == ["a", "b", "c"]
            && tasks.rows.contains { $0.row == .group(done: 2) } && !tasks.field.isHidden)
    try snapshot(view, root.appendingPathComponent("notch-tab-tasks.png"))
    let crowded = NotchTasksView()
    crowded.frame = NSRect(x: 0, y: 0, width: 400, height: 4 * NotchTasksView.rowHeight + NotchTasksView.footerHeight)
    crowded.update(tasks: (1...5).map { ShellNotchTask(id: "t\($0)", title: "T\($0)", detail: "", done: false) }, more: 0, canCreate: true)
    crowded.activeID = "t5"; crowded.layout()
    let activeRow = crowded.rows.first { $0.row == NotchTasksView.Row.task(ShellNotchTask(id: "t5", title: "T5", detail: "", done: false)) }
    try checks.expect("Tareas: open tasks past the room scroll (every row loaded, no «+N más»); the task being worked on is seen without scrolling",
        crowded.scrolls && crowded.circles.count == 5 && !crowded.rows.contains { if case .overflow = $0.row { true } else { false } }
            && activeRow.map { $0.y + NotchTasksView.rowHeight <= crowded.scroll.contentView.bounds.maxY - NotchBlockList.fade } == true)
    let first = tasks.circles.first { $0.taskID == "a" }!
    first.performClick(nil)
    try checks.expect("Tareas: a click on the circle completes it at once and asks the organizer", completed == ["a"] && tasks.pending == ["a"])
    first.performClick(nil)
    try checks.expect("Tareas: a second click while pending writes nothing more", completed == ["a"])
    feed.tasks[0].done = true; view.feed = feed
    try checks.expect("A task the feed shows done flashes «Hecha»; its press still waits for the answer", view.flashing && tasks.pending == ["a"])
    view.settle(taskID: "a", done: true)
    try checks.expect("The organizer's answer clears the local mark", tasks.pending.isEmpty)
    tasks.doneFolded = false; resize()
    try snapshot(view, root.appendingPathComponent("notch-tab-tasks-done.png"))
    let unchanged = view.feed; view.feed = unchanged
    try checks.expect("An equal feed changes nothing", view.feed == unchanged)
    view.tabButtons[.block]!.performClick(nil); resize()
    view.state.hover(false); view.state.update(ready); resize()
    try checks.expect("Ending the session folds the notch", !view.state.isOpen && view.state.resting)
    try snapshot(view, root.appendingPathComponent("notch-resting.png"))
    view.state.hover(true); resize()
    try snapshot(view, root.appendingPathComponent("notch-resting-open.png"))
    try checks.expect("Left on Bloque, the resting notch opens on Tareas", view.state.tab == .block && view.state.shownTab == .tasks
        && view.state.tabs == [.tasks] && view.buttons["toggle"]?.isHidden == true)
    try checks.expect("Notch tabs stay hidden and inactive", !window.isVisible && !NSApp.isActive && actions.isEmpty)
}
