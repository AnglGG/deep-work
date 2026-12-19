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
/// «Visualización» menu (legend on demand, appearance); the column is one Bandeja; dropping makes blocks without a
/// dialog; the running block opens the cabina de foco (1–9 switch tasks, ✓ completes and moves to the next, Pausar,
/// Terminar) and its end asks the outcomes already inferred; ↓ ↑ walk the blocks and ↵ starts the selected one; tokens
/// follow «Aumentar contraste». Renders: cabina-{claro,oscuro}.png, cierre-{claro,oscuro}.png, bandeja-unica.png.
@MainActor func organizerCockpitChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let fixture = try OrganizerFixture(root.appendingPathComponent("state"))
    try check("Cabina: the organizer starts", try fixture.start())
    let organizer = fixture.organizer, screen = organizer.screen, planner = screen.planner, column = screen.column, shell = fixture.app.shell!
    func key(_ characters: String, code: UInt16, flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }
    func render(_ name: String, dark: Bool) throws {
        shell.chooseAppearance(dark ? .dark : .light)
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
    try check("«Visualización» lists Ir a hoy ⌘T, Anterior, Siguiente, Día ⌘1, 3 días ⌘2, Semana ⌘3, Mostrar leyenda and Apariencia",
        menu.filter { !$0.isSeparatorItem }.map(\.title) == ["Ir a hoy", "Anterior", "Siguiente", "Día", "3 días", "Semana", "Mostrar leyenda", "Apariencia"]
        && menu.first?.keyEquivalent == "t" && menu.first { $0.title == "Semana" }?.keyEquivalent == "3"
        && menu.first { $0.title == "Apariencia" }?.submenu?.items.contains { $0.title == "Oscuro" } == true)
    try check("The legend is hidden until asked for", !planner.showsLegend && planner.legendFrame == nil)
    if let legend = menu.first(where: { $0.title == "Mostrar leyenda" }) as? OrganizerMenuItem {
        legend.onRun(); organizer.render(); screen.layoutSubtreeIfNeeded()
        try check("«Mostrar leyenda» shows it (and ticks)", planner.showsLegend && legend.state == .on)
        legend.onRun()
    }
    shell.view.frame.size = NSSize(width: 1440, height: 900); shell.view.layoutSubtreeIfNeeded()
    let mainMenu = shell.makeMenu()
    try check("The single screen's menu bar carries «Visualización»", mainMenu.items.contains { $0.submenu?.title == "Visualización" })

    // 2. One Bandeja: Ahora's sections, then «Sin fecha», then «Más adelante» folded.
    organizer.render()
    let titles = column.listing.sections.compactMap(\.title)
    try check("Bandeja única: no tabs on screen, «Sin fecha · 1» and «Más adelante · 1 ▸» folded (\(titles))",
        column.tabButtons.values.allSatisfy(\.isHidden) && titles.contains("Sin fecha · 1") && titles.contains("Más adelante · 1 ▸")
        && column.listing.sections.first { TaskListing.isLater($0) }?.items.isEmpty == true && !column.laterToggle.isHidden)
    column.laterToggle.handler()
    try check("Its toggle unfolds «Más adelante» with the tasks of later days", column.laterOpen
        && column.listing.sections.first { TaskListing.isLater($0) }?.items.map(\.originID) == ["t4"]
        && column.laterToggle.accessibilityLabel()?.hasSuffix("desplegado") == true)
    let all = column.listing.sections.flatMap(\.items).map(\.id)
    try check("No task is listed twice in the Bandeja", all.count == Set(all).count)
    try render("bandeja-unica.png", dark: false)
    column.toggleLater()

    // 3. The cabina: dropping on the hour now starts the block; a second task joins; 1–9, ✓, pause, end.
    let practice = fixture.taskID("t1"), budget = fixture.taskID("t2"), call = fixture.taskID("t3")
    planner.onDropTask(practice, fixture.at(14, 15))
    organizer.render()
    guard let block = organizer.openSession.flatMap({ organizer.sessionBlock($0) }) else { try check("Cabina: a block is running", false); return }
    try check("Starting a block opens the cabina over the calendar, with its task active", !screen.cockpit.isHidden
        && screen.cockpit.model?.rows.map(\.id) == [practice] && screen.cockpit.model?.rows.first?.active == true
        && screen.cockpit.frame == planner.frame && screen.focusReturn.isHidden)
    planner.onDropTaskInBlock(budget, block)
    fixture.clock.now = fixture.at(14, 25).timeIntervalSince1970 * 1000
    organizer.render()
    try check("A task dropped on the running block joins the cabina's list and becomes the active one",
        screen.cockpit.model?.rows.map(\.id) == [practice, budget] && organizer.activeTask == budget)
    screen.cockpit.keyDown(with: key("1", code: 18))
    try check("Key 1 makes the first task the active one", organizer.activeTask == practice)
    fixture.clock.now = fixture.at(14, 40).timeIntervalSince1970 * 1000
    screen.cockpit.tick()
    let remaining = screen.cockpit.timer.stringValue
    // The block runs 14:00–16:30 (2 h 30); at 14:40 there are 110 min left.
    try check("The countdown is the session's real time left (\(remaining)), 104 pt with tabular digits",
        remaining == "1:50:00" && screen.cockpit.timer.font == OrganizerCockpitView.timerFont)
    try check("Each row has a real button for the task and for its circle, with the key named for VoiceOver",
        screen.cockpit.rowViews.count == 2 && screen.cockpit.rowViews[0].title.accessibilityLabel() == "Ahora: Práctica 4 de Redes, tecla 1"
        && screen.cockpit.rowViews[1].check.accessibilityLabel() == "Completar «Revisar presupuesto»")
    screen.cockpit.onPause()
    try check("Pausar pauses the session and the cabina says so", organizer.openSession?.phase == "paused" && screen.cockpit.model?.paused == true
        && screen.cockpit.pause.title.hasPrefix("Reanudar"))
    screen.cockpit.onPause()
    try check("…and Reanudar resumes it", organizer.openSession?.phase == "running")
    try render("cabina-claro.png", dark: false)
    try render("cabina-oscuro.png", dark: true)
    screen.cockpit.onDone(practice)
    try check("✓ completes the active task in its origin and the next pending task becomes active",
        spin { fixture.source.items["t1"]?.completed == true } && organizer.activeTask == budget)

    // 4. «Ver el día» and back.
    screen.cockpit.keyDown(with: key("\u{1b}", code: 53))
    organizer.render(); screen.layoutSubtreeIfNeeded()
    try check("esc shows the day and the bar offers «Volver al foco»", screen.cockpit.isHidden && !screen.focusReturn.isHidden
        && screen.focusReturn.frame.maxY <= OrganizerScreen.barHeight && screen.accessibilityChildren()?.contains { ($0 as? NSView) === screen.focusReturn } == true)
    screen.focusReturn.handler()
    try check("«Volver al foco» brings the cabina back", !screen.cockpit.isHidden && screen.focusReturn.isHidden)

    // 5. Terminar: the outcomes come already inferred; «Cerrar bloque» writes them.
    fixture.clock.now = fixture.at(15).timeIntervalSince1970 * 1000
    screen.cockpit.onFinish()
    organizer.render()
    let closing = screen.cockpit.model?.closing
    try check("Terminar ends the session and asks each outcome, inferred: done → Hecha, with time → Parcial (\(closing?.map(\.outcome.rawValue) ?? []))",
        organizer.openSession == nil && closing?.map(\.id) == [practice, budget] && closing?.map(\.outcome) == [.complete, .partial]
        && !screen.cockpit.close.isHidden && screen.cockpit.pause.isHidden)
    try render("cierre-claro.png", dark: false)
    try render("cierre-oscuro.png", dark: true)
    screen.cockpit.outcomeViews.last?.control.selectedSegment = 2
    screen.cockpit.keyDown(with: key("\r", code: 36))
    try check("↵ closes the block: each outcome saved on it, the cabina gone",
        organizer.state.blockTasks[block]?.map(\.outcome) == ["complete", "missed"] && screen.cockpit.isHidden && organizer.cockpitClosing == nil)

    // 6. Ending from the notch (⌘. / «Terminar bloque») also asks the outcomes.
    organizer.createBlock(title: "Tarde", start: fixture.at(15, 30), end: fixture.at(16, 30), taskID: nil)
    let later = fixture.service.events.first { $0.title == "Tarde" }!.eventID
    organizer.render()
    fixture.clock.now = fixture.at(15, 31).timeIntervalSince1970 * 1000
    planner.onDropTaskInBlock(call, later)
    try check("Dropping on a block in progress starts it and opens the cabina", organizer.openSession != nil && !screen.cockpit.isHidden)
    fixture.clock.now = fixture.at(15, 41).timeIntervalSince1970 * 1000
    try fixture.runtime.commands.finish()
    organizer.sessionChanged(); organizer.render()
    try check("A block ended from the notch shows its closing too", screen.cockpit.model?.closing?.map(\.id) == [call]
        && screen.cockpit.model?.closing?.first?.outcome == .partial)
    screen.cockpit.onDay()
    try check("esc on the closing leaves the outcomes to the log's inference", screen.cockpit.isHidden && organizer.state.blockTasks[later]?.first?.outcome == nil)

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
    try check("↵ on a block of today starts it", spin { organizer.openSession.flatMap { organizer.sessionBlock($0) } == night })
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
    try check("Aumentar contraste darkens secondary text, quiet text and lines (\(normal) → \(high))",
        normal == ("62625E", "6B6B67", "E6E6E2") && high == ("3D3D3A", "4E4E4A", "8C8C88"))
    organizer.stop()
}
