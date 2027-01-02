import AppKit
import TasksDomain
@testable import DesktopComposition
@testable import AppShell
@testable import PlannerUI
@testable import TasksUI

/// The window opened with the focus, and its ring, on the date. The window stays hidden: AppKit's own choice of the first
/// focus is asked for as it does just before a window shows; the system's ring itself is only drawn on screen.
@MainActor func organizerFirstFocusChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("First focus fixture starts", try fixture.start())
    fixture.service.events = [fixture.event("Escribir memoria", fixture.at(16), fixture.at(17, 30))]
    fixture.organizer.render()
    let screen = fixture.organizer.screen, grid = screen.planner.grid, window = fixture.window.window
    screen.layoutSubtreeIfNeeded()
    let opening = Selector(("_setUpFirstResponderBeforeBecomingVisible"))
    fixture.window.chooseFirstFocus()
    guard window.responds(to: opening) else { try check("AppKit still chooses the first focus the way this check asks", false); return }
    window.perform(opening)
    try check("Opening leaves the focus on the calendar, with no ring, never on the date", window.firstResponder === grid && grid.focusRingType == .none)

    func press(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = [], held: Bool = false) {
        window.firstResponder?.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: held, keyCode: code)!)
    }
    var captures = 0; screen.column.onNewTask = { captures += 1 }
    press("n", 45); press("\u{F701}", 125)
    try check("From there N captures and ↓ takes the next block, now with its ring", captures == 1 && grid.selectedID != nil && grid.focusRingType != .none)

    // The tasks arrived after the window made its own order of the keys.
    window.makeFirstResponder(grid)
    var round: [NSResponder?] = []
    for _ in 0..<5 { press("\t", 48); round.append(window.firstResponder) }
    let rows = screen.column.orderedRows
    try check("⇥ goes from the calendar to the date, the first task, «Nueva tarea» and round again (\(round.map { String(describing: $0.map { type(of: $0) }) }))",
        round.first! === screen.title && round[1] === rows.first && !rows.isEmpty && round.contains { $0 === screen.column.newTask } && round.contains { $0 === grid })
    window.makeFirstResponder(rows.last); press("\t", 48)
    try check("Any task is the same stop: one ⇥ leaves the list", window.firstResponder === screen.column.parkedToggle)
    press("\t", 48, .shift); press("\t", 48, .shift); press("\t", 48, .shift)
    try check("⇧⇥ goes back the same way", window.firstResponder === grid)

    let second = rows[1], third = rows[2]
    window.makeFirstResponder(second); window.makeFirstResponder(grid); press("\t", 48); press("\t", 48)
    try check("⇥ comes back to the last task that had the keyboard", window.firstResponder === second)
    window.makeFirstResponder(second.checkbox); press("\t", 48)
    try check("From a button of a task, ⇥ leaves the list too", window.firstResponder === screen.column.parkedToggle)

    // Answered with a key, the next task takes the keyboard; the key still held down answers nothing.
    window.makeFirstResponder(second); press(" ", 49)
    try check("Space completes the task and the keyboard goes on with the next one still open", spin { window.firstResponder === third } && !third.item.completed)
    let writes = fixture.source.writes.count
    for (key, code) in [("\u{7F}", UInt16(51)), (" ", 49), ("a", 0)] { press(key, code, held: true) }
    spin(timeout: 0.1) { false }
    try check("A key held down neither deletes nor completes the next one", window.firstResponder === third && !third.item.completed
        && fixture.source.writes.dropFirst(writes).allSatisfy { $0.originID != third.item.originID } && screen.column.items.contains { $0.id == third.item.id })
    // A sync takes away the task whose title is being written.
    let kept = screen.column.items
    window.makeFirstResponder(third); press("e", 14)
    try check("E writes its title", third.editor != nil)
    screen.column.update(items: kept.filter { $0.id != third.item.id }, today: fixture.today)
    try check("What is being typed never lands on another task", !(window.firstResponder is TaskRowView))
    screen.column.update(items: kept, today: fixture.today)
    let back = screen.column.rows[third.item.id]!
    window.makeFirstResponder(back)
    screen.column.update(items: kept.filter { $0.id != back.item.id }, today: fixture.today)
    try check("Nor does the focus jump when nobody pressed a key", !(window.firstResponder is TaskRowView))
    screen.column.update(items: kept, today: fixture.today); window.makeFirstResponder(screen.column.rows[back.item.id])
    // One white border at a time: where the keyboard is.
    func bordered() -> [PlannerItemView] { grid.itemViews.values.filter(\.selected) }
    window.makeFirstResponder(grid); grid.select(nil); press("\u{F701}", 125)
    let block = grid.selectedID
    try check("On the calendar, one block has the border", bordered().map(\.item.id) == [block])
    window.makeFirstResponder(screen.column.orderedRows.first)
    try check("On the list, no block has it", bordered().isEmpty && grid.selectedID == nil)
    fixture.organizer.editBlock(block!)
    try check("The editor opens", screen.blockEditor != nil)
    try check("Its sheet lets ⌘Q close the app", !OrganizerScreen.sheet(NSSize(width: 400, height: 300)).preventsApplicationTerminationWhenModal)
    fixture.organizer.closeEditor()
    try check("Its editor closed, the block has the keyboard and not only the border", window.firstResponder === grid && bordered().map(\.item.id) == [block])

    // Two blocks: the one that comes next, and the other.
    let one = fixture.service.events
    fixture.service.events = one + [fixture.event("Repasar", fixture.at(8), fixture.at(9))]
    fixture.organizer.render(); screen.layoutSubtreeIfNeeded()
    func now(_ event: NSEvent) { NSApp.postEvent(event, atStart: true); _ = NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) }
    func key(_ characters: String, _ code: UInt16) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }
    if let next = grid.upcoming?.id, let other = grid.itemViews.first(where: { $0.key != next && $0.value.item.kind == .block })?.key {
        window.makeFirstResponder(grid); grid.select(other); window.makeFirstResponder(screen.column.newTask)
        now(key("\t", 48)); window.makeFirstResponder(grid)
        try check("⇥ back to the calendar finds the block it left, with its border", bordered().map(\.item.id) == [other])
        now(key("a", 0)); window.makeFirstResponder(screen.column.newTask); window.makeFirstResponder(grid); grid.select(other)
        screen.planner.goToToday()
        try check("⌘T gives the border to what comes next, also after a click", bordered().map(\.item.id) == [next])
        grid.select(other); screen.planner.showDetail(other); screen.planner.goToToday()
        try check("With a card open, ⌘T leaves it its block", grid.selectedID == other)
        screen.planner.closeDetail(); window.makeFirstResponder(screen.column.orderedRows.first)
        let view = grid.itemViews[other]!
        let rightClick = NSEvent.mouseEvent(with: .rightMouseDown, location: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        _ = grid.menu(for: rightClick)
        try check("The other button takes the keyboard to the block it marks", window.firstResponder === grid && bordered().map(\.item.id) == [other])
        // What is being written on the calendar is made, as with a click.
        let create = grid.onCreateBlock; var made: [String] = []
        grid.onCreateBlock = { _, _, title, _ in made.append(title) }
        grid.beginDraft(fixture.at(12), fixture.at(13)); grid.draftTitle = "Preparar clase"
        _ = grid.menu(for: rightClick)
        try check("The other button makes the block being written", made == ["Preparar clase"] && grid.draft == nil && window.firstResponder === grid)
        grid.onCreateBlock = create
    } else { try check("The day has two blocks", false) }
    fixture.service.events = one; fixture.organizer.render(); screen.layoutSubtreeIfNeeded()

    // ⌫ with the keyboard on a task: the next one takes it.
    let open = screen.column.orderedRows.filter { !$0.item.completed }, gone = open[0], after = open[1]
    window.makeFirstResponder(gone); press("\u{7F}", 51)
    try check("⌫ deletes the task and the keyboard goes on with the next one", window.firstResponder === after
        && spin { screen.column.rows[gone.item.id] == nil } && window.firstResponder === after)
    window.makeFirstResponder(screen.column.rows[third.item.id])
    screen.planner.select(.week); screen.layoutSubtreeIfNeeded()
    try check("In the week the calendar has the keyboard", window.firstResponder === grid)
    screen.planner.select(.day); screen.layoutSubtreeIfNeeded(); press("\t", 48); press("\t", 48)
    try check("Back in the day, ⇥ finds the same task", (window.firstResponder as? TaskRowView)?.item.id == third.item.id)
    try check("The date's ring goes around the whole view, with room for the text inside",
        screen.title.focusRingType != .none && screen.title.focusRingMaskBounds == screen.title.bounds && screen.title.shownSize == OrganizerTitle.size)
    // A notice floats over the foot of the list.
    let shell = fixture.app.shell!, column = screen.column
    shell.notify(""); shell.view.layoutSubtreeIfNeeded()  // The one of the task deleted above.
    column.update(items: (0..<30).map { TaskItem(id: "larga\($0)", origin: .todoist, originID: "larga\($0)", title: "Tarea \($0)", project: "Tienda", due: TaskDue(date: OrganizerFixture.day(fixture.today, 0)), version: "v1") }, today: fixture.today)
    shell.view.layoutSubtreeIfNeeded(); column.layoutSubtreeIfNeeded()
    guard let low = column.orderedRows.last(where: { $0.convert($0.bounds, to: column).maxY <= column.scroll.frame.maxY }), low !== column.orderedRows.last else {
        try check("A list longer than its column (\(column.orderedRows.count) rows to \(column.orderedRows.last?.frame.maxY ?? 0) in \(column.scroll.frame), hidden \(column.isHiddenOrHasHiddenAncestor))", false); return
    }
    window.makeFirstResponder(low)
    shell.offerUndo("Bloque movido") {}; shell.view.layoutSubtreeIfNeeded()
    let toast = shell.view.toast
    func clear(_ row: NSView) -> Bool { !toast.isHidden && row.convert(row.bounds, to: shell.view).maxY <= toast.frame.minY }
    try check("A notice never covers the task that has the keyboard (\(low.convert(low.bounds, to: shell.view)) over \(toast.frame))", window.firstResponder === low && clear(low))
    column.focusRow(column.orderedRows.last!.item.id)
    try check("The last task comes out from under it", clear(column.orderedRows.last!))
    shell.notify(""); shell.view.layoutSubtreeIfNeeded()
    try check("Gone, the list ends at its foot again", toast.isHidden && column.scroll.contentInsets.bottom == 0
        && column.position == column.document.bounds.height - column.scroll.contentSize.height)
    // The keyboard on a task scrolled out of sight: the list stays where it is being looked at.
    window.makeFirstResponder(column.orderedRows[0]); column.position = 300
    shell.offerUndo("Bloque movido") {}; shell.view.layoutSubtreeIfNeeded()
    try check("A notice does not take the list back to a task out of sight", !toast.isHidden && column.position == 300)
    shell.notify(""); shell.view.layoutSubtreeIfNeeded()
    // The reminders under the tasks take the keyboard too.
    var context = TaskColumnContext()
    context.memos = [TaskMemo(id: "marta", title: "Cumpleaños de Marta", day: OrganizerFixture.day(fixture.today, 3), daysLeft: 3)]
    column.update(items: column.items, today: fixture.today, context: context)
    shell.view.layoutSubtreeIfNeeded(); column.position = 9999
    let memo = column.memoRows[0]; window.makeFirstResponder(memo)
    shell.offerUndo("Bloque movido") {}; shell.view.layoutSubtreeIfNeeded()
    try check("Nor does it cover a reminder with the keyboard", window.firstResponder === memo && clear(memo))
    shell.notify(""); shell.view.layoutSubtreeIfNeeded()
    fixture.app.shell.onHide()
    try check("Closed with the focus on the date, it opens again on the calendar with no ring", window.firstResponder === grid && grid.focusRingType == .none && !window.isVisible)

    // A click: the window asks the view it lands on while the press is the current event.
    let down = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    NSApp.postEvent(down, atStart: true); _ = NSApp.nextEvent(matching: .leftMouseDown, until: nil, inMode: .default, dequeue: true)
    try check("A click presses the date without taking the focus", NSApp.currentEvent?.type == .leftMouseDown && !screen.title.acceptsFirstResponder)
    window.close()
}
