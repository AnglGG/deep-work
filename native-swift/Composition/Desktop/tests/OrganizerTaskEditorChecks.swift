import AppKit
@testable import DesktopComposition
import TasksDomain
@testable import TasksUI

/// The composed organizer carries the task column that shipped with motion-premium: a click opens the task's card,
/// and the inline editor (title, project, flag, «Guardar»; Editores relajados, 21/12/2026) saves on leaving. Guards the integration that
/// installed the old editor («↵ guarda en … · esc cancela»), which trapped focus and hid the tasks.
@MainActor func organizerTaskEditorChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Task editor fixture starts", try fixture.start())
    let organizer = fixture.organizer, column = organizer.screen.column
    func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    func row(_ originID: String) -> TaskRowView? { column.rows[fixture.taskID(originID)] }
    func click(_ view: NSView) {
        let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: view.window?.windowNumber ?? 0,
                                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            type == .leftMouseDown ? view.mouseDown(with: event) : view.mouseUp(with: event)
        }
    }
    func type(_ field: NSTextField, _ text: String) {
        if let editor = field.currentEditor() as? NSTextView { editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length)) }
        else { field.stringValue = text }
    }
    settle()
    guard let window = column.window, let practice = row("t1"), let other = row("t2") else {
        try check("The organizer shows the tasks in a window", false); return
    }

    click(practice); settle()
    try check("A click on a task opens its card beside the column", column.detailID == practice.item.id
              && column.detail?.superview != nil && column.detail.map { $0.frame.minX >= column.frame.maxX } == true)
    column.closeDetail(); settle()

    practice.beginEditing()
    try check("The editor has the project, the date, the flag and «Guardar», inside the row", practice.editor.map { e in
        e.date.title == "Hoy" && e.controls.allSatisfy { !$0.isHidden && $0.superview === practice && practice.bounds.contains($0.frame) } } == true)
    type(practice.editor!.title, "Otro título"); practice.endEditing(); settle()
    try check("Esc closes it without writing", practice.editor == nil && fixture.source.items["t1"]?.title == "Práctica 4 de Danza")

    practice.beginEditing(); type(practice.editor!.title, "Práctica 4 de Danza · entrega")
    window.makeFirstResponder(other); settle()
    try check("Leaving the editor saves it to the task's origin and leaves focus on the other task",
              practice.editor == nil && window.firstResponder === other
              && spin { fixture.source.items["t1"]?.title == "Práctica 4 de Danza · entrega" })

    let priority = other.item.priority == 2 ? 3 : 2
    other.beginEditing(); other.editor!.choosePriority(priority); _ = other.editor!.save.accessibilityPerformPress()
    try check("The flag writes the priority through the organizer", spin { fixture.source.items["t2"]?.priority == priority })
    try check("The length a task has in its origin is still read, and no edit here touches it",
              fixture.source.items["t1"]?.estimateMinutes == 120 && fixture.source.items["t2"]?.estimateMinutes == 30
              && organizer.tasks.item(id: fixture.taskID("t1"))?.estimateMinutes == 120)
}

/// Both deadline views live together: Todoist `deadline` flags under the day titles and the «entrega» marks of PR #7,
/// and a task that has both shows only its flag (never the same deadline twice in the calendar).
@MainActor func organizerDeadlineFlagChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let now = Date(timeIntervalSince1970: Clock().now / 1000), key = OrganizerFixture.day(now)
    var both = TaskItem(origin: .todoist, originID: "e1", title: "Entrega P3", labels: ["Entrega"], due: TaskDue(date: key, time: "23:00"),
                        estimateMinutes: 30, version: "v1")
    both.deadline = key
    let fixture = try OrganizerFixture(root, tasks: [
        both,
        TaskItem(origin: .todoist, originID: "e2", title: "Memoria", labels: ["Entrega"], due: TaskDue(date: key, time: "23:30"), estimateMinutes: 30, version: "v1"),
    ])
    try check("Deadline flags fixture starts", try fixture.start())
    let organizer = fixture.organizer, planner = organizer.screen.planner
    organizer.render()
    let e1 = fixture.taskID("e1"), e2 = fixture.taskID("e2")
    try check("A Todoist deadline shows as a flag under its day", planner.state.deadlineFlags.map(\.id) == [e1])
    try check("An «entrega» without a Todoist deadline keeps its mark; the flagged one is not marked again",
              planner.state.deadlines.map(\.id) == [e2])
}
