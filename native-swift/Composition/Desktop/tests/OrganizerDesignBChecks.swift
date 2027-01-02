import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
import MotionSystem
@testable import TasksUI
@testable import PlannerUI
@testable import AppShell

/// Diseño B (aprobado el 19/12/2026): the bar keeps only the title; the range moves with ⌘T ⌘← ⌘→ ⌘1 ⌘2 ⌘3 and the
/// «Visualización» menu; the column is one Bandeja; dropping makes blocks without a
/// dialog (the running block stays on the day, timer in the notch); ↓ ↑ walk the blocks and ↵ starts the selected one;
/// tokens follow «Aumentar contraste». Renders: bandeja-unica.png, bloque-en-marcha.png.
@MainActor func organizerDesignBChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let fixture = try OrganizerFixture(root.appendingPathComponent("state"))
    try check("B: the organizer starts", try fixture.start())
    let organizer = fixture.organizer, screen = organizer.screen, planner = screen.planner, column = screen.column, shell = fixture.app.shell!
    func key(_ characters: String, code: UInt16, flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }
    func render(_ name: String) throws {
        try fixture.render(NSSize(width: 1440, height: 900), to: root.appendingPathComponent(name))
    }

    // 1. The day by default; the range by keyboard and menu.
    try check("B: the day is the default view", planner.state.mode == .day && organizer.mode == .day)
    organizer.navigation(for: key("2", code: 19, flags: .command))?()
    try check("⌘2 shows three days, ⌘3 the week, ⌘1 the day again", planner.state.mode == .threeDays && {
        organizer.navigation(for: key("3", code: 20, flags: .command))?(); let week = planner.state.mode == .week
        organizer.navigation(for: key("1", code: 18, flags: .command))?(); return week && planner.state.mode == .day }())
    let today = planner.state.anchor
    organizer.navigation(for: key("\u{F703}", code: 124, flags: .command))?()
    let moved = planner.state.anchor
    organizer.navigation(for: key("t", code: 17, flags: .command))?()
    try check("⌘→ moves a day, ⌘T comes back to today", moved == fixture.organizer.calendar.date(byAdding: .day, value: 1, to: today) && planner.state.anchor == today)
    try check("Plain keys and keys while typing are not navigation", organizer.navigation(for: key("t", code: 17)) == nil
        && organizer.navigation(for: key("2", code: 19, flags: [.command, .shift])) == nil)
    let menu = organizer.viewMenuItems()
    try check("«Visualización» lists Ir a hoy ⌘T, Anterior, Siguiente, Día ⌘1, 3 días ⌘2, Semana ⌘3",
        menu.filter { !$0.isSeparatorItem }.map(\.title) == ["Ir a hoy", "Anterior", "Siguiente", "Día", "3 días", "Semana", "Tablero"]
        && menu.first?.keyEquivalent == "t" && menu.first { $0.title == "Semana" }?.keyEquivalent == "3")
    shell.view.frame.size = NSSize(width: 1440, height: 900); shell.view.layoutSubtreeIfNeeded()
    let mainMenu = shell.makeMenu()
    try check("The single screen's menu bar carries «Visualización»", mainMenu.items.contains { $0.submenu?.title == "Visualización" })
    // «Tarea» and «Bloque»: made when they open, of what is chosen, showing the keys that already did it.
    func opened(_ title: String) -> [NSMenuItem] {
        let menu = mainMenu.items.compactMap(\.submenu).first { $0.title == title }!
        menu.delegate?.menuNeedsUpdate?(menu); return menu.items.filter { !$0.isSeparatorItem }
    }
    fixture.window.window.makeFirstResponder(nil); planner.select(nil as String?)
    try check("With nothing chosen they offer a new one and say how to get the rest", opened("Tarea").map(\.title) == ["Nueva tarea", "Elige una tarea para ver qué puedes hacer"]
        && opened("Bloque").map(\.title) == ["Nuevo bloque", "Elige un bloque para ver qué puedes hacer"])
    let first = column.orderedRows[0]; fixture.window.window.makeFirstResponder(first)
    let offered = opened("Tarea"), date = offered.first { $0.title == "Fecha…" }
    try check("«Tarea» shows the keys of the row with the focus (\(offered.map { $0.title + " " + $0.keyEquivalent }.joined(separator: " · ")))",
        date?.keyEquivalent == "f" && date?.submenu == nil && offered.contains { $0.title == "Completar" && $0.keyEquivalent == " " }
            && offered.contains { $0.title == "Planificar…" && $0.keyEquivalent == "p" })
    try check("A letter stays a letter: these menus take no key", {
        // Harmless letters: were they taken, a new task or a draft would open, never a menu.
        _ = opened("Bloque"); _ = opened("Tarea")
        return !mainMenu.performKeyEquivalent(with: key("n", code: 45)) && !mainMenu.performKeyEquivalent(with: key("c", code: 8)) && planner.grid.draft == nil
    }())
    fixture.window.window.makeFirstResponder(nil)

    // 2. One list by priority, within each by date.
    organizer.render()
    try check("One list: «Siguiente» by priority, within each by date, and the day ahead under «Más tarde»", column.listing.sections.map(\.title) == ["Siguiente", "Más tarde · 1 ▸"]
        && column.listing.sections.map { $0.items.map(\.originID) } == [["t2", "t3", "t1", "t5"], []])
    let all = column.listing.sections.flatMap(\.items).map(\.id)
    try check("No task is listed twice in the Bandeja", all.count == Set(all).count)
    try render("bandeja-unica.png")

    // 3. Dropping on the hour now opens composition starting now; confirming starts the block, with the day still on screen.
    let practice = fixture.taskID("t1"), budget = fixture.taskID("t2")
    planner.onDropTask(practice, fixture.at(14)); organizer.commitComposing()
    organizer.render()
    guard let block = organizer.openSession.flatMap({ organizer.sessionBlock($0) }) else { try check("B: a block is running", false); return }
    try check("Dropping on the current hour starts its block with its task active, and the day stays on screen",
        organizer.activeTask == practice && !planner.isHidden && screen.accessibilityChildren()?.contains { ($0 as? NSView) === planner } == true)
    planner.onDropTaskInBlock(budget, block)
    fixture.clock.now = fixture.at(14, 25).timeIntervalSince1970 * 1000
    organizer.render()
    try check("A task dropped on the running block joins its list and becomes the active one",
        organizer.state.blockTasks[block]?.contains { $0.taskID == budget } == true && organizer.activeTask == budget)
    try render("bloque-en-marcha.png")
    try fixture.runtime.commands.finish(); organizer.sessionChanged(); organizer.render()

    // 7. The calendar by keyboard: ↓ picks the next box, ↵ starts a block of today.
    organizer.createBlock(title: "Noche", start: fixture.at(20), end: fixture.at(21), taskID: nil)
    organizer.render()
    let night = fixture.service.events.first { $0.title == "Noche" }!.eventID
    let grid = planner.grid
    grid.select(nil)
    _ = grid.handleKey(key("", code: 125))
    var steps = 0
    while grid.selectedID != night && steps < 12 { _ = grid.handleKey(key("", code: 125)); steps += 1 }
    try check("↓ walks the boxes by time up to the block at 20:00", grid.selectedID == night)
    try check("The next block shows its ▶ at rest; the others only on hover or selection",
        grid.itemViews[night]?.next == true && grid.itemViews[night]?.play?.isHidden == false)
    _ = grid.handleKey(key("\r", code: 36))
    // ↵ opens the block's card, as a click does (round 7); starting it is the explicit ▶ / «Empezar».
    try check("↵ on a block of today opens its card without starting it",
        spin { organizer.screen.planner.detailShown } && organizer.openSession.flatMap { organizer.sessionBlock($0) } != night)
    organizer.screen.planner.closeDetail()
    organizer.screen.planner.onStart(night)
    try check("«Empezar» on a block of today starts it", spin { organizer.openSession.flatMap { organizer.sessionBlock($0) } == night })
    try fixture.runtime.commands.finish(); organizer.sessionChanged(); organizer.render()

    // 8. «Aumentar contraste»: the tokens change, not only the appearance name.
    let aqua = NSAppearance(named: .aqua)!
    func hex(_ color: NSColor) -> String {
        var value = ""
        aqua.performAsCurrentDrawingAppearance { let c = color.usingColorSpace(.sRGB)!; value = String(format: "%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255))) }
        return value
    }
    let normal = (hex(Theme.text2), hex(Theme.muted), hex(Theme.line))
    Theme.systemIncreasesContrast = true
    let high = (hex(Theme.text2), hex(Theme.muted), hex(Theme.line))
    Theme.systemIncreasesContrast = false
    try check("Aumentar contraste lightens secondary text, quiet text and lines (\(normal) → \(high))",
        normal == ("98989D", "98989D", "2A2A2C") && high == ("C7C7CC", "C7C7CC", "8E8E93"))
    organizer.stop()
}
