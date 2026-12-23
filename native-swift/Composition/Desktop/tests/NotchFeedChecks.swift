import AppKit
import TasksDomain
import TasksUI
import AppShell
@testable import DesktopComposition

/// The notch's «Tareas» tab fed by composition: the column's order. Pure, no app.
func notchFeedChecks(_ check: (String, Bool) throws -> Void) throws {
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
    let now = ISO8601DateFormatter().date(from: "2026-11-16T10:00:00Z")!
    let items = [
        TaskItem(id: "late", origin: .todoist, originID: "1", title: "Atrasada", project: "Bazar", due: TaskDue(date: "2026-11-14"), version: "v"),
        TaskItem(id: "timed", origin: .todoist, originID: "2", title: "Con hora", due: TaskDue(date: "2026-11-16", time: "09:00"), estimateMinutes: 45, version: "v"),
        TaskItem(id: "open", origin: .todoist, originID: "3", title: "Sin hora", project: "Deep Work", due: TaskDue(date: "2026-11-16"), version: "v"),
        TaskItem(id: "done", origin: .todoist, originID: "4", title: "Hecha", due: TaskDue(date: "2026-11-16"), completed: true, version: "v"),
        TaskItem(id: "child", origin: .todoist, originID: "5", title: "Subtarea", due: TaskDue(date: "2026-11-16"), parentID: "open", version: "v"),
        TaskItem(id: "later", origin: .todoist, originID: "6", title: "Mañana", due: TaskDue(date: "2026-11-17"), version: "v")]
    // Projects configured in Ajustes (the catalog's): «Proyecto · Origen».
    let listed = OrganizerNotch.tasks(items, now: now, calendar: calendar, project: { $0.project.isEmpty ? nil : $0.project },
                                      configured: { $0.project.isEmpty ? nil : $0.project })
    try check("Notch tasks: the column's order (overdue, then by time), then done; subtasks and later days out",
              listed.tasks.map(\.id) == ["late", "timed", "open", "done"] && listed.done == 1 && listed.total == 4 && listed.more == 0)
    try check("Notch tasks: detail says project, origin and «atrasada», never an estimate; a project gets a stable tint",
              listed.tasks[0].detail.hasPrefix("Bazar · ") && listed.tasks[0].detail.hasSuffix("atrasada") && listed.tasks[1].detail == "Todoist"
              && listed.tasks[0].tint != nil && listed.tasks[1].tint == nil && OrganizerNotch.tint("Bazar") == OrganizerNotch.tint("Bazar"))
    let extra = (0..<14).map { TaskItem(id: "p\($0)", origin: .todoist, originID: "p\($0)", title: "Objetivo", priority: 1, version: "v") }
    let capped = OrganizerNotch.tasks(items + extra, now: now, calendar: calendar, active: "p13", project: { _ in nil })
    try check("The list's order (dated first, then the undated P1s), the count covers every loaded task and the active one fits",
        capped.tasks.prefix(4).map(\.id) == ["late", "timed", "open", "p0"] && capped.tasks[11].id == "p13" && capped.total == 18 && capped.more == 5)
    let undated = OrganizerNotch.tasks(items + extra, now: now, calendar: calendar, active: "p1",
        context: TaskColumnContext(activeID: "p1"), project: { _ in nil })
    try check("An active undated task leads «En curso» and appears once",
        undated.tasks.first?.id == "p1" && undated.tasks.filter { $0.id == "p1" }.count == 1)
    let few = OrganizerNotch.tasks(items, now: now, calendar: calendar, limit: 1, project: { _ in nil })
    try check("Notch tasks: beyond the limit, the rest is counted as «más»", few.tasks.map(\.id) == ["late", "done"] && few.more == 2)
    let kept = OrganizerNotch.tasks(items, now: now, calendar: calendar, limit: 1, active: "open", project: { _ in nil })
    try check("Notch tasks: the task being worked on keeps a place past the limit", kept.tasks.map(\.id) == ["open", "done"] && kept.more == 2)
}
