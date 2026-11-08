import AppKit
import TasksDomain
@testable import TasksUI

/// Column renders (light/dark × normal 360 px / narrow 280 px) and the compact ⌘K rows, written to the run directory.
func visualChecks(_ root: URL, _ checks: Checks) throws {
    for dark in [false, true] {
        for width in [360, 280] {
            let name = "\(dark ? "dark" : "light")-\(width)"
            let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: width, height: 760), today: today, calendar: calendar, dark: dark)
            column.update(items: dayItems(), today: today, states: dayStates, capacity: TaskCapacity(committedMinutes: 330, freeMinutes: 240))
            let window = host(column, dark: dark)
            column.rows["essay"]!.subtasksButton!.performClick(nil)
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

            column.update(items: dayItems(), today: today, states: dayStates, aiMode: true, capacity: column.capacity)
            try snapshot(column, root.appendingPathComponent("tasks-\(name)-today-ai.png"))
            column.update(items: dayItems(), today: today, states: [:], capacity: column.capacity)
            column.select(.tomorrow); try snapshot(column, root.appendingPathComponent("tasks-\(name)-tomorrow.png"))
            column.select(.inbox); try snapshot(column, root.appendingPathComponent("tasks-\(name)-inbox.png"))
            column.update(items: [], today: today)
            try snapshot(column, root.appendingPathComponent("tasks-\(name)-inbox-empty.png"))
            try checks.check("\(name): hidden fixture", !window.isVisible && !NSApp.isActive)
        }
        let name = dark ? "dark" : "light"
        let items = Dictionary(uniqueKeysWithValues: dayItems().map { ($0.id, $0) })
        for width in [520, 300] {
            let stack = CompactStack(frame: NSRect(x: 0, y: 0, width: width, height: 6 * 32 + 8), dark: dark)
            for (index, id) in ["essay", "practice", "meeting", "gym", "mail", "rust"].enumerated() {
                let row = TaskRowView(item: items[id]!, today: today, calendar: calendar, compact: true, aiMode: index == 5, dark: dark)
                row.frame = NSRect(x: 4, y: 4 + CGFloat(index) * 32, width: CGFloat(width) - 8, height: row.preferredHeight)
                stack.addSubview(row)
            }
            let window = host(stack, dark: dark)
            try snapshot(stack, root.appendingPathComponent("tasks-\(name)-compact-\(width).png"))
            try checks.check("\(name)-\(width): compact rows are 32 px with a 24 px checkbox",
                             stack.subviews.compactMap { $0 as? TaskRowView }.allSatisfy { $0.frame.height == 32 && ($0.checkbox.map { $0.frame.height >= 24 } ?? $0.aiMode) })
            _ = window
        }
    }
}

final class CompactStack: NSView {
    let style: TaskStyle
    init(frame: NSRect, dark: Bool) { style = TaskStyle(dark: dark); super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { style.background.setFill(); bounds.fill() }
}
