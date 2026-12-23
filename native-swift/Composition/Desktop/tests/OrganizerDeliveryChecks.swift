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
    press("c"); spin(timeout: 10) { organizer.completing.isEmpty }
    try check("Without Todoist it stays marked and says it is pending, not the old refusal", ticked("c") && row("c")?.toolTip?.contains("Pendiente") == true && !deleted())
    try organizer.liveUndo?.action(); spin(timeout: 10) { !ticked("c") }
    try check("Taken back before it left: open, with nothing to say", !ticked("c") && row("c")?.toolTip == "Entrega c")
    press("c"); spin(timeout: 10) { organizer.completing.isEmpty }
    // It is answered the day after.
    fixture.clock.now += 86_400_000
    source.offline = []; source.rejected = ["c"]
    var over = false; Task { await organizer.refresh(); over = true }; spin(timeout: 20) { over && !ticked("c") }
    try check("Refused when the connection came back: open, and it says why", !ticked("c") && row("c")?.toolTip?.contains("\n") == true && row("c")?.toolTip?.contains("Pendiente") == false && source.items["c"]?.completed == false)

    // The same task done from the list or the notch: one write, and its circle here shows it too.
    source.rejected = []
    let before = source.writes.count
    organizer.completeOnce(fixture.taskID("c")); let shown = ticked("c"); press("c")
    spin(timeout: 10) { row("c") == nil }
    try check("Asked for from another place: marked here too, and sent once", shown && source.items["c"]?.completed == true && source.writes.dropFirst(before).filter { $0.change == .complete }.count == 1)
}
