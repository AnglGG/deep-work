import AppKit
@testable import DesktopComposition
import TasksDomain
@testable import TasksUI

/// A delivery of «Que no se te olvide» marked done on the Mac: its circle against Todoist, that answers, refuses or is not there.
@MainActor func organizerDeliveryChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let day = TaskDue(date: OrganizerFixture.day(Date(timeIntervalSince1970: Clock().now / 1000), 2))
    let fixture = try OrganizerFixture(root, tasks: ["a", "b", "c"].map { TaskItem(origin: .todoist, originID: $0, title: "Entrega " + $0, labels: ["entrega"], due: day, version: "v1") })
    try check("Deliveries fixture starts", try fixture.start())
    let organizer = fixture.organizer, column = organizer.screen.column, source = fixture.source
    func row(_ id: String) -> TaskMemoRow? { column.memoRows.first { $0.memo.id == fixture.taskID(id) } }
    func ticked(_ id: String) -> Bool { row(id)?.checkbox?.accessibilityValue() as? Int == 1 }
    func press(_ id: String) { row(id)?.checkbox?.performClick(nil) }
    func deleted() -> Bool { source.writes.contains { $0.change == .delete } }

    press("a"); organizer.render()
    let first = ticked("a")
    press("b"); organizer.render()
    try check("Two in a row: both stay marked while Todoist answers", first && ticked("a") && ticked("b"))
    spin(timeout: 10) { row("a") == nil && row("b") == nil }
    try check("…and leave when it has them done, never deleted", source.items["a"]?.completed == true && source.items["b"]?.completed == true && row("c") != nil && !deleted())

    source.rejected = ["c"]
    for time in ["", ", and the same again"] {
        press("c"); let marked = ticked("c")
        spin(timeout: 10) { !ticked("c") }
        try check("Refused\(time): open, with its reason, and it can be asked once more", marked && !ticked("c") && row("c")?.toolTip?.contains("\n") == true && source.items["c"]?.completed == false)
    }
    source.rejected = []; source.offline = ["c"]
    press("c"); spin(timeout: 10) { organizer.memoCompleting.isEmpty }
    try check("Without Todoist it stays marked and says it is pending", ticked("c") && row("c")?.toolTip?.contains("Pendiente") == true && !deleted())
}
