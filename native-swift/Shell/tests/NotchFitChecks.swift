import AppKit
@testable import AppShell

/// The compact tabbed notch: tabs right under the physical notch, every tab's panel ends 16 pt under its content with
/// no empty band and the tabs' heights stay close, Bloque's layout with a white «Pausar», «15 min» when composition
/// can extend the block, «Descartar bloque» in its ··· menu, its checklist («y N más») and «Después · …», the «Bloque descartado · Deshacer» wings after it, the hover bin of Tareas
/// with «title · borrada · Deshacer» in its footer, and the collapsed shapes. Storyboard frames (dark only: the notch
/// is always black) go to the run directory as notch-fit-*.png.
func notchFitChecks(_ root: URL, _ checks: Checks) throws {
    var running = ShellPresentation(phase: "running", clock: "32:10", objective: "Bloque de Budgy · pagos", worked: "27 min", mode: "timer")
    running.progress = "27:50 de 60:00"; running.fraction = 27.8 / 60; running.planned = "60 min";
    var paused = ShellPresentation(phase: "paused", clock: "32:10", objective: running.objective, worked: "27 min", mode: "timer")
    paused.progress = running.progress; paused.fraction = running.fraction; paused.planned = running.planned
    let ready = ShellPresentation(phase: "ready", clock: "0:00", objective: "", worked: "", mode: "timer")

    var state = ShellNotchState(notchWidth: 185, notchHeight: 32, presentation: running)
    state.tabsEnabled = true; state.tab = .block; state.hover(true)
    var discarded = 0, deleted: [String] = [], actions: [ShellAction] = [], undos = 0, extended = 0, completed: [String] = []
    var events = ShellNotchEvents()
    events.discard = { discarded += 1 }; events.delete = { deleted.append($0) }; events.undo = { undos += 1 }
    events.extend = { extended += 1 }; events.complete = { completed.append($0) }
    let view = ShellNotchView(state: state) { actions.append($0) }
    view.events = events
    let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    func resize() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded(); view.layout() }
    var feed = ShellNotchFeed()
    feed.blockTask = "Conectar pagos con Stripe"; feed.activeTaskID = "a"
    let green = NSColor(srgbRed: 0.37, green: 0.84, blue: 0.63, alpha: 1)
    feed.tasks = [ShellNotchTask(id: "a", title: "Conectar pagos con Stripe", detail: "Budgy · Todoist · 45 min", done: false, tint: green),
        ShellNotchTask(id: "b", title: "Tests del webhook", detail: "Budgy · Todoist · 20 min", done: false, tint: green),
        ShellNotchTask(id: "c", title: "Carrusel de lanzamiento", detail: "Budgy · Todoist", done: true, tint: green)]
    feed.canCreate = true
    view.feed = feed
    resize()

    /// Bands of the panel (under the tab bar) with no drawn pixel: the largest inside, and the one at the bottom.
    func emptyBands() throws -> (inner: Int, bottom: Int, side: Int) {
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        let scale = CGFloat(rep.pixelsHigh) / view.bounds.height
        func lit(_ x: Int, _ y: Int) -> Bool {
            guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
            return max(color.redComponent, color.greenComponent, color.blueComponent) > 0.04
        }
        let top = Int(view.contentTop * scale), bottom = rep.pixelsHigh, inset = Int(30 * scale)
        // One flag per pixel row under the tab bar: anything drawn across the panel (corners left out).
        let rows = (top..<bottom).map { y in stride(from: inset, to: rep.pixelsWide - inset, by: 2).contains { lit($0, y) } }
        let tail = rows.reversed().prefix { !$0 }.count
        var inner = 0, run = 0
        for value in rows.dropLast(tail) { run = value ? 0 : run + 1; inner = max(inner, run) }
        var left = 0
        while left < rep.pixelsWide / 2, !(top..<bottom - tail).contains(where: { lit(left, $0) }) { left += 1 }
        return (Int(CGFloat(inner) / scale), Int(CGFloat(tail) / scale), Int(CGFloat(left) / scale))
    }

    /// Every string a render of `target` shows: what the notch draws and the visible buttons' and fields' text.
    func shownText(_ target: NSView) -> [String] {
        var drawn: [String] = []
        NotchText.drawn = { drawn.append($0) }
        defer { NotchText.drawn = nil }
        let rep = target.bitmapImageRepForCachingDisplay(in: target.bounds)!
        target.cacheDisplay(in: target.bounds, to: rep)
        func walk(_ view: NSView) -> [String] {
            guard !view.isHidden else { return [] }
            var own: [String] = []
            if let button = view as? NotchButton { own = [button.caption] }
            else if let button = view as? NSButton { own = [button.title] }
            else if let field = view as? NSTextField { own = [field.stringValue] }
            return own + view.subviews.flatMap(walk)
        }
        return drawn + target.subviews.flatMap(walk)
    }
    func occurrences(_ text: String, in target: NSView) -> Int {
        shownText(target).reduce(0) { $0 + $1.lowercased().components(separatedBy: text.lowercased()).count - 1 }
    }
    try checks.expect("Bloque: compact width (400 pt of content, 16 pt margins) unless the session's wings are wider",
        view.contentWidth == CGFloat(view.state.width) - 32 && view.state.width == max(185 + 2 * ShellNotchState.sessionWing + 60, ShellNotchState.tabsWidth))
    try checks.expect("Bloque: the panel ends 16 pt under the controls row (\(view.state.height) = \(view.contentTop) + \(view.blockHeight) + 16)",
        CGFloat(view.state.height) == view.contentTop + view.blockHeight + 16 && view.buttons["more"].map { !$0.isHidden } == true)
    var bands = try emptyBands()
    try checks.expect("Bloque running: no empty band over 24 pt and ≤16 pt at the bottom (\(bands))", bands.inner <= 24 && bands.bottom <= 18 && bands.side <= 18)
    try checks.expect("Bloque running: «En curso» once, top right; the task is the title, the objective and the length its context",
        occurrences("En curso", in: view) == 1 && occurrences("en pausa", in: view) == 0 && view.blockTitleText == "Conectar pagos con Stripe"
            && view.blockContextText == "Bloque de Budgy · pagos · 60 min" && occurrences("restantes", in: view) == 1)
    try snapshot(view, root.appendingPathComponent("notch-fit-block-running.png"))
    try checks.expect("Tabs sit 2 pt under the physical notch (no black band over them) and the content 8 pt under the tabs",
        view.tabFrame(0).minY == 32 + 2 && view.tabFrame(0).height == 28 && view.contentTop == view.tabFrame(0).maxY + 8)
    /// The brightest pixel inside a button, sampled from the panel's render (the caption's glyphs left out by a margin).
    func fill(_ button: NSView) -> CGFloat {
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        let scale = CGFloat(rep.pixelsHigh) / view.bounds.height
        let x = Int((button.frame.maxX - 6) * scale), y = Int(button.frame.midY * scale)
        guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return 1 }
        return max(color.redComponent, color.greenComponent, color.blueComponent)
    }
    let pause = view.buttons["toggle"] as! NotchButton, extend = view.buttons["extend"] as! NotchButton, finish = view.buttons["finish"] as! NotchButton
    try checks.expect("«Pausar» is the one white pill (fill \(fill(pause))); «15 min» and «Terminar bloque» are muted (\(fill(extend)), \(fill(finish)))",
        fill(pause) > 0.85 && [extend, finish].allSatisfy { fill($0) < 0.35 && fill($0) > 0.15 })
    // Pressed as the pointer does: AppKit follows it from the click until the button is let go.
    let rest = fill(extend), inside = extend.convert(NSPoint(x: extend.bounds.midX, y: extend.bounds.midY), to: nil)
    func mouse(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: inside, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    var held: (pressed: Bool, fill: CGFloat)?
    let action = extend.action, target = extend.target
    extend.target = nil; extend.action = nil
    let look = Timer(timeInterval: 0.02, repeats: false) { _ in
        MainActor.assumeIsolated { held = (extend.feedback.pressed, fill(extend)); NSApp.postEvent(mouse(.leftMouseUp), atStart: false) }
    }
    RunLoop.main.add(look, forMode: .common)
    extend.mouseDown(with: mouse(.leftMouseDown))
    extend.target = target; extend.action = action
    try checks.expect("A real press lights the control up while it is held, with the window not key (\(rest) → \(held?.fill ?? 0)), and lets go after",
        !window.isKeyWindow && held?.pressed == true && held!.fill > rest + 0.05 && !extend.feedback.pressed)
    let row = [pause, extend, finish]
    try checks.expect("Bloque: Pausar (112) · 15 min (104, +) on the left, Terminar bloque on the right, one 32 pt row; no «Iniciar descanso»",
        Set(row.map(\.frame.minY)).count == 1 && row.allSatisfy { $0.frame.height == 32 && !$0.isHidden } && pause.frame.width == 112 && extend.frame.width == 104
            && extend.frame.minX == pause.frame.maxX + 8 && finish.frame.maxX == view.contentLeft + view.contentWidth && finish.frame.minX > extend.frame.maxX + 8
            && pause.caption == "Pausar" && extend.caption == "15 min" && extend.image != nil && extend.toolTip == "Alargar el bloque 15 minutos"
            && finish.caption == "Terminar bloque")
    extend.performClick(nil)
    try checks.expect("«15 min» asks composition once and is no session command", extended == 1 && actions.isEmpty)
    view.events.extend = nil; resize()
    try checks.expect("Without an extend answer there is no «15 min»", extend.isHidden && !pause.isHidden && !finish.isHidden)
    view.events.extend = { extended += 1 }; resize()
    // «Descartar bloque» lives in the ··· menu, red, and answers composition once (no session command).
    let more = view.buttons["more"]!, menu = more.menu
    let item = menu?.items.first
    try checks.expect("The ··· menu holds «Descartar bloque» in the error colour, with its note that the calendar event stays",
        menu?.items.count == 1 && item?.title == "Descartar bloque" && item?.toolTip?.contains("evento del calendario se queda") == true
            && more.frame.maxX == view.contentLeft + view.contentWidth && more.frame.midY == view.tabFrame(0).midY)
    if let item, let target = item.target as? NSObject, let action = item.action { target.perform(action, with: item) }
    try checks.expect("«Descartar bloque» asks composition once and is no session command", discarded == 1 && actions.isEmpty)

    view.state.update(paused); resize()
    bands = try emptyBands()
    try checks.expect("Bloque paused: «Reanudar», same fit (\(bands))", (view.buttons["toggle"] as? NotchButton)?.caption == "Reanudar" && bands.inner <= 24 && bands.bottom <= 18)
    let pausedText = shownText(view)
    try checks.expect("Bloque paused: «En pausa» once, in the header where «En curso» was, «restantes» stays (\(pausedText.filter { $0.lowercased().contains("pausa") || $0.contains("curso") }))",
        occurrences("en pausa", in: view) == 1 && occurrences("en curso", in: view) == 0 && pausedText.contains("En pausa") && occurrences("restantes", in: view) == 1)
    try checks.expect("Paused, «15 min» keeps its place and «Iniciar descanso» stays hidden",
        !extend.isHidden && extend.frame.minX == pause.frame.maxX + 8 && extend.frame.width == 104)
    try snapshot(view, root.appendingPathComponent("notch-fit-block-paused.png"))
    var noTask = feed; noTask.blockTask = nil; view.feed = noTask; resize()
    try checks.expect("Bloque without a task: the objective is the title and the length the context",
        CGFloat(view.state.height) == view.contentTop + view.blockHeight + 16 && view.blockTitleText == "Bloque de Budgy · pagos" && view.blockContextText == "60 min")
    view.feed = feed

    // Bloque's checklist under the buttons: a circle per task, «y N más», «Después · …»; the panel grows to fit them.
    view.state.update(running)
    var listed = feed
    listed.blockTasks = [ShellNotchTask(id: "a", title: "Conectar pagos con Stripe", detail: "", done: false, tint: green),
        ShellNotchTask(id: "b", title: "Tests del webhook", detail: "", done: false, tint: green),
        ShellNotchTask(id: "c", title: "Carrusel de lanzamiento", detail: "", done: true, tint: green)]
    listed.nextBlock = "16:00 · Escribir memoria"
    view.feed = listed; resize()
    /// A circle's frame in the notch (they live in the checklist's scroll view).
    func inNotch(_ check: NSView) -> NSRect { view.convert(check.frame, from: check.superview) }
    var circles = view.blockChecks.filter { !$0.isHidden }
    bands = try emptyBands()
    try checks.expect("Bloque with 3 tasks: a circle per row, 26 pt apart, under the buttons; «Después · 16:00 · Escribir memoria» under them (\(bands))",
        circles.map(\.taskID) == ["a", "b", "c"] && circles.map(\.done) == [false, false, true] && inNotch(circles[0]).minY >= pause.frame.maxY + 8
            && zip(circles, circles.dropFirst()).allSatisfy { $1.frame.minY - $0.frame.minY == 26 } && circles.allSatisfy { inNotch($0).minX == view.contentLeft - 2 }
            && inNotch(circles.last!).maxY <= view.contentTop + view.blockNextTop && occurrences("Tests del webhook", in: view) == 1
            && occurrences("Después · 16:00 · Escribir memoria", in: view) == 1 && occurrences("más", in: view) == 0
            && bands.inner <= 24 && bands.bottom <= 18)
    try checks.expect("…and the panel ends 16 pt under «Después» (\(view.state.height) = \(view.contentTop) + \(view.blockHeight) + 16)",
        view.blockHeight == view.blockNextTop + 16 && view.blockHeight > 146 && CGFloat(view.state.height) == view.contentTop + view.blockHeight + 16)
    try snapshot(view, root.appendingPathComponent("notch-fit-block-tasks.png"))
    circles[0].performClick(nil)
    try checks.expect("A circle of Bloque completes its task at once and asks the organizer", completed == ["a"] && circles[0].done && actions.isEmpty)
    circles[0].performClick(nil)
    try checks.expect("A second click before the organizer answers writes nothing more", completed == ["a"] && circles[0].done)
    circles[2].performClick(nil)
    try checks.expect("A done task's circle reopens it (composition's complete), drawn open at once", completed == ["a", "c"] && !circles[2].done)
    // The marks are shared with Tareas until answered: the organizer answers both presses (the origin kept their
    // states), so they are released.
    view.settle(taskID: "a", done: false); view.settle(taskID: "c", done: true)
    try checks.expect("The organizer's answers release both presses", view.blockPending.isEmpty && view.blockSettled.isEmpty)
    var crowded = listed
    crowded.blockTasks = (1...ShellNotchFeed.blockTaskLimit).map { ShellNotchTask(id: "t\($0)", title: "Tarea \($0)", detail: "", done: false, tint: green) }
    crowded.moreBlockTasks = 1
    view.feed = crowded; resize()
    circles = view.blockChecks.filter { !$0.isHidden }
    bands = try emptyBands()
    try checks.expect("Bloque with five tasks: four circles, «y 1 más» under them and «Después», nothing clipped (\(view.blockHeight) ≤ \(ShellNotchState.maxContentHeight), \(bands))",
        ShellNotchFeed.blockTaskLimit == 4 && circles.map(\.taskID) == ["t1", "t2", "t3", "t4"] && occurrences("y 1 más", in: view) == 1
            && occurrences("Después · ", in: view) == 1 && inNotch(circles.last!).maxY <= view.contentTop + view.blockTasksTop + 4 * 26
            && view.blockHeight == view.blockTasksTop + 5 * 26 + 6 + 16 && view.blockHeight <= CGFloat(ShellNotchState.maxContentHeight)
            && ShellNotchState.maxContentHeight == 340 && CGFloat(view.state.height) == view.contentTop + view.blockHeight + 16 && bands.bottom <= 18)
    try snapshot(view, root.appendingPathComponent("notch-fit-block-tasks-more.png"))
    var noNext = listed; noNext.nextBlock = nil
    view.feed = noNext; resize()
    try checks.expect("Without what comes next the panel ends 16 pt under the last row",
        view.blockHeight == view.blockTasksTop + 3 * 26 && occurrences("Después", in: view) == 0
            && CGFloat(view.state.height) == view.contentTop + view.blockHeight + 16)
    view.state.tab = .tasks; resize()
    try checks.expect("On Tareas the block's circles hide", view.blockChecks.allSatisfy(\.isHidden))
    view.state.tab = .block
    view.feed = feed; resize()
    try checks.expect("Without a checklist Bloque is back to its controls row (146 pt) and no circle shows",
        view.blockHeight == 146 && view.blockChecks.allSatisfy(\.isHidden))
    view.state.update(paused); resize()

    // After «Descartar»: no session; the wings say so and offer «Deshacer» (ShellHost.showNotchNotice).
    var after = view.state
    after.update(ready); after.notice = "Bloque descartado"; after.noticeFold = "Deshacer"
    let notice = ShellNotchView(state: after) { _ in }
    var undone = 0
    notice.foldNotice = { undone += 1 }
    notice.frame.size = NSSize(width: notice.state.width, height: notice.state.height); notice.layoutSubtreeIfNeeded(); notice.layout()
    try snapshot(notice, root.appendingPathComponent("notch-fit-discarded-undo.png"))
    // Its «Deshacer» is Tareas' undo pill (the same factory, type and style), not the plain grey answer of other notices.
    let tasksUndo = NotchTasksView().undoButton
    guard let wingUndo = notice.buttons["noticeUndo"] as? NotchButton else { try checks.expect("The discard notice has an undo pill", false); return }
    let tasksHost = ShellNotchView(state: view.state) { _ in }
    tasksHost.state.tab = .tasks; tasksHost.feed = { var f = feed; f.undo = ShellNotchUndoNotice(text: "borrada", detail: "Tests del webhook"); return f }()
    tasksHost.frame.size = NSSize(width: tasksHost.state.width, height: tasksHost.state.height); tasksHost.layoutSubtreeIfNeeded(); tasksHost.layout()
    let tasksPill = tasksHost.tasksView!.undoButton
    try checks.expect("«Bloque descartado»'s «Deshacer» is the Tareas undo pill: NotchButton, pill, prominent, ↶, same caption and bezel",
        type(of: wingUndo) == type(of: tasksUndo) && wingUndo.pill && tasksUndo.pill && wingUndo.prominent && tasksUndo.prominent
            && wingUndo.accent == nil && wingUndo.caption == tasksUndo.caption && wingUndo.caption == "Deshacer"
            && wingUndo.image?.accessibilityDescription == tasksUndo.image?.accessibilityDescription && wingUndo.pillWidth == tasksUndo.pillWidth
            && wingUndo.frame.height == tasksPill.frame.height)
    try checks.expect("…it sits in the right wing, inside the notch's height, and the grey «Más tarde»-style answer is hidden",
        !wingUndo.isHidden && notice.buttons["snooze"]!.isHidden && wingUndo.frame.minX >= notice.bounds.width - ShellNotchState.nudgeWing
            && wingUndo.frame.maxX <= notice.bounds.width - 12 && wingUndo.frame.minY >= 2 && wingUndo.frame.maxY <= notice.state.notchHeight - 2
            && occurrences("Deshacer", in: notice) == 1 && occurrences("Bloque descartado", in: notice) == 1)
    wingUndo.performClick(nil)
    try checks.expect("After «Descartar» the wings say «Bloque descartado» and offer «Deshacer», which answers once", notice.state.nudging && undone == 1)
    var other = notice.state; other.noticeFold = "Más tarde"; notice.state = other; notice.layoutSubtreeIfNeeded(); notice.layout()
    try checks.expect("Other notices keep their quiet text answer", wingUndo.isHidden && !notice.buttons["snooze"]!.isHidden)

    view.state.update(running)
    view.state.tab = .tasks; resize()
    let tasks = view.tasksView!
    bands = try emptyBands()
    try checks.expect("Tareas fits its rows, «Hechas» and the field (\(bands))",
        CGFloat(view.state.height) == view.contentTop + 2 * NotchTasksView.rowHeight + NotchTasksView.groupHeight + NotchTasksView.footerHeight + 16
            && bands.inner <= 24 && bands.bottom <= 24)
    let moved = NSEvent.mouseEvent(with: .mouseMoved, location: tasks.convert(NSPoint(x: 100, y: NotchTasksView.rowHeight + 10), to: nil),
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
    tasks.mouseMoved(with: moved); tasks.layoutSubtreeIfNeeded()
    try checks.expect("Tareas: hovering a row shows its bin, on that row only", tasks.hoveredID == "b" && !tasks.trash.isHidden
        && tasks.trash.taskID == "b" && tasks.trash.frame.minY >= NotchTasksView.rowHeight && tasks.trash.frame.maxY <= 2 * NotchTasksView.rowHeight)
    try snapshot(view, root.appendingPathComponent("notch-fit-tasks-hover-delete.png"))
    var switched: [String] = []
    tasks.switchTask = { switched.append($0) }
    tasks.switchTitle = "Reanudar y cambiar"; tasks.layoutSubtreeIfNeeded()
    try checks.expect("Paused switch names the effect, with separate targets for deleting and completing",
        !tasks.swap.isHidden && tasks.swap.accessibilityLabel()?.contains("Reanudar") == true && !tasks.trash.frame.intersects(tasks.swap.frame))
    tasks.swap.performClick(nil)
    try checks.expect("Switch once without deleting", switched == ["b"] && deleted.isEmpty)
    tasks.switchTitle = nil; tasks.layoutSubtreeIfNeeded()
    let tall = view.state.height
    tasks.trash.performClick(nil); resize()
    try checks.expect("The bin deletes once, hides the row at once and the notch shrinks by it", deleted == ["b"]
        && !tasks.rows.contains { $0.row == .task(feed.tasks[1]) } && view.state.height == tall - Double(NotchTasksView.rowHeight) && tasks.trash.isHidden)
    var refused = feed; refused.tasks[1].error = "Todoist no lo dejó borrar: sin permiso"
    view.feed = refused; resize()
    try checks.expect("A refusal brings the row back with the origin's error on its own line under it, no modal", tasks.rows.contains { if case .task(let task) = $0.row { task.id == "b" && task.error != nil } else { false } }
        && view.state.height == tall + Double(NotchRefusalLine.height) && window.attachedSheet == nil)
    try snapshot(view, root.appendingPathComponent("notch-fit-tasks-refused.png"))
    var gone = feed; gone.tasks.remove(at: 1); view.feed = gone; resize()
    try checks.expect("Once the origin confirms, the row is gone", !tasks.tasks.contains { $0.id == "b" })
    // Right after a delete the footer carries «title · borrada» with «Deshacer», right of «+ Nueva tarea».
    let withoutNotice = view.state.height
    var undoable = gone; undoable.undo = ShellNotchUndoNotice(text: "borrada", detail: "Tests del webhook")
    view.feed = undoable; resize()
    bands = try emptyBands()
    try checks.expect("The undo notice sits in the footer, its «Deshacer» on the right, the panel keeps its height (\(bands))",
        !tasks.undoButton.isHidden && tasks.undoButton.frame.maxX <= tasks.bounds.width && tasks.undoButton.frame.minY >= tasks.bounds.height - NotchTasksView.fieldHeight
            && tasks.noticeRect.minX > tasks.field.frame.maxX && view.state.height == withoutNotice && tasks.rows.first?.y == 0
            && occurrences("Tests del webhook", in: view) == 1 && bands.bottom <= 18)
    try snapshot(view, root.appendingPathComponent("notch-fit-tasks-undo-notice.png"))
    tasks.undoButton.performClick(nil)
    try checks.expect("Its «Deshacer» answers composition once", undos == 1)
    view.feed = gone; resize()
    try checks.expect("Without the notice the list is back to its height", view.state.height == withoutNotice && tasks.undoButton.isHidden)
    var noDelete = view.events; noDelete.delete = nil; view.events = noDelete
    tasks.mouseMoved(with: moved); tasks.layoutSubtreeIfNeeded()
    try checks.expect("Without a delete answer there is no bin", tasks.trash.isHidden)

    let heights = [view.blockHeight, view.contentHeight(for: .tasks)]
    try checks.expect("Each tab is as tall as its content and Tareas no taller than Bloque's 146 pt (\(heights))", heights.max()! == view.blockHeight && view.blockHeight <= 146)

    // Collapsed: the session's wings, and the resting panel over the notch with no session (just the notch's black).
    view.state.hover(false); view.state.update(running); resize()
    try checks.expect("Collapsed session: notch height only", view.state.height == 32 && !view.state.isOpen)
    try snapshot(view, root.appendingPathComponent("notch-fit-collapsed-session.png"))
    view.state.update(ready); resize()
    try checks.expect("Resting with no session: exactly the physical notch (\(view.state.width)×\(view.state.height))",
        view.state.resting && view.state.width == 185 && view.state.height == 32 && view.tabButtons.values.allSatisfy(\.isHidden))
    try snapshot(view, root.appendingPathComponent("notch-fit-collapsed-resting.png"))
    try checks.expect("Notch fit stays hidden", !window.isVisible && !NSApp.isActive)
}
