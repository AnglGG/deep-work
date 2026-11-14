import AppKit
import TasksDomain
@testable import TasksUI

/// Row actions («⋯», right click, keys) and «+ Añadir tarea»: the writes each one sends and what the column shows.
func actionChecks(_ root: URL, _ checks: Checks) throws {
    let items = Dictionary(uniqueKeysWithValues: dayItems().map { ($0.id, $0) })
    func changes(_ action: TaskAction, _ id: String) -> [TaskChange]? { TaskActions.changes(action, items[id]!, today: today, calendar: calendar) }
    func available(_ id: String) -> [TaskAction] { TaskActions.available(items[id]!, today: today, calendar: calendar) }

    try checks.check("A Bandeja task offers every day and bucket, then edit and delete; never «A la bandeja»",
                     available("gift") == [.today, .tomorrow, .pickDay, .someday, .waiting, .priority(1), .priority(2), .priority(3), .edit, .delete])
    try checks.check("A task of today does not offer «Para hoy»; one of tomorrow not «Para mañana»",
                     !available("gestor").contains(.today) && available("gestor").contains(.inbox)
                     && !available("gym").contains(.tomorrow) && available("gym").contains(.today))
    try checks.check("Algún día offers its way back to the Bandeja and to a day, not Algún día again",
                     available("rust") == [.today, .tomorrow, .pickDay, .inbox, .waiting, .priority(1), .priority(2), .priority(3), .edit, .delete])
    try checks.check("A done task can only be edited or deleted", available("mail") == [.edit, .delete])

    try checks.check("«Para hoy» on an overdue task keeps its time and moves the day",
                     changes(.today, "practice") == [.setDue(TaskDue(date: "2026-11-09", time: "17:00"))])
    try checks.check("«Para mañana» from the Bandeja sets tomorrow without a time",
                     changes(.tomorrow, "gift") == [.setDue(TaskDue(date: "2026-11-10"))])
    try checks.check("A day for an Algún día task first takes it out of Algún día",
                     changes(.today, "rust") == [.setLabel(TaskLabels.someday, add: false), .setDue(TaskDue(date: "2026-11-09"))])
    try checks.check("«A la bandeja» clears the date", changes(.inbox, "gym") == [.setDue(nil)])
    try checks.check("«Algún día» on a dated task clears the date, then labels it",
                     changes(.someday, "later") == [.setDue(nil), .setLabel(TaskLabels.someday, add: true)])
    try checks.check("Waiting → Algún día: the old bucket leaves before the new one (one Notion status, last write stays)",
                     changes(.someday, "quote") == [.setLabel(TaskLabels.waiting, add: false), .setLabel(TaskLabels.someday, add: true)])
    try checks.check("«Eliminar» deletes; «Editar» and «Elegir día…» open the editor instead of writing",
                     changes(.delete, "gift") == [.delete] && changes(.edit, "gift") == nil && changes(.pickDay, "gift") == nil)
    try checks.check("Keys: T M D B A W E and ⌫/⌦", TaskActions.action(forKey: "t", keyCode: 17) == .today
                     && TaskActions.action(forKey: "M", keyCode: 46) == .tomorrow && TaskActions.action(forKey: "a", keyCode: 0) == .someday
                     && TaskActions.action(forKey: "", keyCode: 51) == .delete && TaskActions.action(forKey: "", keyCode: 117) == .delete
                     && TaskActions.action(forKey: "x", keyCode: 7) == nil && TaskActions.action(forKey: "1", keyCode: 18) == .priority(1)
                     && TaskActions.action(forKey: "4", keyCode: 21) == .priority(4))
    try checks.check("A task offers the priorities it does not have; one writes only the priority",
                     available("invoice").filter { if case .priority = $0 { true } else { false } } == [.priority(1), .priority(3), .priority(4)]
                     && changes(.priority(1), "invoice") == [.setPriority(1)] && changes(.priority(4), "invoice") == [.setPriority(4)])
    let menu = TaskActions.menu(available("gym")) { _ in }
    try checks.check("The menu groups days · buckets · edit and delete with separators, shortcuts without modifiers",
                     menu.items.map { $0.isSeparatorItem ? "—" : $0.title } == ["Para hoy", "Elegir día…", "—", "A la bandeja (sin fecha)", "Algún día", "Esperando a alguien", "—", "Prioridad", "—", "Editar", "Eliminar"]
                     && menu.items.filter { !$0.isSeparatorItem }.allSatisfy { $0.keyEquivalentModifierMask.isEmpty })
    let priorities = TaskActions.menu(available("invoice")) { _ in }.items.first { $0.title == "Prioridad" }?.submenu?.items ?? []
    try checks.check("«Prioridad» lists 1, 2, 3 and «Sin prioridad» with keys 1–4; the task's own is ticked and disabled",
                     priorities.map(\.title) == ["Prioridad 1", "Prioridad 2", "Prioridad 3", "Sin prioridad"]
                     && priorities.map(\.keyEquivalent) == ["1", "2", "3", "4"]
                     && priorities.map { $0.state == .on } == [false, true, false, false] && priorities.map(\.isEnabled) == [true, false, true, true])

    // A day and a time written at the end of a new task's title (today is Monday 9 Nov 2026).
    func quick(_ text: String, _ base: TaskDue? = nil) -> (String, TaskDue?) {
        let parsed = TaskText.quickAdd(text, base: base, today: today, calendar: calendar); return (parsed.title, parsed.due)
    }
    try checks.check("«viernes 10:00» at the end becomes Friday 13 at 10:00 and leaves the title",
                     quick("Llamar al gestor viernes 10:00") == ("Llamar al gestor", TaskDue(date: "2026-11-13", time: "10:00")))
    try checks.check("«el 1/12», «mañana a las 18», «pasado mañana», «10h» and a weekday that is today",
                     quick("Pagar el alquiler el 1/12") == ("Pagar el alquiler", TaskDue(date: "2026-12-01"))
                     && quick("Gimnasio mañana a las 18") == ("Gimnasio", TaskDue(date: "2026-11-10", time: "18:00"))
                     && quick("Revisar notas pasado mañana") == ("Revisar notas", TaskDue(date: "2026-11-11"))
                     && quick("Dentista miércoles 10h") == ("Dentista", TaskDue(date: "2026-11-11", time: "10:00"))
                     && quick("Reunión lunes") == ("Reunión", TaskDue(date: "2026-11-09")))
    try checks.check("A time alone keeps the tab's day; no date keeps the tab's; a title made only of a date stays as typed",
                     quick("Llamar 17:30", TaskDue(date: "2026-11-10")) == ("Llamar", TaskDue(date: "2026-11-10", time: "17:30"))
                     && quick("Llamar 17:30") == ("Llamar", TaskDue(date: "2026-11-09", time: "17:30"))
                     && quick("Comprar 2 pilas", TaskDue(date: "2026-11-10")) == ("Comprar 2 pilas", TaskDue(date: "2026-11-10"))
                     && quick("mañana") == ("mañana", nil) && quick("viernes 10:00") == ("viernes 10:00", nil))
    try checks.check("The editor's date field takes weekdays too",
                     (try? TaskText.parseDue("viernes 9:30", current: nil, today: today, calendar: calendar)) == TaskDue(date: "2026-11-13", time: "09:30"))

    // The column: rows run the actions, «+ Añadir tarea» creates for the tab's day.
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 760), today: today, calendar: calendar)
    var edits: [(String, [TaskChange])] = [], created: [(String, TaskDue?)] = []
    column.onEdit = { edits.append(($0, $1)) }
    column.onCreate = { created.append(($0, $1)) }
    column.update(items: dayItems(), today: today, states: [:])
    let window = host(column)
    try checks.check("Without a destination there is no «+ Añadir tarea»", column.addRow.isHidden && !column.showsAdd)
    column.createIn = "Todoist"
    column.select(.inbox)
    try checks.check("With one, «+ Añadir tarea» heads the tab and the rows start under it",
                     !column.addRow.isHidden && column.addRow.frame.minY == 0
                     && column.orderedRows.allSatisfy { $0.frame.minY >= column.addRow.frame.maxY + TaskColumnView.rowGap })
    let gift = column.rows["gift"]!
    window.makeFirstResponder(gift)
    gift.keyDown(with: key("a", 0))
    try checks.check("A on a focused row sends it to Algún día", edits.last?.0 == "gift" && edits.last?.1 == [.setLabel(TaskLabels.someday, add: true)])
    gift.keyDown(with: key("\u{7f}", 51))
    try checks.check("⌫ deletes it", edits.last?.1 == [.delete])
    gift.keyDown(with: key("d", 2))
    try checks.check("D opens the editor on the date, selected", gift.editor != nil && window.firstResponder === gift.editor?.due.currentEditor())
    command(gift.editor!.title, #selector(NSResponder.cancelOperation(_:)))
    column.select(.later)
    for (id, label) in [("rust", TaskLabels.someday), ("quote", TaskLabels.waiting)] {
        guard let row = column.rows[id] else { try checks.check("\(id) is in Todavía no", false); continue }
        window.makeFirstResponder(row)
        row.keyDown(with: key("d", 2))
        row.editor!.due.stringValue = "mañana"
        command(row.editor!.due, #selector(NSResponder.insertNewline(_:)))
        try checks.check("D with a day on a «\(label)» task leaves the bucket first, in the same write",
                         edits.last?.0 == id && edits.last?.1 == [.setLabel(label, add: false), .setDue(TaskDue(date: "2026-11-10"))]
                         && window.firstResponder === row)
    }
    column.select(.inbox)
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    hover(gift, true); gift.layoutSubtreeIfNeeded()
    try checks.check("Hover shows «⋯» left of ▶ without covering the title", !gift.moreButton.isHidden && !gift.playButton.isHidden
                     && gift.moreButton.frame.maxX <= gift.playButton.frame.minX && gift.textX + gift.textWidth <= gift.moreButton.frame.minX)
    try snapshot(column, root.appendingPathComponent("tasks-light-320-inbox-actions.png"))
    hover(gift, false)
    try checks.check("Without hover or focus «⋯» hides", { window.makeFirstResponder(nil); return !gift.showsMore }())

    column.beginAdding()
    try checks.check("N/«+ Añadir tarea» opens the field focused", column.addRow.isOpen && window.firstResponder === column.addRow.field?.currentEditor())
    type(column.addRow.field!, "Llamar a la gestoría")
    command(column.addRow.field!, #selector(NSResponder.insertNewline(_:)))
    try checks.check("Intro creates it without a day in the Bandeja and keeps the field open, empty",
                     created.last?.0 == "Llamar a la gestoría" && created.last?.1 == nil && column.addRow.isOpen && column.addRow.field?.stringValue == "")
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    try snapshot(column, root.appendingPathComponent("tasks-light-320-inbox-add.png"))
    command(column.addRow.field!, #selector(NSResponder.cancelOperation(_:)))
    try checks.check("Esc closes it", !column.addRow.isOpen)
    column.select(.later); column.beginAdding()
    type(column.addRow.field!, "Comprar pan")
    command(column.addRow.field!, #selector(NSResponder.insertNewline(_:)))
    try checks.check("In Todavía no it is created for tomorrow", created.last?.1 == TaskDue(date: "2026-11-10"))
    type(column.addRow.field!, "Llamar al gestor viernes 10:00")
    column.addRow.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    try checks.check("While typing a date the hint says where it goes", column.createPreview(column.addRow.field!.stringValue) == "13 nov 10:00"
                     && column.createPreview("Comprar pan") == nil)
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    try snapshot(column, root.appendingPathComponent("tasks-light-320-later-add-date.png"))
    command(column.addRow.field!, #selector(NSResponder.insertNewline(_:)))
    try checks.check("Intro creates it for the written date, not the tab's",
                     created.last?.0 == "Llamar al gestor" && created.last?.1 == TaskDue(date: "2026-11-13", time: "10:00"))
    command(column.addRow.field!, #selector(NSResponder.insertNewline(_:)))
    try checks.check("Intro on an empty field closes it without creating", created.count == 3 && !column.addRow.isOpen)
    column.update(items: [], today: today)
    try snapshot(column, root.appendingPathComponent("tasks-light-320-later-empty-add.png"))
    try checks.check("An empty tab draws its text under «+ Añadir tarea»", column.document.emptyTop > column.addRow.frame.maxY)
    column.update(items: dayItems(), today: today, aiMode: true)
    try checks.check("AI screens have no «+ Añadir tarea» and no «⋯»", column.addRow.isHidden && column.rows.values.allSatisfy { $0.actions.isEmpty })
    try checks.check("hidden fixture", !window.isVisible && !NSApp.isActive)
}

private func key(_ characters: String, _ code: UInt16) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                     characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
}
