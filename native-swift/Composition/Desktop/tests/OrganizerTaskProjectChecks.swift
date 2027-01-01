import AppKit
@testable import DesktopComposition
import TasksDomain
@testable import TasksUI

/// The project of a task, changed from its row: from Todoist to a Notion board and back, with its block still its own.
@MainActor func organizerTaskProjectChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let board = TaskOrigin.notion(workspace: "bazar", database: "db"), fixture = try OrganizerFixture(root)
    let pages = TaskSourceFake(origin: board, key: "notion/bazar", items: [TaskItem(origin: board, originID: "n1", title: "Del tablero", project: "Estudio", version: "v1")])
    try check("Task project fixture starts", try fixture.start())
    let organizer = fixture.organizer
    organizer.services.sources = [fixture.source, pages]
    organizer.tasks.replace(TaskSyncEngine(store: organizer.tasks.store, sources: organizer.services.sources, now: organizer.now, calendar: organizer.calendar, sleep: shortPause))
    organizer.catalog.settings = ProjectSettings(list: ["Personal", "Estudio", "Tienda"].map { ProjectSettings.Project(name: $0) })
    for (id, place) in [("t2", "p-tienda"), ("t3", "p-personal"), ("t4", "p-tienda")] { fixture.source.items[id]?.placeID = place }
    Task { await organizer.tasks.refresh(now: organizer.now()) }
    try check("Both lists are read", spin { organizer.tasks.items.contains { $0.origin == board } && organizer.tasks.items.contains { $0.placeID == "p-tienda" } })
    organizer.render()
    let id = fixture.taskID("t3"), column = organizer.screen.column
    guard let row = column.rows[id] else { try check("Its row is there", false); return }
    organizer.state.blockTasks["bloque"] = [BlockTask(taskID: id, minutes: 0)]

    row.beginEditing()
    try check("The editor offers his projects of both services", row.editor?.projectItems().map(\.title) .filter { ["Personal", "Estudio", "Tienda"].contains($0) } == ["Personal", "Estudio", "Tienda"])
    row.editor?.projectItems().first { $0.title == "Estudio" }?.action(); _ = row.editor?.save.accessibilityPerformPress()
    try check("It shows in its new project at once", organizer.tasks.item(id: id).flatMap(organizer.catalog.project) == "Estudio")
    try check("…and gets to Notion, out of Todoist", spin { pages.items.values.contains { $0.title == "Llamar al gestor" && $0.project == "Estudio" && $0.due?.time == "17:30" } && fixture.source.items["t3"] == nil && organizer.tasks.moving.isEmpty })
    try check("…the same task for its block", organizer.tasks.item(id: id)?.origin == board && organizer.tasks.items.filter { $0.title == "Llamar al gestor" }.count == 1)
    let unit = organizer.tasks.units.last { $0.writes.contains { if case .move = $0.change { true } else { false } } }!
    organizer.undoUnit(unit.id) {}
    try check("«Deshacer» takes it back to Todoist, only there", spin { fixture.source.items.values.contains { $0.title == "Llamar al gestor" && $0.placeID == "p-personal" } && pages.items.count == 1 && organizer.tasks.item(id: id)?.origin == .todoist })

    organizer.edit(id, [.move(to: .todoist, place: "p-tienda")])
    try check("Inside Todoist it only changes project", organizer.tasks.item(id: id).flatMap(organizer.catalog.project) == "Tienda" && spin { fixture.source.items.values.first { $0.title == "Llamar al gestor" }?.placeID == "p-tienda" })
    try check("Said by its name", organizer.moveNotice([.move(to: board, place: "Estudio")]) == "Pasada a Estudio.")
    var daily = organizer.tasks.item(id: id)!; daily.repeats = "every day"
    try check("One that repeats can only change inside its service", organizer.places(for: daily).allSatisfy { $0.origin == .todoist })
}
