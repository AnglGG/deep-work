import AppKit
import TasksDomain
@testable import TasksUI

/// Proyectos: the filter like T3 Code's (click: only that one; ⌘-click: add or remove; ✕ or «Todos»: all),
/// «Agrupar por proyecto», the hidden note and the project logo starting each row's meta.
func projectChecks(_ checks: Checks) throws {
    let list = ["Budgy", "CutMax", "Personal", "Universidad"].map { TaskProject(name: $0) }
    let of = ["invoice": "CutMax", "mail": "CutMax", "practice": "Universidad", "essay": "Universidad", "slides": "Universidad",
              "meeting": "Budgy", "roadmap": "Budgy", "quote": "Budgy", "gestor": "Personal", "gym": "Personal", "gift": "Personal", "rust": "Personal"]
    try checks.check("Filter rule: a click keeps only that project, again shows all; ⌘-click adds and removes",
        TaskProjects.toggled([], "Budgy", adding: false) == ["Budgy"] && TaskProjects.toggled(["Budgy"], "Budgy", adding: false) == []
        && TaskProjects.toggled(["Budgy", "CutMax"], "Universidad", adding: false) == ["Universidad"]
        && TaskProjects.toggled(["Budgy"], "Universidad", adding: true) == ["Budgy", "Universidad"]
        && TaskProjects.toggled(["Budgy", "Universidad"], "Budgy", adding: true) == ["Universidad"])
    try checks.check("Filter label: «Todos los proyectos», one name, «A y B», «A, B y N más» in the list's order",
        TaskProjects(list: list).label == "Todos los proyectos" && TaskProjects(list: list, filter: ["Budgy"]).label == "Budgy"
        && TaskProjects(list: list, filter: ["Universidad", "Budgy"]).label == "Budgy y Universidad"
        && TaskProjects(list: list, filter: ["Universidad", "Budgy", "CutMax", "Personal"]).label == "Budgy, CutMax y 2 más")

    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 900), today: today, calendar: calendar)
    let window = host(column)
    column.update(items: dayItems(), today: today, states: dayStates)
    try checks.check("Without a project list the column keeps its v1 header and the origin's dot", column.filterButton.isHidden
        && column.tabButtons[.now]!.frame.minY == TaskColumnView.padding + 2 && column.rows["essay"]?.project == nil)
    var filters: [Set<String>] = [], grouped: [Bool] = [], edits = 0
    column.onFilterProjects = { filters.append($0) }; column.onGroupByProject = { grouped.append($0) }; column.onEditProjects = { edits += 1 }
    column.projects = TaskProjects(list: list, of: of)
    column.layoutSubtreeIfNeeded()
    let total = column.listing.sections.flatMap(\.items).count
    try checks.check("With projects: the 32 px filter at 12, tabs after a 12 px gap, «N tareas» of the tab",
        !column.filterButton.isHidden && column.filterButton.frame == NSRect(x: 8, y: 12, width: 303, height: 32)
        && column.tabButtons[.now]!.frame.minY == 12 + 32 + 12 + 2 && column.filterButton.count == total && column.filterButton.countText == "\(total) tareas")
    let essay = column.rows["essay"]!
    try checks.check("A row's meta starts with its project, then the origin («Universidad · Todoist · 9:30»), logo indent 20",
        essay.meta == ["Universidad", "Todoist", "9:30"] && essay.project?.name == "Universidad" && essay.metaIndent == 20)
    try checks.check("A row without a project keeps origin · list and a grey dot", column.rows["later"].map { $0.project == nil && $0.projectsShown } ?? true)

    column.toggleMenu()
    try checks.check("The menu opens under the filter (12, 48), 296 wide, with every project's count of the tab",
        column.projectMenu?.frame.origin == NSPoint(x: 12, y: 48) && column.projectMenu?.frame.width == 296 && column.filterButton.open
        && column.projectMenu?.total == total && column.projectMenu?.counts["Universidad"] == 2 && column.projectMenu?.counts["Budgy"] == 2)
    column.choose(.project("Budgy"), adding: false)
    try checks.check("Clicking Budgy keeps only Budgy and closes the menu", filters.last == ["Budgy"] && column.projectMenu == nil
        && Set(column.listing.sections.flatMap(\.items).map(\.id)) == ["meeting", "roadmap"] && column.filterButton.count == 2)
    try checks.check("The hidden note counts the others and «Ver todos» shows", column.hiddenCount == total - 2 && !column.showAll.isHidden
        && column.document.hiddenNote?.0 == "\(total - 2) tareas de otros proyectos ocultas")
    column.toggleMenu(); column.choose(.project("Universidad"), adding: true)
    try checks.check("⌘-click adds Universidad and the menu stays open", filters.last == ["Budgy", "Universidad"] && column.projectMenu != nil
        && column.filterButton.projects.label == "Budgy y Universidad")
    column.choose(.project("Budgy"), adding: true)
    try checks.check("⌘-click again removes Budgy", filters.last == ["Universidad"] && column.projectMenu?.projects.filter == ["Universidad"])
    column.closeMenu()
    column.select(.later)
    try checks.check("The filter applies to Todavía no too", column.listing.sections.flatMap(\.items).map(\.id) == ["slides"])
    column.select(.inbox)
    try checks.check("…and to the Bandeja (count and rows)", column.listing.sections.flatMap(\.items).isEmpty
        && column.tabButtons[.inbox]!.title == "Bandeja")
    column.select(.now)
    column.showAll.handler()
    try checks.check("«Ver todos» shows every project again", filters.last == [] && column.projects.filter.isEmpty && column.showAll.isHidden
        && column.document.hiddenNote == nil)
    column.toggleMenu(); column.choose(.group, adding: false)
    let titles = column.listing.sections.map { $0.title ?? "" }
    try checks.check("«Agrupar por proyecto» regroups the tab in the list's order, «Sin proyecto» last",
        grouped == [true] && titles.first == "Budgy · 2" && titles.contains("Universidad · 2") && column.listing.sections.first?.project?.name == "Budgy"
        && (titles.firstIndex(of: "CutMax · 2") ?? 9) < (titles.firstIndex(of: "Universidad · 2") ?? 0))
    column.update(items: dayItems(), today: today, states: dayStates,
                  context: TaskColumnContext(today: TaskToday(order: ["gym", "essay", "invoice"], missing: [], estimates: [:])))
    let hoy = column.listing.sections.prefix(3)
    try checks.check("Grouped by project, Gestor's «Hoy» stays first, split by priority, and only the rest is regrouped",
        hoy.map(\.title) == ["Hoy · P1", "Hoy · P2", "Hoy · Sin prioridad"] && hoy.flatMap(\.items).map(\.id) == ["essay", "invoice", "gym"]
        && column.listing.sections.dropFirst(3).first?.title == "Budgy · 2"
        && !column.listing.sections.dropFirst(3).flatMap(\.items).contains { ["gym", "essay", "invoice"].contains($0.id) })
    column.update(items: dayItems(), today: today, states: dayStates)
    column.toggleMenu(); column.choose(.settings, adding: false)
    try checks.check("«Editar proyectos en Ajustes…» asks the composition and closes", edits == 1 && column.projectMenu == nil)
    column.projects.filter = ["CutMax"]
    column.filterButton.onClear()
    try checks.check("The ✕ clears the filter", filters.last == [] && column.projects.filter.isEmpty)
    try checks.check("A filtered day's load reads «3 h 20 de Budgy y Universidad»",
        TaskText.load(TaskCapacity(committedMinutes: 200, freeMinutes: 60, scope: "Budgy y Universidad")).left == "3 h 20 de Budgy y Universidad")
    window.close()
}
