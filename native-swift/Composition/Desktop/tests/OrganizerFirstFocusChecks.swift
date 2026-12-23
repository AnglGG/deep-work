import AppKit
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

    func press(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
        window.firstResponder?.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
    }
    var captures = 0; screen.column.onNewTask = { captures += 1 }
    press("n", 45); press("\u{F701}", 125)
    try check("From there N captures and ↓ takes the next block, now with its ring", captures == 1 && grid.selectedID != nil && grid.focusRingType != .none)

    // The tasks arrived after the window made its own order of the keys.
    window.makeFirstResponder(grid)
    var round: [NSResponder?] = []
    for _ in 0..<5 { press("\t", 48); round.append(window.firstResponder) }
    let rows = screen.column.orderedRows
    try check("⇥ goes from the calendar to the date, the first task, «Nueva tarea», the filter and round again (\(round.map { String(describing: $0.map { type(of: $0) }) }))",
        round.first! === screen.title && round[1] === rows.first && !rows.isEmpty && round.contains { $0 === screen.column.newTask } && round.contains { $0 === grid })
    window.makeFirstResponder(rows.last); press("\t", 48)
    try check("Any task is the same stop: one ⇥ leaves the list", window.firstResponder === screen.column.newTask)
    press("\t", 48, .shift); press("\t", 48, .shift); press("\t", 48, .shift)
    try check("⇧⇥ goes back the same way", window.firstResponder === grid)

    let second = rows[1], third = rows[2]
    window.makeFirstResponder(second); window.makeFirstResponder(grid); press("\t", 48); press("\t", 48)
    try check("⇥ comes back to the last task that had the keyboard", window.firstResponder === second)
    screen.column.update(items: screen.column.items.filter { $0.id != second.item.id }, today: fixture.today)
    try check("Its task gone, the keyboard goes on with the next one", window.firstResponder === third)
    screen.planner.select(.week); screen.layoutSubtreeIfNeeded()
    try check("In the week the calendar has the keyboard", window.firstResponder === grid)
    screen.planner.select(.day); screen.layoutSubtreeIfNeeded(); press("\t", 48); press("\t", 48)
    try check("Back in the day, ⇥ finds the same task", window.firstResponder === third)
    try check("The date's ring goes around the whole view, with room for the text inside",
        screen.title.focusRingType != .none && screen.title.focusRingMaskBounds == screen.title.bounds && screen.title.shownSize == OrganizerTitle.size)
    fixture.app.shell.onHide()
    try check("Closed with the focus on the date, it opens again on the calendar with no ring", window.firstResponder === grid && grid.focusRingType == .none && !window.isVisible)

    // A click: the window asks the view it lands on while the press is the current event.
    let down = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    NSApp.postEvent(down, atStart: true); _ = NSApp.nextEvent(matching: .leftMouseDown, until: nil, inMode: .default, dequeue: true)
    try check("A click presses the date without taking the focus", NSApp.currentEvent?.type == .leftMouseDown && !screen.title.acceptsFirstResponder)
    window.close()
}
