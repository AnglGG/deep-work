import AppKit
@testable import AppShell

/// Audit round 5 of the tabbed notch. P1: two rows of Bloque's checklist with the same title (case and spacing aside) show
/// their details («Proyecto · Origen») after the title, muted, so they never read apart by colour alone. P1: Tareas scrolls
/// whenever its loaded rows pass the room (twelve open tasks, nothing done), every row reachable by pointer, keyboard and
/// VoiceOver, resting on whole rows. P2: a scrolled list's ends are opaque (a hairline marks «more»), so no sliver of a row
/// shows under the tabs. A refusal of ~60 characters fits its own line (round 6: under the title, the row's whole width),
/// whole or ended with «…», whole in the accessible name. The scene follows production: a Notion task's refusal names
/// Notion and Tareas has no «Nueva tarea» (Diseño B). Frames go to the run directory as notch-ronda5-*.png.
func notchRound5Checks(_ root: URL, _ checks: Checks) throws {
    var running = ShellPresentation(phase: "running", clock: "32:10", objective: "Bloque de Budgy · pagos", worked: "27 min", mode: "timer", today: "Hoy 2 h 10")
    running.progress = "27:50 de 60:00"; running.fraction = 27.8 / 60; running.planned = "60 min"
    var state = ShellNotchState(notchWidth: 185, notchHeight: 32, presentation: running)
    state.tabsEnabled = true; state.tab = .block; state.hover(true)
    var completed: [String] = []
    var events = ShellNotchEvents()
    events.complete = { completed.append($0) }; events.extend = {}; events.discard = {}; events.delete = { _ in }; events.switchTask = { _ in }
    let view = ShellNotchView(state: state) { _ in }
    view.events = events
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = NSView(frame: window.contentLayoutRect); window.contentView!.addSubview(view)
    NotchKeyboard.keyOverride = { $0 === window }
    defer { NotchKeyboard.keyOverride = nil }
    func resize() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded(); view.layout() }
    func drawnTexts(_ target: NSView) -> [String] {
        var drawn: [String] = []
        NotchText.drawn = { drawn.append($0) }
        defer { NotchText.drawn = nil }
        let rep = target.bitmapImageRepForCachingDisplay(in: target.bounds)!
        target.cacheDisplay(in: target.bounds, to: rep)
        return drawn
    }
    func render() -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = view.bounds.size; view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }
    /// The brightest channel in `rect` (the notch's flipped coordinates) of a 2× render.
    func brightest(_ rep: NSBitmapImageRep, _ rect: NSRect) -> Int {
        var top = 0, pixel = [Int](repeating: 0, count: 4)
        for y in Int((rect.minY * 2).rounded(.up))..<Int((rect.maxY * 2).rounded(.down)) {
            for x in Int((rect.minX * 2).rounded(.up))..<Int((rect.maxX * 2).rounded(.down)) {
                rep.getPixel(&pixel, atX: x, y: y); top = max(top, pixel[0], pixel[1], pixel[2])
            }
        }
        return top
    }
    /// A scrolled list's top band in the notch's coordinates, inside the rows' width (clear of the overlay scroller).
    func topBand(_ scroll: NSScrollView, left: CGFloat, right: CGFloat) -> NSRect {
        let frame = scroll.superview!.convert(scroll.frame, to: view)
        return NSRect(x: frame.minX + left, y: frame.minY, width: frame.width - left - right, height: NotchBlockList.fade)
    }
    let green = NSColor(srgbRed: 0.37, green: 0.84, blue: 0.63, alpha: 1), violet = NSColor(srgbRed: 0.61, green: 0.55, blue: 1, alpha: 1)

    // P1 Bloque. Two «Revisar el copy» (one typed «revisar  el Copy») show their details after the title; unique titles don't.
    var block = ShellNotchFeed()
    block.activeTaskID = "t1"; block.blockTask = "Conectar pagos con Stripe"; block.nextBlock = "16:00 · Escribir memoria"
    block.blockTasks = [ShellNotchTask(id: "t1", title: "Conectar pagos con Stripe", detail: "Budgy · Todoist", done: false, tint: green),
        ShellNotchTask(id: "t2", title: "Revisar el copy", detail: "Budgy · Todoist", done: false, tint: green),
        ShellNotchTask(id: "t3", title: "revisar  el Copy", detail: "CutMax · Notion", done: false, tint: violet),
        ShellNotchTask(id: "t4", title: "Carrusel de lanzamiento", detail: "Budgy · Todoist", done: true, tint: green)]
    view.feed = block; resize()
    let rows = view.blockList!.rows
    let texts = drawnTexts(view)
    let detailsDrawn = texts.filter { $0 == "Budgy · Todoist" || $0 == "CutMax · Notion" }
    try checks.expect("Bloque: the two «Revisar el copy» show «Budgy · Todoist» / «CutMax · Notion» after the title; unique titles show none (\(rows.suffixes); drawn \(detailsDrawn))",
        rows.suffixes == [nil, "Budgy · Todoist", "CutMax · Notion", nil] && !detailsDrawn.isEmpty
            && detailsDrawn.filter { $0 == "Budgy · Todoist" }.count == detailsDrawn.filter { $0 == "CutMax · Notion" }.count)
    let second = rows.layout(1), third = rows.layout(2)
    try checks.expect("Bloque: each suffix sits after its whole title, in the row, not over it",
        [second, third].allSatisfy { $0.suffixRect.minX >= $0.titleRect.maxX + 8 - 0.5 && $0.suffixRect.maxX <= rows.bounds.width - 8 + 0.5
            && $0.titleRect.width >= NotchText.width($0.title, size: 13) && $0.suffix != nil })
    try checks.expect("Bloque: the circles still name task, project and origin for VoiceOver",
        view.blockChecks.first { $0.taskID == "t3" }?.accessibilityLabel() == "revisar  el Copy, CutMax · Notion")
    try snapshot(view, root.appendingPathComponent("notch-ronda5-block-same-title.png"))
    // A long shared title gives way first: the details stay whole (up to half the row), the title ends in «…».
    var long = block
    long.blockTasks[1].title = "Revisar el copy de la página de precios del plan anual y del plan mensual para empresas"; long.blockTasks[2].title = long.blockTasks[1].title
    view.feed = long; resize()
    let longRow = view.blockList!.rows.layout(1)
    try checks.expect("Bloque: with a long shared title the details stay whole and the title is cut (\(longRow.titleRect.width))",
        longRow.suffix == "Budgy · Todoist" && longRow.titleRect.width < NotchText.width(longRow.title, size: 13)
            && longRow.suffixRect.minX >= longRow.titleRect.maxX + 8 - 0.5 && longRow.suffixRect.maxX <= rows.bounds.width - 8 + 0.5)
    // P4 Bloque. A refusal of 60 characters on the Notion task (t3, «CutMax · Notion»): its own line under the title, the
    // row's whole width; title and suffix keep their line as without it.
    let reason = "Notion no respondió a tiempo: revisa la conexión y reintenta"
    let unrefused = view.blockList!.rows.layout(2)
    view.settle(taskID: "t3", done: false, refusal: reason); resize()
    let refused = view.blockList!.rows.layout(2)
    let errorText = refused.error ?? "-"
    try checks.expect("Bloque: a \(reason.count)-character refusal sits on its own line under the title, the row's whole width (\(errorText) in \(refused.errorRect))",
        errorText.hasPrefix("⚠︎ ") && (errorText == "⚠︎ " + reason || errorText.hasSuffix("…"))
            && refused.errorRect.minY >= refused.titleRect.maxY && refused.errorRect.minX == NotchBlockRows.titleLeft
            && refused.errorRect.maxX == rows.bounds.width - 8 && NotchText.width(errorText, size: 12, weight: .regular) <= refused.errorRect.width
            && refused.titleRect == unrefused.titleRect && refused.suffixRect == unrefused.suffixRect
            && view.blockChecks.first { $0.taskID == "t3" }?.accessibilityLabel()?.hasSuffix(". " + reason) == true)
    try snapshot(view, root.appendingPathComponent("notch-ronda5-block-refusal-60.png"))
    view.feed = block; resize()

    // P1 Tareas. Twelve open tasks and nothing done: the rows scroll; no «+N más», every row has its circle.
    var crowded = ShellNotchFeed()
    crowded.activeTaskID = "p1"; crowded.switchTitle = "Cambiar a esta tarea"; crowded.canCreate = false // as production (Diseño B)
    crowded.tasks = (1...12).map { ShellNotchTask(id: "p\($0)", title: "Pendiente \($0)", detail: $0 % 2 == 0 ? "CutMax · Notion" : "Budgy · Todoist",
                                                   done: false, tint: $0 % 2 == 0 ? violet : green) }
    view.state.tab = .tasks; view.feed = crowded; resize()
    let tasks = view.tasksView!, scroll = tasks.scroll, band = NotchBlockList.fade
    let ids = (1...12).map { "p\($0)" }
    try checks.expect("Tareas: twelve open tasks pass the room; the rows scroll with a circle each, no «Hechas» or «+N más» line",
        tasks.scrolls && tasks.circles.map(\.taskID) == ids && tasks.hiddenCount == 0 && scroll.maxOffset > 0
            && !tasks.rows.contains { if case .task = $0.row { false } else { true } }
            && CGFloat(view.state.contentHeight) == CGFloat(ShellNotchState.maxContentHeight) && scroll.scrollable == (false, true))
    try checks.expect("Tareas: Tab reaches all twelve circles in order; VoiceOver finds them as checkboxes",
        view.keyViews.compactMap { ($0 as? NotchCheck)?.taskID } == ids && tasks.circles.allSatisfy { $0.accessibilityRole() == .checkBox && !$0.isHidden })
    func visible(_ check: NotchCheck) -> Bool {
        let row = check.frame.insetBy(dx: 0, dy: -12), shown = scroll.contentView.bounds
        return row.minY >= shown.minY + band - 0.5 && row.maxY <= shown.maxY - band + 0.5
    }
    let rests = tasks.rows.map { $0.y - band }
    let last = tasks.circles.last!
    try checks.expect("Tareas: the last task starts out of view", !visible(last))
    window.makeFirstResponder(last); resize()
    try checks.expect("Tareas: focus on the last circle scrolls to the end, which rests on a row's top (\(scroll.offset) of \(scroll.maxOffset))",
        visible(last) && scroll.offset == scroll.maxOffset && rests.contains(scroll.offset) && scroll.scrollable == (true, false))
    window.makeFirstResponder(nil); resize()
    scroll.scroll(to: 0); scroll.scroll(to: scroll.maxOffset - 17); scroll.restOnRow(animated: false)
    try checks.expect("Tareas: a trackpad scroll rests on a whole row (\(scroll.offset))", rests.contains(scroll.offset) || scroll.offset == scroll.maxOffset)
    scroll.scroll(to: scroll.maxOffset); resize()
    let point = NSPoint(x: 120, y: scroll.frame.maxY - band - NotchTasksView.rowHeight / 2)
    tasks.hover(at: point)
    try checks.expect("Tareas: the pointer finds the last row at the end (\(tasks.hoveredID ?? "-"))", tasks.hoveredID == "p12")
    tasks.hover(at: NSPoint(x: 120, y: -40)); resize()
    // P2. The top band at the end is opaque: nothing of «Pendiente 7»'s details shows under the tabs; its hairline marks more.
    var rep = render()
    let tasksBand = topBand(scroll, left: NotchTasksView.pad + 2, right: NotchTasksView.trail + 16)
    let opaque = NSRect(x: tasksBand.minX, y: tasksBand.minY, width: tasksBand.width, height: tasksBand.height - 1.5)
    let hairline = NSRect(x: tasksBand.minX, y: tasksBand.maxY - 1, width: tasksBand.width, height: 1)
    let topLeak = brightest(rep, opaque), line = brightest(rep, hairline)
    try checks.expect("Tareas: scrolled to the end, the top band is solid black (brightest \(topLeak)) with a faint hairline (\(line)) under it",
        topLeak <= 3 && line >= 20 && line <= 80)
    try snapshot(view, root.appendingPathComponent("notch-ronda5-tasks-12-pending-end.png"))
    scroll.scroll(to: 0); rep = render()
    let frame = tasks.convert(scroll.frame, to: view)
    let bottomBand = NSRect(x: tasksBand.minX, y: frame.maxY - NotchBlockList.fade + 1.5, width: tasksBand.width, height: NotchBlockList.fade - 1.5)
    let bottomLeak = brightest(rep, bottomBand)
    try checks.expect("Tareas: at the top the viewport holds whole rows (\(frame.height)) and the bottom band is solid black (\(bottomLeak))",
        (frame.height - 2 * band).truncatingRemainder(dividingBy: NotchTasksView.rowHeight) == 0 && scroll.scrollable.down && bottomLeak <= 3)
    let atTop = brightest(rep, hairline), atTopBand = brightest(rep, opaque)
    try checks.expect("Tareas: at the top there is no top band (nothing above; offset \(scroll.offset), up \(scroll.scrollable.up), hairline \(atTop), band \(atTopBand), rect \(hairline))",
        scroll.scrollable.up == false && atTop <= 3)

    // P2 again with «Hechas» unfolded (round 4's frame): the top edge stays clean at the end.
    var mixed = ShellNotchFeed()
    mixed.activeTaskID = "o1"; mixed.switchTitle = "Cambiar a esta tarea"
    mixed.tasks = (1...7).map { ShellNotchTask(id: "o\($0)", title: "Pendiente \($0)", detail: "Budgy · Todoist", done: false, tint: green) }
        + (1...5).map { ShellNotchTask(id: "h\($0)", title: "Hecha \($0)", detail: "CutMax · Notion", done: true, tint: violet) }
    view.feed = mixed; resize()
    tasks.doneFolded = false; resize()
    scroll.scroll(to: scroll.maxOffset); resize()
    rep = render()
    let mixedBand = topBand(scroll, left: NotchTasksView.pad + 2, right: NotchTasksView.trail + 16)
    let mixedLeak = brightest(rep, NSRect(x: mixedBand.minX, y: mixedBand.minY, width: mixedBand.width, height: mixedBand.height - 1.5))
    try checks.expect("Tareas: «Hechas» unfolded and scrolled to the end, no fragment of a row above the viewport (brightest \(mixedLeak)); rests on a row",
        tasks.scrolls && scroll.scrollable.up && mixedLeak <= 3 && tasks.rows.map { $0.y - band }.contains(scroll.offset))
    try snapshot(view, root.appendingPathComponent("notch-ronda5-tasks-hechas-clean-top.png"))
    tasks.doneFolded = true; resize()

    // P4 Tareas. A 60-character refusal on the focused Notion row (bin and switch shown): its own line under the details, the
    // row's whole width (clear of the bin and the switch), whole for VoiceOver; title and origin keep their lines.
    view.feed = crowded; resize(); scroll.scroll(to: 0)
    let target = tasks.circles.first { $0.taskID == "p2" }!
    window.makeFirstResponder(target); resize()
    target.performClick(nil); resize()
    view.settle(taskID: "p2", done: false, refusal: reason); resize()
    // While pending it stayed among the open rows (round 8); back open, the keyboard returns to its row (bin and switch shown).
    window.makeFirstResponder(tasks.circles.first { $0.taskID == "p2" }); resize()
    let texts2 = drawnTexts(view)
    let drawn = texts2.first { $0.hasPrefix("⚠︎ ") } ?? ""
    let highlighted = tasks.highlightedID == "p2"
    let refusalLine = tasks.rows.first { if case .task(let task) = $0.row { task.id == "p2" } else { false } }.map { tasks.refusalRect(y: $0.y) } ?? .zero
    let binTop = tasks.trash.isHidden ? CGFloat.infinity : tasks.trash.frame.maxY
    try checks.expect("Tareas: a \(reason.count)-character refusal fits its own line (\(refusalLine), highlighted \(highlighted)): whole or ended in «…» (\(drawn)); details still drawn; whole in the circle's name",
        highlighted && refusalLine.width == tasks.bounds.width - 34 && refusalLine.minY >= binTop && NotchText.width(drawn, size: 12, weight: .regular) <= refusalLine.width
            && (drawn == "⚠︎ " + reason || (drawn.hasSuffix("…") && reason.hasPrefix(String(drawn.dropFirst(2).dropLast()))))
            && texts2.contains("Pendiente 2") && texts2.contains { $0.hasSuffix("CutMax · Notion") }
            && tasks.circles.first { $0.taskID == "p2" }?.accessibilityLabel() == "Pendiente 2, CutMax · Notion. " + reason)
    // With the bin and the switch shown (318 pt) the same reason no longer fits: it is cut at a character and ends in «…».
    let narrow = NotchText.fitted("⚠︎ " + reason, width: 316, size: 12)
    try checks.expect("NotchText.fitted cuts a 60-character refusal to 316 pt with «…» (\(narrow)); short text stays whole",
        narrow.hasSuffix("…") && NotchText.width(narrow, size: 12) <= 316 && narrow.count > 30
            && NotchText.fitted("⚠︎ sin permiso", width: 316, size: 12) == "⚠︎ sin permiso")
    try snapshot(view, root.appendingPathComponent("notch-ronda5-tasks-refusal-60.png"))
    window.makeFirstResponder(nil)

    // P2 Bloque. The unfolded checklist scrolled to its end keeps a clean top edge too.
    view.state.tab = .block
    var many = block
    many.blockTasks = (1...12).map { ShellNotchTask(id: "b\($0)", title: "Tarea del bloque \($0)", detail: "Budgy · Todoist", done: false, tint: green) }
    many.activeTaskID = "b1"
    view.feed = many; resize()
    view.blockExpanded = true; resize()
    let list = view.blockList!
    list.contentView.scroll(to: NSPoint(x: 0, y: list.rows.frame.height - list.contentView.bounds.height)); list.reflectScrolledClipView(list.contentView)
    list.restOnRow(animated: false); resize()
    rep = render()
    let blockBand = topBand(list, left: 2, right: 16)
    let blockLeak = brightest(rep, NSRect(x: blockBand.minX, y: blockBand.minY, width: blockBand.width, height: blockBand.height - 1.5))
    try checks.expect("Bloque: the unfolded checklist at its end has a solid top band (brightest \(blockLeak))",
        view.blockListScrolls && list.scrollable.up && blockLeak <= 3)
    try snapshot(view, root.appendingPathComponent("notch-ronda5-block-scrolled-clean-top.png"))
    try checks.expect("Round 5 checks stay hidden and inactive", !window.isVisible && !NSApp.isActive)
}
