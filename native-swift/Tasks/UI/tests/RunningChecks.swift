import AppKit
import TasksDomain
@testable import TasksUI

/// «En marcha»: the task of the session in progress, first on Ahora.
func runningChecks(_ root: URL, _ checks: Checks) throws {
    for width in [320, 280] {
        let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: width, height: 760), today: today, calendar: calendar)
        column.update(items: dayItems(), today: today, states: dayStates, context: TaskColumnContext(activeID: "meeting"))
        _ = host(column, dark: false)
        try snapshot(column, root.appendingPathComponent("tasks-light-\(width)-running.png"))
        try checks.check("\(width): «En marcha» comes first with the task in progress, and only it",
                         column.listing.sections.first?.title == "En marcha" && column.listing.sections.first?.items.map(\.id) == ["meeting"]
                         && column.listing.sections.dropFirst().allSatisfy { !$0.items.contains { $0.id == "meeting" } })
    }
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 760), today: today, calendar: calendar)
    column.update(items: dayItems(), today: today, context: TaskColumnContext(activeID: "meeting"))
    column.select(.later)
    try checks.check("«En marcha» lives in Ahora only", column.listing.sections.first?.title != "En marcha")
    column.select(.now)
    column.update(items: dayItems(), today: today, context: TaskColumnContext())
    try checks.check("Without a task in progress there is no «En marcha»", column.listing.sections.first?.title != "En marcha")
}
