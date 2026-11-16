import AppKit
import TasksDomain
@testable import TasksUI

/// «En marcha»: the task in progress and the T3 threads, read-only, with «Abrir en T3» on unseen results.
func agentChecks(_ root: URL, _ checks: Checks) throws {
    let agents = [TaskAgentRow(id: "t-done", title: "Vídeo v3 de Budky", state: .finished, minutes: 6, agentMinutes: 52, project: TaskProject(name: "Budgy")),
                  TaskAgentRow(id: "t-work", title: "Presupuestos compartidos", state: .working, minutes: 18, agentMinutes: 100, project: TaskProject(name: "CutMax"))]
    try checks.check("Agent rows read their state and origin",
                     agents[0].stateText == "Terminó, sin abrir · 6 min" && agents[1].stateText == "Agente trabajando · 18 min"
                     && TaskAgentRow(id: "x", title: "x", state: .failed, minutes: 65, agentMinutes: 0).stateText == "Falló, sin abrir · 1 h 05"
                     && agents[0].origin == "T3 · Budgy" && TaskAgentRow(id: "x", title: "x", state: .working, minutes: 0, agentMinutes: 0).origin == "T3 · Sin proyecto")
    for width in [320, 280] {
        let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: width, height: 760), today: today, calendar: calendar)
        var opened: [String] = []
        column.onOpenAgent = { opened.append($0) }
        column.update(items: dayItems(), today: today, states: dayStates, context: TaskColumnContext(activeID: "meeting", agents: agents))
        _ = host(column, dark: false)
        try snapshot(column, root.appendingPathComponent("tasks-light-\(width)-agents.png"))
        try checks.check("\(width): «En marcha» comes first with the task in progress, then the threads",
                         column.listing.sections.first?.title == "En marcha" && column.listing.sections.first?.items.map(\.id) == ["meeting"]
                         && column.agentRows.map(\.row.id) == ["t-done", "t-work"]
                         && column.rows["meeting"]!.frame.maxY <= column.agentRows[0].frame.minY
                         && column.agentRows[0].frame.maxY <= column.agentRows[1].frame.minY)
        try checks.check("\(width): agent rows fit the column and only unseen results offer «Abrir en T3»",
                         column.agentRows.allSatisfy { $0.frame.minX >= 0 && $0.frame.maxX <= column.bounds.width }
                         && !column.agentRows[0].open.isHidden && column.agentRows[1].open.isHidden
                         && column.agentRows[0].open.frame.maxX <= column.agentRows[0].bounds.width)
        column.agentRows[0].open.performClick(nil)
        _ = column.agentRows[1].accessibilityPerformPress()
        try checks.check("\(width): «Abrir en T3» and a click on the card report the thread", opened == ["t-done", "t-work"])
    }
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 760), today: today, calendar: calendar)
    column.update(items: dayItems(), today: today, context: TaskColumnContext(agents: agents))
    try checks.check("Threads alone open «En marcha» without a task", column.listing.sections.first?.title == "En marcha"
                     && column.listing.sections.first?.items.isEmpty == true && column.agentRows.count == 2)
    column.projects = TaskProjects(filter: ["Budgy"])
    column.update(items: dayItems(), today: today, context: TaskColumnContext(agents: agents))
    try checks.check("The project filter keeps only that project's threads", column.agentRows.map(\.row.id) == ["t-done"])
    column.projects = TaskProjects()
    column.select(.tomorrow)
    try checks.check("«En marcha» lives in Hoy only", column.agentRows.isEmpty && column.listing.sections.first?.title != "En marcha")
    column.select(.today)
    column.update(items: dayItems(), today: today, context: TaskColumnContext())
    try checks.check("Without a task in progress or threads there is no «En marcha»",
                     column.listing.sections.first?.title != "En marcha" && column.agentRows.isEmpty)
}
