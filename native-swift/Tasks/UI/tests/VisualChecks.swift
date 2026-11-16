import AppKit
import TasksDomain
@testable import TasksUI

/// Column renders (light × the 320 px column and a narrow 280 px) and the compact ⌘K rows, written to the run directory.
func visualChecks(_ root: URL, _ checks: Checks) throws {
    do {
        let dark = false
        for width in [320, 280] {
            let name = "light-\(width)"
            let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: width, height: 760), today: today, calendar: calendar)
            column.update(items: dayItems(), today: today, states: dayStates,
                          context: TaskColumnContext(activeID: "meeting",
                                                     alert: TaskAlert(title: "Tarea en riesgo:", text: "el ensayo se entrega hoy y no tiene hueco.", action: "Replanificar el resto del día"),
                                                     capacities: [.now: TaskCapacity(committedMinutes: 330, freeMinutes: 60)]))
            let window = host(column, dark: dark)
            hover(column.rows["meeting"]!, true)
            window.makeFirstResponder(column.rows["gestor"]!)
            try snapshot(column, root.appendingPathComponent("tasks-\(name)-today.png"))
            let ordered = column.orderedRows
            try checks.check("\(name): rows stay inside the column without overlapping",
                             zip(ordered, ordered.dropFirst()).allSatisfy { $0.frame.maxY <= $1.frame.minY }
                             && ordered.allSatisfy { $0.frame.minX >= 0 && $0.frame.maxX <= column.bounds.width })
            try checks.check("\(name): tabs fit", column.tabButtons.values.allSatisfy { $0.frame.maxX <= column.bounds.width })

            hover(column.rows["meeting"]!, false)
            column.rows["practice"]!.beginEditing()
            try snapshot(column, root.appendingPathComponent("tasks-\(name)-edit.png"))
            type(column.rows["practice"]!.editor!.due, "pronto")
            command(column.rows["practice"]!.editor!.title, #selector(NSResponder.insertNewline(_:)))
            try snapshot(column, root.appendingPathComponent("tasks-\(name)-edit-error.png"))
            command(column.rows["practice"]!.editor!.title, #selector(NSResponder.cancelOperation(_:)))

            column.update(items: dayItems(), today: today, states: dayStates, aiMode: true, context: column.context)
            try snapshot(column, root.appendingPathComponent("tasks-\(name)-today-ai.png"))
            column.update(items: dayItems(), today: today, states: [:], context: column.context)
            column.select(.later); try snapshot(column, root.appendingPathComponent("tasks-\(name)-later.png"))
            column.select(.all); try snapshot(column, root.appendingPathComponent("tasks-\(name)-all.png"))
            column.select(.inbox); try snapshot(column, root.appendingPathComponent("tasks-\(name)-inbox.png"))
            column.update(items: [], today: today)
            try snapshot(column, root.appendingPathComponent("tasks-\(name)-inbox-empty.png"))
            column.select(.now); column.emptyHint = "Conecta Todoist o Notion para ver tus tareas"
            try snapshot(column, root.appendingPathComponent("tasks-\(name)-not-connected.png"))
            column.emptyHint = nil
            try checks.check("\(name): hidden fixture", !window.isVisible && !NSApp.isActive)
        }
        let name = "light"
        let items = Dictionary(uniqueKeysWithValues: dayItems().map { ($0.id, $0) })
        for width in [520, 300] {
            let stack = CompactStack(frame: NSRect(x: 0, y: 0, width: width, height: 6 * 52 + 8))
            for (index, id) in ["essay", "practice", "meeting", "gym", "mail", "rust"].enumerated() {
                let row = TaskRowView(item: items[id]!, today: today, calendar: calendar, compact: true, aiMode: index == 5)
                row.frame = NSRect(x: 4, y: 4 + CGFloat(index) * 52, width: CGFloat(width) - 8, height: row.preferredHeight)
                stack.addSubview(row)
            }
            let window = host(stack, dark: dark)
            try snapshot(stack, root.appendingPathComponent("tasks-\(name)-compact-\(width).png"))
            try checks.check("\(name)-\(width): compact rows have no checkbox and fit their slot",
                             stack.subviews.compactMap { $0 as? TaskRowView }.allSatisfy { $0.checkbox == nil && $0.frame.height <= 52 })
            _ = window
        }
    }
}

final class CompactStack: NSView {
    let style: TaskStyle
    override init(frame: NSRect) { style = TaskStyle(); super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { style.background.setFill(); bounds.fill() }
}
