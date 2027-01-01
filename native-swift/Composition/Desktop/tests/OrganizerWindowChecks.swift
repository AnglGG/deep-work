import AppKit
@testable import DesktopComposition
import NativeApp
import AppShell
import CalendarDomain
import RoutinesDomain
import TasksDomain
@testable import TasksUI
@testable import PlannerUI
@testable import AppShell

/// One organizer window from fakes: tasks column, planner with Google events and blocks, the real session with its
/// real minutes and the «Al día» detail; rendered light/dark × normal/compact.
@MainActor func organizerWindowChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Organizer first refresh reads the task origin off the main thread", try fixture.start())
    let block = fixture.event("Práctica 4 de Danza", fixture.at(9), fixture.at(10, 30), url: OrganizerPlan.blockURL(taskID: fixture.taskID("t1")))
    let meeting = fixture.event("Reunión de equipo", fixture.at(11), fixture.at(12), account: "Tienda", guests: true, foreign: true)
    let focus = fixture.event("Escribir memoria", fixture.at(16), fixture.at(17, 30))
    fixture.service.events = [block, meeting, focus]
    try fixture.finishedSession(from: block, fixture.at(9, 5), fixture.at(10, 20))
    fixture.organizer.render()
    let items = fixture.organizer.screen.planner.state.items
    let planned = items.first { $0.kind == .block && $0.taskID == fixture.taskID("t1") }
    try check("Task block keeps its plan outline and the real session inside it", planned.map {
        $0.start == fixture.at(9) && $0.end == fixture.at(10, 30) && $0.session == DateInterval(start: fixture.at(9, 5), end: fixture.at(10, 20))
    } ?? false)
    try check("Real minutes are the session's", planned?.realMinutes == 75)
    try check("Task block names its origin and project", planned?.source == "Todoist" && planned?.project == "Universidad")
    try check("Foreign event is grey and read-only with its account", items.contains { $0.kind == .event && $0.title == "Reunión de equipo" && !$0.editable && $0.account == "Tienda" })
    try check("Own Deep Work block without a task is an editable block", items.contains { $0.kind == .block && $0.title == "Escribir memoria" && $0.editable && $0.taskID == nil })
    let column = fixture.organizer.screen.column
    try check("The column lists what can be done now by priority, within each by date; what has a day ahead, folded", column.items.count == 5 && column.listing.sections.map { $0.items.map(\.title) }
        == [["Revisar presupuesto", "Llamar al gestor", "Práctica 4 de Danza", "Ideas para el blog"], []])
    try check("Deadline flags: open tasks with a Todoist deadline in the visible days, never at risk; `due` alone gives none", {
        let calendar = fixture.organizer.calendar, now = fixture.at(12), today = calendar.startOfDay(for: now)
        func key(_ days: Int) -> String { RoutineDays.key(calendar.date(byAdding: .day, value: days, to: today)!, calendar) }
        func task(_ id: String, deadline: String?, due: String? = nil, done: Bool = false) -> TaskItem {
            var item = TaskItem(id: id, origin: .todoist, originID: id, title: id, due: due.map { TaskDue(date: $0) }, completed: done, version: "1")
            item.deadline = deadline; return item
        }
        let tasks = [task("hoy", deadline: key(0), due: key(0)), task("pasado", deadline: key(2)), task("hecha", deadline: key(1), done: true),
                     task("sin", deadline: nil, due: key(1)), task("fuera", deadline: key(3))]
        let range = DateInterval(start: today, end: calendar.date(byAdding: .day, value: 3, to: today)!)
        let flags = OrganizerPlan.deadlines(tasks, range: range, atRisk: [], calendar: calendar)
        return flags.map(\.title) == ["hoy", "pasado"] && flags.allSatisfy { !$0.atRisk }
            && flags.map(\.day) == [today, calendar.date(byAdding: .day, value: 2, to: today)!] && flags.allSatisfy { $0.source == "Todoist" }
    }() && fixture.organizer.screen.planner.state.deadlineFlags.allSatisfy { !$0.atRisk })
    let detail = fixture.organizer.screen.detail
    try check("No notice while everything is current; the detail lists each origin and Notion off", fixture.organizer.screen.barNotice == nil
        && fixture.organizer.screen.notice.isHidden
        && detail.contains("Todoist: al día") && detail.contains("Notion: sin configurar") && detail.contains("Google Calendar:"))
    let bar = fixture.organizer.screen, picked = fixture.organizer.runtime.calendar.settings.visibleIDs
    try fixture.organizer.runtime.calendar.configure(enabled: true, visibleIDs: picked + ["se-fue"]); fixture.organizer.render()
    let quiet = bar.barNotice == .missing && !bar.notice.isHidden && bar.notice.quiet && bar.notice.quietSymbol.hasPrefix("calendar") && bar.notice.image != nil && !bar.detailOpen
    bar.notice.handler(); let reads = bar.detailOpen && bar.detail.contains("no están todos los que elegiste")
    try fixture.organizer.runtime.calendar.configure(enabled: true, visibleIDs: picked); fixture.organizer.render()
    try check("A chosen calendar that is gone is said in the bar with no error, its detail says what to do, and both leave with it", quiet && reads && bar.barNotice == nil && !bar.detailOpen)
    let button = OrganizerButton("Aviso", kind: .notice), loud = !button.showsBorderOnlyWhileMouseInside
    button.quiet = true; let grey = button.showsBorderOnlyWhileMouseInside
    button.quiet = false
    try check("An error after «Sincronizando…» has its border back", loud && grey && !button.showsBorderOnlyWhileMouseInside && button.bezelStyle == .push)
    fixture.organizer.mode = .week; fixture.organizer.render()
    let range = fixture.organizer.screen
    range.layoutSubtreeIfNeeded()
    try check("A week takes the whole width, its days in one line", range.column.isHidden && range.planner.frame.width == range.bounds.width && !range.title.stacked)
    range.title.handler()
    try check("The date pressed goes from the week to its day, and back", fixture.organizer.mode == .day && range.showsColumn && { range.title.handler(); return fixture.organizer.mode == .week }())
    fixture.organizer.mode = .threeDays; fixture.organizer.render()
    try check("The bar names the visible range (3 días chosen with ⌘2)", fixture.organizer.screen.title.text == fixture.organizer.screen.planner.rangeTitle)
    fixture.organizer.mode = .day; fixture.organizer.render()

    for (name, size) in [("normal", NSSize(width: 1440, height: 900)), ("compact", NSSize(width: 960, height: 600))] {
        let url = root.appendingPathComponent("organizer-\(name).png")
        try fixture.render(size, to: url)
        let screen = fixture.organizer.screen
        try check("Organizer \(name): the date over the list, the list on black under it and the day at their right",
            screen.title.frame.minY >= OrganizerScreen.barHeight && screen.title.frame.minY == screen.column.frame.minY && !screen.column.isHidden
            && screen.column.frame.width == OrganizerScreen.columnWidth && screen.column.frame.maxX <= screen.planner.frame.minX && screen.planner.frame.maxX <= screen.bounds.width
            && screen.column.heading == screen.title.ink && screen.column.subheading == screen.title.quiet && screen.title.clear && FileManager.default.fileExists(atPath: url.path))
    }
    try check("The window is always dark", fixture.app.shell.view.appearance?.name == .darkAqua && fixture.window.window.appearance?.name == .darkAqua)
    try check("Organizer fixture stays hidden", !fixture.window.window.isVisible && !NSApp.isActive)
}
