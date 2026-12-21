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
    func level(_ id: String) -> Int { organizer.tasks.item(id: id).map { (1...3).contains($0.priority) ? $0.priority : 4 } ?? 4 }
    try check("«+ Añadir» lists the open tasks in the bandeja's order: by priority first, undated last within each",
        picker.map { choices in
            let levels = choices.choices.map { level($0.id) }
            return choices.choices.count == 5 && levels == levels.sorted()
        } ?? false)
    picker?.onAdd([PlannerTaskPick(id: t1, complete: true), PlannerTaskPick(id: t2, complete: false)])
    try check("The tasks join the block's checklist and nothing is written into the Google description",
        organizer.state.blockTasks[block.eventID]?.map(\.taskID) == [t1, t2] && notes() == "Capítulo 3")
    try check("Only the tasks marked «Hecha» are completed in their origin (and done in the block)", spin { completed("t1") } && !completed("t2")
        && organizer.state.blockTasks[block.eventID]?.map(\.outcome) == ["complete", nil])
    let detail = organizer.blockDetail(block.eventID)
    try check("The card lists them in its one list and keeps the description clean", detail.map {
        $0.blockTasks.map(\.id) == [t1, t2] && $0.notes == "Capítulo 3"
    } ?? false)
    // One gesture, one «Deshacer»: the tasks leave the block and the «Hecha» is reopened.
    _ = spin { shell.view.undoButton.title == "Deshacer" && shell.view.notice.stringValue.contains("añadidas al bloque") }
    shell.undoNotice()
    try check("«Deshacer» takes both out of the block and reopens the one marked «Hecha»",
        spin { !completed("t1") } && organizer.state.blockTasks[block.eventID] == nil)
    organizer.state.blockTasks[block.eventID] = nil; organizer.saveState(); organizer.render()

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
    organizer.complete(t2); _ = spin { completed("t2") && organizer.tasks.item(id: t2)?.completed == true }
    organizer.setOutcome(block: old.eventID, task: t2, .missed)
    let reopened = spin { !completed("t2") }, left = service.events.first { $0.eventID == old.eventID }?.notes ?? "nil"
    try check("Unchecking an old «Tareas hechas» row reopens the task and takes its line out (reopened \(reopened), notes \(left.debugDescription), shell \(shell.view.notice.stringValue))",
        reopened && left == "Notas")
    let foreign = fixture.event("Comité", fixture.at(12), fixture.at(13), foreign: true)
    service.events.append(foreign); organizer.render()
    planner.onAddTasks(foreign.eventID)
    try check("Someone else's event offers no task picker", planner.taskPicker == nil)
}
