import AppKit
@testable import AppShell

/// Audit fixes of the tabbed notch: hover wins over a notice during a session, Bloque's checklist never hides the active
/// or pending tasks behind done ones and «y N más» unfolds the list in place, VoiceOver reads the hand-drawn texts over the rects they
/// are drawn in (and the collapsed notch as one button), the keyboard walks the controls in reading order, and the status
/// and notice colours keep WCAG AA on black. Frames go to the run directory as notch-a11y-*.png.
func notchAccessibilityChecks(_ root: URL, _ checks: Checks) throws {
    var running = ShellPresentation(phase: "running", clock: "32:10", objective: "Bloque de Budgy · pagos", worked: "27 min", mode: "timer", today: "Hoy 2 h 10")
    running.progress = "27:50 de 60:00"; running.fraction = 27.8 / 60; running.planned = "60 min"
    var state = ShellNotchState(notchWidth: 185, notchHeight: 32, presentation: running)
    state.tabsEnabled = true; state.tab = .block
    var completed: [String] = [], actions: [ShellAction] = [], noticeOpened = 0, folded = 0
    var events = ShellNotchEvents()
    events.complete = { completed.append($0) }; events.extend = {}; events.discard = {}
    let view = ShellNotchView(state: state) { actions.append($0) }
    view.events = events
    view.openNotice = { noticeOpened += 1 }; view.foldNotice = { folded += 1 }
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = NSView(frame: window.contentLayoutRect); window.contentView!.addSubview(view)
    func resize() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded(); view.layout() }
    let green = NSColor(srgbRed: 0.37, green: 0.84, blue: 0.63, alpha: 1)
    var feed = ShellNotchFeed()
    feed.blockTask = "Tarea 6"; feed.activeTaskID = "t6"; feed.nextBlock = "16:00 · Escribir memoria"
    feed.tasks = [ShellNotchTask(id: "t6", title: "Tarea 6", detail: "Budgy · Todoist", done: false, tint: green),
        ShellNotchTask(id: "t5", title: "Tarea 5", detail: "Budgy · Todoist", done: false, tint: green)]
    // Six tasks, the first four done, the active one last: what composition hands over when it passes the whole checklist.
    feed.blockTasks = (1...6).map { ShellNotchTask(id: "t\($0)", title: "Tarea \($0)", detail: "", done: $0 <= 4, tint: green) }
    view.feed = feed
    resize()

    // 1. A notice over a running session: hover still opens the tabbed notch; the notice waits in the wings. «Quedan 5 min»
    // comes with the clock it announces (4:30 left), so its renders show one real moment.
    let plainWidth = max(185 + 2 * ShellNotchState.sessionWing + 60, ShellNotchState.tabsWidth)
    var nearEnd = ShellPresentation(phase: "running", clock: "4:30", objective: running.objective, worked: "55 min", mode: "timer", today: "Hoy 2 h 38")
    nearEnd.progress = "55:30 de 60:00"; nearEnd.fraction = 55.5 / 60; nearEnd.planned = "60 min"
    view.state.update(nearEnd)
    view.state.notice = "Quedan 5 min"; view.state.noticeFold = "+15 min"; view.state.noticeOverSession = true
    resize()
    try checks.expect("A notice over the session shows in the wings with its «+15 min» fold",
        view.state.noticeInWings && view.state.width == 185 + 2 * ShellNotchState.nudgeWing && view.buttons["snooze"]?.isHidden == false
            && view.buttons["snooze"]?.title == "+15 min")
    try snapshot(view, root.appendingPathComponent("notch-a11y-notice-wings.png"))
    /// AppKit exposes a button to VoiceOver through its cell: an item stands for `view` when it is the view or its cell.
    func holds(_ item: Any, _ view: AnyObject?) -> Bool { (item as AnyObject) === view || ((item as? NSCell)?.controlView).map { $0 === view } == true }
    let wingsChildren = view.accessibilityChildren() ?? []
    let noticeText = wingsChildren.compactMap { $0 as? NotchAccessibleText }.first { $0.text == "Quedan 5 min" }
    let sessionButton = wingsChildren.compactMap { $0 as? NotchAccessibleText }.first { $0.accessibilityRole() == .button }
    let wingsDump = wingsChildren.map { item -> String in
        if let text = item as? NotchAccessibleText { return "\(text.accessibilityRole()?.rawValue ?? "?"):\(text.text):\(text.rect)" }
        return String(describing: type(of: item))
    }
    try checks.expect("VoiceOver reads the notice over its drawn rect, a button for the session and the fold (\(wingsDump), \(view.noticeTextRect))",
        noticeText?.rect == view.noticeTextRect && sessionButton?.text == "Tarea 6, 4:30 restantes"
            && wingsChildren.contains { holds($0, view.buttons["snooze"]) } && !view.isAccessibilityElement())
    view.state.hover(true); resize()
    try checks.expect("Hovering the notice opens Bloque (hover wins during a session), as wide as without the notice",
        view.state.isOpen && view.state.shownTab == .block && view.state.width == plainWidth && view.frame.width == CGFloat(plainWidth) && view.buttons["toggle"]?.isHidden == false
            && view.buttons["finish"]?.isHidden == false && view.buttons["snooze"]?.isHidden == true && view.buttons["noticeUndo"]?.isHidden == true)
    try checks.expect("…and Bloque's status says the notice instead of «En curso», in the warning colour, over the clock it announces",
        view.blockStatus.text == "Quedan 5 min" && view.blockStatus.color == Theme.warnText && view.accessibleClock == "4:30 restantes")
    try snapshot(view, root.appendingPathComponent("notch-a11y-notice-open.png"))
    let click = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    view.mouseDown(with: click)
    try checks.expect("A click on the open notch's background is no click on the notice", noticeOpened == 0 && actions.isEmpty)
    view.state.hover(false); resize()
    try checks.expect("Leaving brings the notice back to the wings with its fold, which still answers",
        view.state.noticeInWings && view.buttons["snooze"]?.isHidden == false && view.buttons["snooze"]?.title == "+15 min")
    view.buttons["snooze"]!.performClick(nil); view.mouseDown(with: click)
    try checks.expect("…its fold and a click on the wings reach the host once each", folded == 1 && noticeOpened == 1 && actions.isEmpty)
    var ready = view.state
    ready.update(ShellPresentation(phase: "ready", clock: "0:00", objective: "", worked: "", mode: "timer", today: ""))
    ready.hover(true)
    try checks.expect("Without a session a notice still keeps the notch collapsed", ready.nudging && !ready.isOpen)
    view.state.notice = nil; view.state.noticeOverSession = false; view.state.update(running); resize()

    // 2. The checklist: active first, then pending, then done; «y N más» counts the rest and opens Tareas.
    view.state.hover(true); resize()
    var drawn: [String] = []
    NotchText.drawn = { drawn.append($0) }
    try snapshot(view, root.appendingPathComponent("notch-a11y-block-six.png"))
    NotchText.drawn = nil
    let circles = view.blockChecks.filter { !$0.isHidden }
    let titles = drawn.filter { $0.hasPrefix("Tarea ") }
    try checks.expect("Six tasks, four done, the active sixth: Tarea 6, Tarea 5, then two done ones; «y 2 más» (\(circles.map(\.taskID)), \(drawn))",
        circles.map(\.taskID) == ["t6", "t5", "t1", "t2"] && circles.map(\.done) == [false, false, true, true]
            && titles.suffix(4) == ["Tarea 6", "Tarea 5", "Tarea 1", "Tarea 2"] && drawn.contains("y 2 más") && view.hiddenBlockTasks == 2
            && circles[0].accessibilityLabel() == "Tarea 6, en curso" && circles[0].accessibilityRole() == .checkBox
            && circles[0].accessibilityValue() as? NSNumber == 0 && circles[2].accessibilityValue() as? NSNumber == 1)
    let more = view.buttons["moreTasks"] as! NotchTextButton
    try checks.expect("«y 2 más» is a button where the text was drawn, under the last row",
        !more.isHidden && more.text == "y 2 más" && more.frame.minX + NotchTextButton.inset == view.contentLeft + 28
            && more.frame.minY == view.contentTop + view.blockTasksTop + 4 * ShellNotchView.blockTaskRow + 1
            && more.accessibilityLabel()?.contains("mostrar todas las del bloque") == true && more.accessibilityRole() == .button && more.isEnabled
            && CGFloat(view.state.height) == view.contentTop + view.blockHeight + 16)
    var trimmed = feed
    trimmed.blockTasks = Array(feed.blockTasks.prefix(4)); trimmed.moreBlockTasks = 2; trimmed.activeTaskID = nil
    view.feed = trimmed; resize()
    try checks.expect("A feed that leaves tasks out still counts them, as plain text with nothing to unfold («y 2 más en Deep Work»)",
        view.hiddenBlockTasks == 2 && more.text == "y 2 más en Deep Work" && !more.isHidden && !more.isEnabled && more.accessibilityRole() == .staticText
            && !view.keyViews.contains { $0 === more } && (view.accessibilityChildren() ?? []).contains { ($0 as? NotchAccessibleText)?.text == "y 2 más en Deep Work" })
    view.feed = feed; resize()

    // 3. VoiceOver: the drawn texts of Bloque over the rects they are drawn in, in reading order between the buttons.
    let children = view.accessibilityChildren() ?? []
    func element(_ text: String) -> NotchAccessibleText? { children.compactMap { $0 as? NotchAccessibleText }.first { $0.text == text } }
    func screen(_ rect: NSRect) -> NSRect { window.convertToScreen(view.convert(rect, to: nil)) }
    let clock = element("32:10 restantes"), title = element("Tarea 6"), context = element("Bloque de Budgy · pagos · 60 min")
    let next = element("Después · 16:00 · Escribir memoria"), status = element("En curso")
    try checks.expect("VoiceOver reads the clock («32:10 restantes»), title, context, status and «Después» over their drawn rects",
        clock?.rect == view.blockClockRect.union(view.blockCountsRect) && clock.map { $0.accessibilityFrame() == screen($0.rect) } == true
            && title?.rect == view.blockTitleRect && context?.rect == view.blockContextRect && next?.rect == view.blockNextRect
            && status?.rect == view.blockStatusRect && next.map { $0.accessibilityFrame() == screen(view.blockNextRect) } == true
            && clock?.accessibilityParent() as? NSObject === NSAccessibility.unignoredAncestor(of: view) as? NSObject)
    func index(_ object: AnyObject?) -> Int { children.firstIndex { holds($0, object) } ?? -1 }
    let order = [index(view.tabButtons[.block]), index(status), index(title), index(clock), index(view.buttons["toggle"]), index(view.buttons["finish"]),
                 index(circles[0]), index(circles[3]), index(more), index(next)]
    try checks.expect("…in reading order: tabs, status, title, clock, pills, checks, «y 2 más», «Después» (\(order))",
        !order.contains(-1) && order == order.sorted())
    view.state.update(ShellPresentation(phase: "paused", clock: "32:10", objective: running.objective, worked: "27 min", mode: "timer", today: ""))
    view.state.expanded = true; resize()
    try checks.expect("Paused, the clock reads «32:10 restantes, en pausa»", view.accessibleClock == "32:10 restantes, en pausa"
        && (view.accessibilityChildren() ?? []).contains { ($0 as? NotchAccessibleText)?.text == "32:10 restantes, en pausa" })
    var over = ShellPresentation(phase: "running", clock: "5:00", objective: running.objective, worked: "65 min", mode: "timer", today: "")
    over.overtime = true; over.planned = running.planned
    view.state.update(over); resize()
    try checks.expect("Over time, the clock reads «5:00 de más»", view.accessibleClock == "5:00 de más")
    view.state.update(running); resize()

    // The collapsed notch: one button «task, clock» whose press opens it; Esc or cancel folds it.
    view.state.hover(false); resize()
    try checks.expect("Collapsed, the notch is one VoiceOver button «Tarea 6, 32:10 restantes» with no parts",
        view.isAccessibilityElement() && view.accessibilityRole() == .button && view.accessibilityLabel() == "Tarea 6, 32:10 restantes"
            && (view.accessibilityChildren() ?? []).isEmpty)
    try checks.expect("Its press opens the notch, as hovering does", view.accessibilityPerformPress() && view.state.isOpen && !view.isAccessibilityElement())
    resize()
    try checks.expect("VoiceOver's cancel folds it again", view.accessibilityPerformCancel() && !view.state.isOpen)
    view.state.expanded = true; resize()

    // 4. Keyboard: Tab walks the visible controls in reading order; Space/Return press; Esc folds; a click never takes focus.
    let keys = view.keyViews
    let expected: [NSView?] = [view.tabButtons[.block], view.tabButtons[.tasks], view.buttons["more"], view.buttons["toggle"], view.buttons["extend"],
        view.buttons["finish"]] + circles.map { $0 } + [more]
    var walked: [NSView] = [], cursor: NSView? = keys.first
    while let current = cursor, walked.count <= keys.count, !walked.contains(where: { $0 === current }) { walked.append(current); cursor = current.nextKeyView }
    try checks.expect("Tab order: Bloque, Tareas, ···, Pausar, 15 min, Terminar bloque, the four circles, «y 2 más», then back to the first",
        keys.count == expected.count && zip(keys, expected).allSatisfy { $0 === $1 } && walked.count == keys.count && cursor === keys.first)
    try checks.expect("In a panel that is not key no control takes focus (a click leaves no ring)",
        keys.allSatisfy { !$0.acceptsFirstResponder && !$0.canBecomeKeyView } && !window.isKeyWindow)
    func press(_ characters: String, code: UInt16, to responder: NSResponder) {
        responder.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
    }
    press(" ", code: 49, to: circles[0])
    try checks.expect("Space on a focused circle completes its task", completed == ["t6"])
    press("\r", code: 36, to: more)
    resize()
    try checks.expect("Return on «y 2 más» unfolds the six tasks in place, on Bloque, the line now «Mostrar menos»",
        view.state.shownTab == .block && view.blockExpanded && view.blockChecks.filter { !$0.isHidden }.count == 6 && more.text == "Mostrar menos")
    press("\r", code: 36, to: more); resize()
    try checks.expect("…and Return again folds it back to four rows", !view.blockExpanded && view.blockChecks.filter { !$0.isHidden }.count == 4 && more.text == "y 2 más")
    view.tabButtons[.tasks]!.performClick(nil); resize()
    let taskKeys = view.keyViews
    try checks.expect("On Tareas, Tab goes from the tabs into the list", taskKeys.count > 2 && taskKeys[0] === view.tabButtons[.block]
        && taskKeys[1] === view.tabButtons[.tasks] && taskKeys.dropFirst(2).allSatisfy { $0.isDescendant(of: view.tasksView!) })
    view.state.tab = .block; resize()
    press("\u{1b}", code: 53, to: view)
    try checks.expect("Esc folds the open notch", !view.state.isOpen)

    // 5. Contrast on the black notch: the status, the notice and the quiet texts keep WCAG AA (4.5:1).
    func contrast(_ color: NSColor) -> CGFloat {
        let c = color.usingColorSpace(.sRGB)!
        func linear(_ v: CGFloat) -> CGFloat { let v = v * c.alphaComponent; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let l = 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
        return (l + 0.05) / 0.05
    }
    var ratios: [CGFloat] = []
    view.appearance = NSAppearance(named: .darkAqua)
    view.effectiveAppearance.performAsCurrentDrawingAppearance {
        ratios = [contrast(Theme.white.withAlphaComponent(0.6)), contrast(Theme.warnText), contrast(NSColor.white.withAlphaComponent(0.6))]
    }
    try checks.expect("«● En curso», «En pausa», the notice and «y N más» keep ≥ 4.5:1 on black (\(ratios.map { String(format: "%.1f", $0) }))",
        ratios.allSatisfy { $0 >= 4.5 })
    try checks.expect("Notch accessibility checks stay hidden and inactive", !window.isVisible && !NSApp.isActive)
}
