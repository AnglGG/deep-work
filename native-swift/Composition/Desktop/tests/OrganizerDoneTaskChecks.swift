import AppKit
@testable import DesktopComposition
import CalendarDomain
import TasksDomain
@testable import PlannerUI
@testable import AppShell

/// The block card's «+ Añadir tarea»: the tasks picked join the block's checklist (local, nothing written to Google),
/// those marked «Hecha» are completed in their origin, one «Deshacer». An older «Tareas hechas» line in the event's
/// description shows as a done row; unchecking it reopens the task and takes the line out.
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
    try check("The tasks join the block's checklist and nothing is written into the Google description",
        organizer.state.blockTasks[block.eventID]?.map(\.taskID) == [t1, t2] && notes() == "Capítulo 3")
    try check("Only the tasks marked «Hecha» are completed in their origin (and done in the block)", spin { completed("t1") } && !completed("t2")
        && organizer.state.blockTasks[block.eventID]?.map(\.outcome) == ["complete", nil])
    let detail = organizer.blockDetail(block.eventID)
    try check("The card lists them in its one list and keeps the description clean", detail.map {
        $0.blockTasks.map(\.id) == [t1, t2] && $0.notes == "Capítulo 3"
    } ?? false)
    shell.undoNotice()
    try check("«Deshacer» takes them out of the block and reopens the task", organizer.state.blockTasks[block.eventID] == nil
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
        organizer.state.blockTasks[block.eventID] == nil && spin { settled() } && !completed("t1"))

    planner.onAddTasks(block.eventID)
    planner.taskPicker?.onAdd([PlannerTaskPick(id: t3, complete: false)])
    planner.onAddTasks(block.eventID)
    try check("A task already in the block is not offered again", planner.taskPicker.map { !$0.choices.contains { $0.id == t3 } } ?? false)
    planner.closeTaskPicker()
    try check("The heading is written once", DesktopOrganizer.notes(notes(), adding: [.init(id: "x", title: "Otra")])
        .components(separatedBy: "Tareas hechas:").count == 2)
    // An older block with a «Tareas hechas» line: unchecking it reopens the task and the line leaves the description.
    var old = fixture.event("Antiguo", fixture.at(15), fixture.at(16))
    old.notes = DesktopOrganizer.notes("Notas", adding: [.init(id: t2, title: "Revisar presupuesto")])
    service.events.append(old); organizer.render()
    organizer.complete(t2); _ = spin { completed("t2") }
    organizer.setOutcome(block: old.eventID, task: t2, .missed)
    let reopened = spin { !completed("t2") }, left = service.events.first { $0.eventID == old.eventID }?.notes ?? "nil"
    try check("Unchecking an old «Tareas hechas» row reopens the task and takes its line out (reopened \(reopened), notes \(left.debugDescription), shell \(shell.view.notice.stringValue))",
        reopened && left == "Notas")
    let foreign = fixture.event("Comité", fixture.at(12), fixture.at(13), foreign: true)
    service.events.append(foreign); organizer.render()
    planner.onAddTasks(foreign.eventID)
    try check("Someone else's event offers no task picker", planner.taskPicker == nil)
}
