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
/// iPhone time, routines and the «Al día» detail; rendered light/dark × normal/compact.
@MainActor func organizerWindowChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Organizer replaces the calendar slot in the same window", fixture.app.shell.view.subviews.contains(fixture.organizer.screen)
        && fixture.organizer.screen.subviews.contains(fixture.app.calendar))
    try check("Organizer first refresh reads the task origin off the main thread", try fixture.start())
    let block = fixture.event("Práctica 4 de Redes", fixture.at(9), fixture.at(10, 30), url: OrganizerPlan.blockURL(taskID: fixture.taskID("t1")))
    let meeting = fixture.event("Reunión de equipo", fixture.at(11), fixture.at(12), account: "CutMax", guests: true, foreign: true)
    let focus = fixture.event("Escribir memoria", fixture.at(16), fixture.at(17, 30))
    fixture.service.events = [block, meeting, focus]
    try fixture.finishedSession(from: block, fixture.at(9, 5), fixture.at(10, 20))
    fixture.organizer.render()
    let items = fixture.organizer.screen.planner.state.items
    let planned = items.first { $0.kind == .block && $0.taskID == fixture.taskID("t1") }
    try check("Task block keeps its plan outline and the real session inside it", planned.map {
        $0.start == fixture.at(9) && $0.end == fixture.at(10, 30) && $0.session == DateInterval(start: fixture.at(9, 5), end: fixture.at(10, 20))
    } ?? false)
    try check("Real minutes are the session minus iPhone time (UsageAttribution)", planned?.realMinutes == 65 && planned?.iPhoneMinutes == 10
        && planned?.iPhone == [DateInterval(start: fixture.at(9, 40), end: fixture.at(9, 50))])
    try check("Task block names its origin and project", planned?.source == "Todoist" && planned?.project == "Universidad")
    try check("Foreign event is grey and read-only with its account", items.contains { $0.kind == .event && $0.title == "Reunión de equipo" && !$0.editable && $0.account == "CutMax" })
    try check("Own Deep Work block without a task is an editable block", items.contains { $0.kind == .block && $0.title == "Escribir memoria" && $0.editable && $0.taskID == nil })
    let routines = items.filter { $0.kind == .routine && fixture.organizer.calendar.isDate($0.start, inSameDayAs: fixture.today) }
    try check("Routines come from RoutinesDomain with done state and streak", routines.count == 2
        && routines.contains { $0.title == "Caminar" && $0.done && $0.streak == 2 } && routines.contains { $0.title == "Leer" && !$0.done })
    let column = fixture.organizer.screen.column
    try check("Column lists the origin's tasks with overdue in Hoy · «Atrasadas»", column.items.count == 5
        && (column.listing.sections.first?.title ?? "").hasPrefix("Atrasadas") && column.listing.sections.first?.items.map(\.title) == ["Revisar presupuesto"])
    try check("Day capacity counts today's estimates against free time", column.context.capacities[.now]?.committedMinutes == 180 && (column.context.capacities[.now]?.freeMinutes ?? 0) > 0)
    try check("Day capacity: unplaced is what the open tasks need outside their future blocks", {
        let now = fixture.at(12), key = RoutineDays.key(now, fixture.organizer.calendar)
        func due(_ id: String, _ minutes: Int, _ date: String = key) -> TaskItem {
            TaskItem(id: id, origin: .todoist, originID: id, title: id, due: TaskDue(date: date), estimateMinutes: minutes, version: "1")
        }
        let placed = PlannerItem(id: "b", kind: .block, title: "a", start: fixture.at(13), end: fixture.at(14), taskID: "a")
        let capacity = OrganizerCapacity(items: [placed], tasks: [due("a", 90), due("b", 120), due("c", 30, "2000-01-01")],
                                         now: now, calendar: fixture.organizer.calendar)
        return capacity.committed == 240 && capacity.unplaced == 30 + 120 + 30
    }())
    try check("Deadline flags: open tasks with a Todoist deadline in the visible days, amber only when at risk; `due` alone gives none", {
        let calendar = fixture.organizer.calendar, now = fixture.at(12), today = calendar.startOfDay(for: now)
        func key(_ days: Int) -> String { RoutineDays.key(calendar.date(byAdding: .day, value: days, to: today)!, calendar) }
        func task(_ id: String, deadline: String?, due: String? = nil, minutes: Int? = nil, done: Bool = false) -> TaskItem {
            var item = TaskItem(id: id, origin: .todoist, originID: id, title: id, due: due.map { TaskDue(date: $0) }, estimateMinutes: minutes,
                                completed: done, version: "1")
            item.deadline = deadline; return item
        }
        let tasks = [task("hoy", deadline: key(0), due: key(0), minutes: 24 * 60), task("pasado", deadline: key(2)), task("hecha", deadline: key(1), done: true),
                     task("sin", deadline: nil, due: key(1)), task("fuera", deadline: key(3))]
        let capacity = OrganizerCapacity(items: [], tasks: tasks, now: now, calendar: calendar)
        let range = DateInterval(start: today, end: calendar.date(byAdding: .day, value: 3, to: today)!)
        let flags = OrganizerPlan.deadlines(tasks, range: range, atRisk: Set(capacity.risk.map(\.id)), calendar: calendar)
        return capacity.risk.map(\.id) == ["hoy"] && flags.map(\.title) == ["hoy", "pasado"] && flags.map(\.atRisk) == [true, false]
            && flags.map(\.day) == [today, calendar.date(byAdding: .day, value: 2, to: today)!] && flags.allSatisfy { $0.source == "Todoist" }
    }())
    let detail = fixture.organizer.screen.detail
    try check("No notice while everything is current; the detail lists each origin and Notion off", fixture.organizer.screen.barNotice == nil
        && fixture.organizer.screen.notice.isHidden
        && detail.contains("Todoist: al día") && detail.contains("Notion: sin configurar") && detail.contains("Google Calendar:"))
    fixture.organizer.mode = .week; fixture.organizer.render()
    let review = fixture.organizer.screen.planner.state.review
    try check("Semana · Repaso uses blocks, the session ledger and usage totals", review.map {
        $0.week.deepPlanned == 180 && $0.week.deepReal == 65 && $0.week.iPhone == 10 && $0.week.routinesDone >= 1
            && $0.week.projects.first?.name == "Universidad"
    } ?? false)
    fixture.organizer.mode = .threeDays; fixture.organizer.render()
    try check("The bar names the visible range and «3 días» is the default view", fixture.organizer.screen.segments.mode == .threeDays
        && fixture.organizer.screen.title.text == fixture.organizer.screen.planner.rangeTitle && !fixture.organizer.screen.planner.showsToolbar)

    for (name, size) in [("normal", NSSize(width: 1440, height: 900)), ("compact", NSSize(width: 960, height: 600))] {
        let url = root.appendingPathComponent("organizer-\(name).png")
        try fixture.render(size, to: url)
        let screen = fixture.organizer.screen
        let bar = [screen.today, screen.previous, screen.next, screen.theme, screen.settings] as [NSView]
        try check("Organizer \(name) lays out the 52 px bar, the 320 px column card and the planner card (its title and view switch on top) inside the window",
            screen.column.frame.width == 320 && screen.column.frame.maxX <= screen.planner.frame.minX && screen.planner.frame.maxX <= screen.bounds.width
            && bar.allSatisfy { !$0.isHidden && $0.frame.minY >= 0 && $0.frame.maxY <= 52 && $0.frame.maxX <= screen.bounds.width }
            && [screen.title, screen.segments].allSatisfy { !$0.isHidden && screen.planner.frame.contains($0.frame) && $0.frame.maxY <= screen.planner.frame.minY + OrganizerScreen.cardHeader }
            && screen.title.frame.maxX <= screen.segments.frame.minX && screen.column.frame.minY == OrganizerScreen.barHeight && screen.planner.layer?.cornerRadius == OrganizerScreen.cardRadius
            && FileManager.default.fileExists(atPath: url.path))
    }
    // Theme (TemaTransicion): the button switches and fixes the theme; the right-click menu can follow the system again.
    let screen = fixture.organizer.screen
    guard let shell = fixture.app.shell else { throw NSError(domain: "Organizer fixture has a shell", code: 1) }
    shell.chooseAppearance(.light)
    try check("Light theme: the window is aqua, the button shows the sun", !screen.dark && screen.theme.morph == 0
        && shell.view.appearance?.name == .aqua && screen.theme.accessibilityLabel() == "Tema claro · pulsa para oscuro")
    screen.theme.handler()
    try check("The theme button switches to dark and fixes it (stops following the system)", shell.appearance == .dark && screen.dark
        && shell.view.appearance?.name == .darkAqua && fixture.window.window.appearance?.name == .darkAqua && screen.theme.morph == 1)
    let menu = screen.themeMenu()
    try check("Right click: «Seguir al sistema» / separator / «Claro» / «Oscuro», the fixed choice ticked",
        menu.items.map(\.title) == ["Seguir al sistema", "", "Claro", "Oscuro"] && menu.items[1].isSeparatorItem
        && menu.items[3].state == .on && menu.items[0].state == .off)
    _ = menu.items[0].target?.perform(menu.items[0].action, with: menu.items[0])
    try check("«Seguir al sistema» persists and the window follows the system again", shell.appearance == .system && shell.view.appearance == nil
        && screen.dark == shell.systemDark)
    fixture.organizer.appearanceChanged(!screen.dark)
    try check("A system change while following it updates the icon (a crossfade only in a visible window)", screen.theme.morph == (screen.dark ? 1 : 0))
    shell.chooseAppearance(.light)
    try check("Organizer fixture stays hidden", !fixture.window.window.isVisible && !NSApp.isActive)
}
