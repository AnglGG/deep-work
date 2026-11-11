import AppKit
@testable import DesktopComposition
import CalendarDomain
import TasksDomain
@testable import PlannerUI
@testable import AppShell

/// «Tareas hechas» of a block: kept in the Google description, optionally completed in their origin, one «Deshacer».
@MainActor func organizerDoneTaskChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Done-tasks fixture starts", try fixture.start())
    let organizer = fixture.organizer, planner = organizer.screen.planner, shell = fixture.app.shell!, service = fixture.service
    var block = fixture.event("Sistema de ideación", fixture.at(9), fixture.at(11)); block.notes = "Capítulo 3"
    service.events.append(block); organizer.render()
    let t1 = fixture.taskID("t1"), t2 = fixture.taskID("t2"), t3 = fixture.taskID("t3")
    func notes() -> String { service.events.first { $0.eventID == block.eventID }?.notes ?? "" }
    func completed(_ originID: String) -> Bool { fixture.source.items[originID]?.completed == true }

    planner.onAddTasks(block.eventID)
    let picker = planner.taskPicker
    try check("«+ Añadir» lists the open tasks by day, overdue first, undated last",
        picker.map { $0.choices.map(\.id).prefix(2) == [t2, t3] && $0.choices.last?.id == fixture.taskID("t5") && $0.choices.count == 5 } ?? false)
    picker?.onAdd([PlannerTaskPick(id: t1, complete: true), PlannerTaskPick(id: t2, complete: false)])
    try check("The tasks go under «Tareas hechas:» in the Google description, after what was there",
        notes() == "Capítulo 3\n\nTareas hechas:\n• Práctica 4 de Redes — deepwork-task:\(t1)\n• Revisar presupuesto — deepwork-task:\(t2)")
    try check("Only the tasks marked «Hecha» are completed in their origin", spin { completed("t1") } && !completed("t2"))
    let detail = organizer.blockDetail(block.eventID)
    try check("The card lists them and keeps the description clean", detail.map {
        $0.doneTasks.map(\.id) == [t1, t2] && $0.doneTasks[0].subtitle.contains("Todoist") && $0.notes == "Capítulo 3"
    } ?? false)
    shell.undoNotice()
    try check("«Deshacer» restores the description and reopens the task", notes() == "Capítulo 3"
        && spin { !completed("t1") && organizer.tasks.item(id: t1)?.completed == false })

    // «Deshacer» before the origin answers: the description goes back at once and the completion is reverted when it lands.
    // Not yet sent when undone, the completion is cancelled; already sent, it is reopened. Either way t1 ends open.
    let earlier = organizer.tasks.units.filter { $0.title == "Tareas hechas" }.count
    func settled() -> Bool {
        let units = organizer.tasks.units.filter { $0.title == "Tareas hechas" }
        return units.count == earlier + 1 && units.last!.writes.allSatisfy { $0.state == .cancelled || $0.undo == .undone }
    }
    planner.onAddTasks(block.eventID)
    planner.taskPicker?.onAdd([PlannerTaskPick(id: t1, complete: true)])
    shell.undoNotice()
    try check("«Deshacer» before the origin answers still leaves the task open once the origin answers",
        notes() == "Capítulo 3" && spin { settled() } && !completed("t1"))

    planner.onAddTasks(block.eventID)
    planner.taskPicker?.onAdd([PlannerTaskPick(id: t3, complete: false)])
    planner.onAddTasks(block.eventID)
    try check("A task already in the block is not offered again", planner.taskPicker.map { !$0.choices.contains { $0.id == t3 } } ?? false)
    planner.closeTaskPicker()
    try check("The heading is written once", DesktopOrganizer.notes(notes(), adding: [.init(id: "x", title: "Otra")])
        .components(separatedBy: "Tareas hechas:").count == 2)
    let foreign = fixture.event("Comité", fixture.at(12), fixture.at(13), foreign: true)
    service.events.append(foreign); organizer.render()
    planner.onAddTasks(foreign.eventID)
    try check("Someone else's event offers no task picker", planner.taskPicker == nil)
}
