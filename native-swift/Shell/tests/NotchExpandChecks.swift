import AppKit
@testable import AppShell

private final class ExpandPreferencesFixture: ShellNotchPreferences { var notchEnabled = true }

/// Audit round 2 of the tabbed notch: «y N más» unfolds Bloque's whole checklist in place (scrolling inside the panel's
/// cap, every task reachable by mouse, keyboard and VoiceOver with 6 and with 15 tasks) and «Mostrar menos» folds it; the
/// undo notice («title · hecha · Deshacer») shows in Bloque in place of «Después» and in Tareas; and the keyboard enters
/// the notch on purpose (`SystemNotchSurface.focusControls`): Tab walks, Space presses, Esc folds and gives the keyboard
/// back. Frames go to the run directory as notch-expand-*.png.
func notchExpandChecks(_ root: URL, _ checks: Checks) throws {
    var running = ShellPresentation(phase: "running", clock: "32:10", objective: "Bloque de Budgy · pagos", worked: "27 min", mode: "timer", today: "Hoy 2 h 10")
    running.progress = "27:50 de 60:00"; running.fraction = 27.8 / 60; running.planned = "60 min"
    var state = ShellNotchState(notchWidth: 185, notchHeight: 32, presentation: running)
    state.tabsEnabled = true; state.tab = .block; state.hover(true)
    var completed: [String] = [], undos = 0, actions: [ShellAction] = []
    var events = ShellNotchEvents()
    events.complete = { completed.append($0) }; events.extend = {}; events.discard = {}; events.undo = { undos += 1 }
    let view = ShellNotchView(state: state) { actions.append($0) }
    view.events = events
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = NSView(frame: window.contentLayoutRect); window.contentView!.addSubview(view)
    func resize() { view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded(); view.layout() }
    let green = NSColor(srgbRed: 0.37, green: 0.84, blue: 0.63, alpha: 1)
    let titles = ["Conectar pagos con Stripe", "Tests del webhook", "Revisar la maqueta del notch", "Carrusel de lanzamiento",
                  "Escribir el changelog", "Responder a Lucía", "Subir la build a TestFlight", "Revisar logs de Sentry", "Cerrar la factura de noviembre",
                  "Ordenar el tablero de Notion", "Preparar la demo del viernes", "Probar la app en el iPhone", "Actualizar el README",
                  "Renombrar el esquema de la base", "Copia de seguridad del portátil"]
    func feed(_ count: Int, undo: ShellNotchUndoNotice? = nil, done: Set<String> = []) -> ShellNotchFeed {
        var feed = ShellNotchFeed()
        feed.blockTask = titles[0]; feed.activeTaskID = "t1"; feed.nextBlock = "16:00 · Escribir memoria"
        feed.blockTasks = (1...count).map { ShellNotchTask(id: "t\($0)", title: titles[$0 - 1], detail: "", done: done.contains("t\($0)"), tint: green) }
        feed.tasks = Array(feed.blockTasks.prefix(3)); feed.canCreate = true; feed.undo = undo
        return feed
    }
    let more = { view.buttons["moreTasks"] as! NotchTextButton }
    func shown() -> [NotchCheck] { view.blockChecks.filter { !$0.isHidden } }
    func holds(_ item: Any, _ object: AnyObject?) -> Bool { (item as AnyObject) === object || ((item as? NSCell)?.controlView).map { $0 === object } == true }
    let cap = view.contentTop + CGFloat(ShellNotchState.maxContentHeight) + 16

    for count in [6, 15] {
        completed = []
        view.feed = feed(count); resize()
        let foldedHeight = view.state.height
        try checks.expect("\(count) tasks folded: four circles and «y \(count - 4) más», a button that unfolds them",
            shown().map(\.taskID) == ["t1", "t2", "t3", "t4"] && more().text == "y \(count - 4) más" && more().isEnabled && !more().isHidden
                && more().accessibilityRole() == .button && more().isAccessibilityExpanded() == false && !view.blockExpanded)
        more().performClick(nil); resize()
        let list = view.blockList!, ids = (1...count).map { "t\($0)" }
        try checks.expect("\(count) tasks unfolded: every task has its circle, in order, the line reads «Mostrar menos» (expanded for VoiceOver)",
            view.blockExpanded && shown().map(\.taskID) == ids && more().text == "Mostrar menos" && more().isAccessibilityExpanded() == true
                && view.state.shownTab == .block && view.state.isOpen)
        try checks.expect("\(count) tasks unfolded: the panel stays within its cap (\(view.state.height) ≤ \(cap)), ends 16 pt under the content and the list scrolls inside it",
            CGFloat(view.state.height) <= cap && view.state.contentHeight <= ShellNotchState.maxContentHeight && view.state.height > foldedHeight
                && CGFloat(view.state.height) == view.contentTop + view.blockHeight + 16 && list.frame.height == view.blockListHeight
                && list.rows.frame.height == CGFloat(count) * ShellNotchView.blockTaskRow + 2 * NotchBlockList.fade && list.inset == NotchBlockList.fade
                && (list.frame.height - 2 * NotchBlockList.fade).truncatingRemainder(dividingBy: ShellNotchView.blockTaskRow) == 0
                && list.frame.height < list.rows.frame.height
                && list.scrollable == (false, true) && more().frame.minY >= list.frame.maxY)
        let keys = view.keyViews, circles = shown()
        let at = keys.firstIndex { $0 === circles[0] } ?? -1
        try checks.expect("\(count) tasks: Tab reaches every circle in order, then «Mostrar menos»",
            at >= 0 && keys.count >= at + count + 1 && zip(keys[at..<(at + count)], circles).allSatisfy { $0 === $1 } && keys[at + count] === more())
        let children = view.accessibilityChildren() ?? []
        let labelled = circles.allSatisfy { check in
            let label = check.accessibilityLabel() ?? ""
            return check.accessibilityRole() == .checkBox && check.accessibilityValue() as? NSNumber == 0
                && (check.taskID == "t1" ? label.hasSuffix(", en curso") : !label.contains("en curso"))
                && !check.accessibilityFrame().isEmpty && children.contains { holds($0, check) }
        }
        let dump = circles.map { check in "\(check.accessibilityRole()?.rawValue ?? "?")|\(check.accessibilityLabel() ?? "")|\(check.accessibilityFrame())|\(children.contains { holds($0, check) })" }
        try checks.expect("\(count) tasks: VoiceOver gets every circle as a button with its task and a frame, then «Mostrar menos» (\(dump), \(children.count))", labelled
            && children.contains { holds($0, more()) } && (children.firstIndex { holds($0, circles.last) } ?? 0) < (children.firstIndex { holds($0, more()) } ?? -1))
        if count == 15 {
            // Scrolled by four rows with the keyboard on the seventh circle, before anything is completed.
            NotchKeyboard.keyOverride = { $0 === window }
            list.contentView.scroll(to: NSPoint(x: 0, y: 4 * ShellNotchView.blockTaskRow)); list.reflectScrolledClipView(list.contentView)
            window.makeFirstResponder(circles[6])
            try checks.expect("15 tasks scrolled: fades on both edges, the focused seventh row in view",
                list.scrollable == (true, true) && list.contentView.documentVisibleRect.contains(circles[6].frame))
            try snapshot(view, root.appendingPathComponent("notch-expand-block-15-scrolled.png"))
            window.makeFirstResponder(nil); list.scrollToTop()
            NotchKeyboard.keyOverride = nil
        }
        for check in circles { _ = check.accessibilityPerformPress() }
        try checks.expect("\(count) tasks: pressing each circle (VoiceOver's press) completes each task once", completed == ids)
        // The organizer confirms them (a mark waits for its own task's answer, not for any change of the list).
        try checks.expect("\(count) tasks: every circle waits for its own answer", ids.allSatisfy { view.blockPending[$0] == true })
        view.feed = feed(count, done: Set(ids)); resize()
        try checks.expect("\(count) tasks: the checklist showing them done releases nothing (round 6)", ids.allSatisfy { view.blockPending[$0] == true })
        for id in ids { view.settle(taskID: id, done: true) }
        resize()
        try checks.expect("\(count) tasks: each answer releases its own mark", view.blockPending.isEmpty)
        // The last circle takes the keyboard: the list scrolls it into view.
        NotchKeyboard.keyOverride = { $0 === window }
        window.makeFirstResponder(circles.last!)
        let visible = list.contentView.documentVisibleRect, last = circles.last!.frame
        try checks.expect("\(count) tasks: focusing the last circle scrolls it into view (\(visible) ⊇ \(last))",
            window.firstResponder === circles.last && visible.contains(last) && list.scrollable.up)
        window.makeFirstResponder(nil)
        NotchKeyboard.keyOverride = nil
        more().performClick(nil); resize()
        try checks.expect("\(count) tasks: «Mostrar menos» folds back to four rows at the top, the panel back to its height",
            !view.blockExpanded && shown().count == 4 && more().text == "y \(count - 4) más" && view.state.height == foldedHeight
                && list.contentView.bounds.origin.y == 0 && !list.scrollable.down)
    }
    view.feed = feed(6); more().performClick(nil); resize()
    view.state.hover(false); resize(); view.state.hover(true); resize()
    try checks.expect("Closing the notch folds the list again", !view.blockExpanded && shown().count == 4)

    // The undo notice: «title · hecha · Deshacer» in place of «Después» in Bloque, the same notice in Tareas. A real moment:
    // «Tests del webhook» (t2) was just completed, so its circle is filled and it sits with the done ones, at the end.
    let done = ShellNotchUndoNotice(text: "hecha", detail: "Tests del webhook")
    view.feed = feed(4, done: ["t2"]); resize()
    let withNext = view.blockHeight
    view.feed = feed(4, undo: done, done: ["t2"]); resize()
    let pill = view.buttons["blockUndo"] as! NotchButton
    try checks.expect("Bloque under «Tests del webhook · hecha»: that task's circle is filled, last, a checkbox «Tests del webhook» with value 1",
        shown().map(\.taskID) == ["t1", "t3", "t4", "t2"] && shown().last?.done == true && shown().dropLast().allSatisfy { !$0.done }
            && shown().last?.accessibilityLabel() == "Tests del webhook" && shown().last?.accessibilityValue() as? NSNumber == 1)
    var drawn: [String] = []
    NotchText.drawn = { drawn.append($0) }
    try snapshot(view, root.appendingPathComponent("notch-expand-block-undo.png"))
    NotchText.drawn = nil
    let toast = view.blockUndoRect
    try checks.expect("Bloque: the undo toast takes the place of «Después» (\(drawn.filter { $0.contains("hecha") || $0.contains("Después") }))",
        !pill.isHidden && pill.caption == "Deshacer" && drawn.contains("Tests del webhook") && drawn.contains(" · hecha")
            && !drawn.contains { $0.hasPrefix("Después") } && toast.minY == view.contentTop + view.blockNextTop && toast.minX == view.contentLeft
            && toast.width <= view.contentWidth && toast.contains(pill.frame) && view.blockHeight == view.blockNextTop + NotchUndoToast.height
            && view.blockHeight == withNext + NotchUndoToast.height - 16 && CGFloat(view.state.height) == view.contentTop + view.blockHeight + 16)
    let children = view.accessibilityChildren() ?? []
    let toastText = children.compactMap { $0 as? NotchAccessibleText }.first { $0.text == "Tests del webhook · hecha" }
    let textIndex = children.firstIndex { ($0 as AnyObject) === toastText } ?? -1, pillIndex = children.firstIndex { holds($0, pill) } ?? -1
    try checks.expect("Bloque: VoiceOver reads «Tests del webhook · hecha» over the toast, then its button «Deshacer: Tests del webhook · hecha»",
        toastText.map { toast.contains($0.rect) && $0.accessibilityFrame() == window.convertToScreen(view.convert($0.rect, to: nil)) } == true
            && textIndex >= 0 && pillIndex == textIndex + 1 && pill.accessibilityLabel() == "Deshacer: Tests del webhook · hecha"
            && pill.accessibilityRole() == .button && !children.contains { ($0 as? NotchAccessibleText)?.text.hasPrefix("Después") == true })
    try checks.expect("Bloque: Tab ends on the toast's «Deshacer»", view.keyViews.last === pill)
    pill.performClick(nil)
    try checks.expect("Bloque: «Deshacer» answers composition once", undos == 1 && actions.isEmpty)
    view.tabButtons[.tasks]!.performClick(nil); resize()
    let tasks = view.tasksView!
    let tasksChildren = tasks.accessibleChildren
    try checks.expect("Tareas shows the same notice with its «Deshacer», read as text then button",
        !tasks.undoButton.isHidden && tasks.undoNotice == done && tasks.undoButton.accessibilityLabel() == "Deshacer: Tests del webhook · hecha"
            && (tasksChildren.firstIndex { ($0 as? NotchAccessibleText)?.text == "Tests del webhook · hecha" } ?? -1) + 1
                == (tasksChildren.firstIndex { holds($0, tasks.undoButton) } ?? -2))
    tasks.undoButton.performClick(nil)
    try checks.expect("Tareas: its «Deshacer» answers composition too", undos == 2)
    view.tabButtons[.block]!.performClick(nil)
    view.feed = feed(4, done: ["t2"]); resize()
    try checks.expect("Without the notice «Después» is back", pill.isHidden && view.blockHeight == withNext)
    try checks.expect("Notch unfold and undo stay hidden and inactive", !window.isVisible && !NSApp.isActive)

    // Keyboard entry through the real surface (hidden panel; the key status is stood in for).
    let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    var surfaceActions: [ShellAction] = [], madeKey: [NSPanel] = [], restored: [NSWindow?] = []
    let surface = SystemNotchSurface(preferences: ExpandPreferencesFixture(), screen: { nil }, present: { _ in }, makeWindow: { panel }, reduceMotion: { true },
                                     watchesScreenCapture: false) { surfaceActions.append($0) }
    defer { surface.stop(); NotchKeyboard.keyOverride = nil }
    let previous = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: .titled, backing: .buffered, defer: false)
    previous.isReleasedWhenClosed = false
    surface.currentKeyWindow = { previous }
    surface.makeKey = { madeKey.append($0) }
    surface.restoreKey = { _, window in restored.append(window) }
    NotchKeyboard.keyOverride = { $0 === panel }
    surface.tabsEnabled = true
    try checks.expect("With no session and no resting notch there is nothing to focus", !surface.focusControls() && madeKey.isEmpty)
    var surfaceEvents = ShellNotchEvents()
    surfaceEvents.complete = { completed.append($0) }; surfaceEvents.extend = {}; surfaceEvents.discard = {}
    surface.events = surfaceEvents
    surface.update(running)
    surface.updateFeed(feed(6))
    let notch = surface.view
    try checks.expect("focusControls opens Bloque, makes the panel key once (no app activation) and selects «Pausar»",
        surface.focusControls() && notch.state.isOpen && notch.state.shownTab == .block && madeKey.count == 1 && madeKey.first === panel
            && panel.firstResponder === notch.buttons["toggle"] && surface.keyboardOpened && !NSApp.isActive)
    var walk: [NSView] = []
    let loop = notch.keyViews
    for _ in 0..<loop.count { panel.selectNextKeyView(nil); if let view = panel.firstResponder as? NSView { walk.append(view) } }
    let start = loop.firstIndex { $0 === notch.buttons["toggle"] } ?? 0
    let expected = (1...loop.count).map { loop[(start + $0) % loop.count] }
    try checks.expect("Tab from «Pausar» walks 15 min, Terminar bloque, the circles, «y 2 más», the tabs, ··· and back (\(walk.count) of \(loop.count))",
        walk.count == loop.count && zip(walk, expected).allSatisfy { $0 === $1 } && walk.last === notch.buttons["toggle"])
    func press(_ characters: String, code: UInt16) {
        (panel.firstResponder as NSResponder?)?.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
    }
    press(" ", code: 49)
    try checks.expect("Space presses the focused «Pausar»", surfaceActions == [.toggle])
    panel.makeFirstResponder(notch.buttons["moreTasks"]); press(" ", code: 49); notch.layoutSubtreeIfNeeded()
    let unfolded = notch.keyViews
    try checks.expect("Space on «y 2 más» unfolds the list and Tab then reaches all six circles",
        notch.blockExpanded && unfolded.filter { $0 is NotchCheck }.count == 6 && panel.firstResponder === notch.buttons["moreTasks"])
    panel.makeFirstResponder(unfolded.filter { $0 is NotchCheck }.last); press(" ", code: 49)
    try checks.expect("Space on the sixth circle completes it", completed.last == "t6")
    press("\u{1b}", code: 53)
    try checks.expect("Esc folds the notch and gives the keyboard back to the window that had it",
        !notch.state.isOpen && restored.count == 1 && restored.first! === previous && !surface.keyboardOpened
            && !(panel.firstResponder is NSButton) && !NSApp.isActive)
    surface.currentKeyWindow = { nil }
    try checks.expect("Entered again with another app holding the keyboard, Esc hands it back with no window of ours",
        surface.focusControls() && { press("\u{1b}", code: 53); return restored.count == 2 && restored.last! == nil }())
    try checks.expect("Keyboard entry stays hidden and inactive", !panel.isVisible && !previous.isVisible && !NSApp.isActive)
}
