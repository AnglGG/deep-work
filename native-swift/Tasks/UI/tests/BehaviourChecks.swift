import AppKit
import TasksDomain
@testable import TasksUI

func ids(_ section: TaskSection) -> [String] { section.items.map(\.id) }

func groupingChecks(_ checks: Checks) throws {
    let items = dayItems()
    let todayList = TaskListing(tab: .today, items: items, today: today, calendar: calendar)
    try checks.check("Hoy puts «Atrasadas» (day already past in the origin) above today",
                     todayList.sections.map(\.title) == ["Atrasadas", "Hoy"] && ids(todayList.sections[0]) == ["invoice", "practice"])
    try checks.check("Today orders open tasks by time, then by priority, and leaves done ones last",
                     ids(todayList.sections[1]) == ["essay", "meeting", "roadmap", "gestor", "mail"])
    try checks.check("Subtasks go inside their parent, not as rows of their own",
                     todayList.children["essay"]?.map(\.id) == ["outline", "sources", "draft"]
                     && !todayList.sections.flatMap(\.items).contains { $0.parentID != nil })
    let tomorrow = TaskListing(tab: .tomorrow, items: items, today: today, calendar: calendar)
    try checks.check("Mañana lists tomorrow only", tomorrow.sections.count == 1 && tomorrow.sections[0].title == nil && ids(tomorrow.sections[0]) == ["gym", "slides"])
    let inbox = TaskListing(tab: .inbox, items: items, today: today, calendar: calendar)
    try checks.check("Bandeja: undated tasks, then «Esperando», then «Algún día» kept apart; done ones hidden",
                     inbox.sections.map(\.title) == [nil, "Esperando", "Algún día"]
                     && inbox.sections.map(ids) == [["gift", "article"], ["quote"], ["rust"]])
    let calm = TaskListing(tab: .today, items: items.filter { $0.due?.date != "2026-11-06" && $0.due?.date != "2026-11-08" }, today: today, calendar: calendar)
    try checks.check("Without overdue tasks today has no section title", calm.sections.map(\.title) == [nil])
    try checks.check("Tab counts are open tasks", TaskListing.openCount(.today, items: items, today: today, calendar: calendar) == 6
                     && TaskListing.openCount(.inbox, items: items, today: today, calendar: calendar) == 4)
}

func textChecks(_ checks: Checks) throws {
    try checks.check("The origin is named in text", TaskText.origin(.todoist) == "Todoist" && TaskText.origin(personal) == "Notion"
                     && TaskText.origin(budgy) == "Notion Budgy")
    try checks.check("Durations read as in the design", [TaskText.duration(45), TaskText.duration(60), TaskText.duration(90)] == ["45 min", "1 h", "1 h 30"])
    let items = Dictionary(uniqueKeysWithValues: dayItems().map { ($0.id, $0) })
    let todayKey = "2026-11-09"
    try checks.check("Due text: past days by name, today's rows only the time",
                     TaskText.due(items["invoice"]!.due, today: today, calendar: calendar, omitDay: todayKey) == "6 nov"
                     && TaskText.due(items["practice"]!.due, today: today, calendar: calendar, omitDay: todayKey) == "ayer 17:00"
                     && TaskText.due(items["essay"]!.due, today: today, calendar: calendar, omitDay: todayKey) == "09:30"
                     && TaskText.due(items["gestor"]!.due, today: today, calendar: calendar, omitDay: todayKey) == nil
                     && TaskText.due(items["gym"]!.due, today: today, calendar: calendar) == "mañana 08:00"
                     && TaskText.due(TaskDue(date: "2025-11-06"), today: today, calendar: calendar) == "6 nov 2025")
    try checks.check("Metadata: project, estimate, discreet priority, «aplazada N veces»",
                     TaskText.details(items["invoice"]!) == ["CutMax", "20 min", "P2", "aplazada 3 veces"]
                     && TaskText.details(items["gift"]!) == ["Personal"] && TaskText.postponed(1) == "aplazada 1 vez")
    try checks.check("State texts name the origin",
                     TaskText.state(.pending, origin: budgy) == "Pendiente de guardar en Notion Budgy"
                     && TaskText.state(.failed("sin conexión"), origin: .todoist) == "No se guardó en Todoist: sin conexión"
                     && TaskText.state(.undoRefused, origin: .todoist) == "No se puede deshacer: cambió en Todoist"
                     && TaskText.state(.conflict, origin: budgy) == "Cambió en Notion Budgy")
    try checks.check("Capacity compares committed hours with free gaps",
                     TaskText.capacity(TaskCapacity(committedMinutes: 270, freeMinutes: 360)) == "4 h 30 comprometidas de 6 h libres"
                     && TaskText.capacity(TaskCapacity(committedMinutes: 330, freeMinutes: 240)) == "5 h 30 comprometidas de 4 h libres · 1 h 30 de más")
    let essay = items["essay"]!, children = dayItems().filter { $0.parentID == "essay" }
    try checks.check("VoiceOver label carries every visible datum",
                     TaskText.accessibility(essay, children: children, state: nil, today: today, calendar: calendar)
                     == "Escribir el ensayo de historia económica. Todoist, Universidad. 1 h 30. hoy 09:30. prioridad 1. 3 subtareas, 1 hecha")
    try checks.check("VoiceOver label adds done and state",
                     TaskText.accessibility(items["mail"]!, children: [], state: .undoRefused, today: today, calendar: calendar)
                     == "Responder correos. Todoist, CutMax. 20 min. hoy 08:30. hecha. No se puede deshacer: cambió en Todoist")
}

func parsingChecks(_ checks: Checks) throws {
    func due(_ text: String, _ current: TaskDue? = nil) -> TaskDue?? {
        do { return .some(try TaskText.parseDue(text, current: current, today: today, calendar: calendar)) } catch { return .none }
    }
    try checks.check("Date field: hoy, mañana, day/month, ISO, with optional time",
                     due("mañana 9:30") == .some(TaskDue(date: "2026-11-10", time: "09:30")) && due("hoy") == .some(TaskDue(date: "2026-11-09"))
                     && due("12/11") == .some(TaskDue(date: "2026-11-12")) && due("2027-01-05 18:00") == .some(TaskDue(date: "2027-01-05", time: "18:00"))
                     && due("3/1/27") == .some(TaskDue(date: "2027-01-03")))
    try checks.check("A time alone keeps the task's day; empty clears the date",
                     due("17:15", TaskDue(date: "2026-11-10")) == .some(TaskDue(date: "2026-11-10", time: "17:15"))
                     && due("") == .some(nil))
    try checks.check("Invalid dates are refused", due("32/13") == nil && due("2026-02-30") == nil && due("pronto") == nil && due("25:00") == nil)
    func minutes(_ text: String) -> Int?? { do { return .some(try TaskText.parseDuration(text)) } catch { return .none } }
    try checks.check("Duration field accepts minutes and hours",
                     minutes("45") == .some(45) && minutes("45 min") == .some(45) && minutes("1h30") == .some(90) && minutes("1 h 30") == .some(90)
                     && minutes("2 h") == .some(120) && minutes("1:15") == .some(75) && minutes("") == .some(nil))
    try checks.check("Invalid durations are refused", minutes("0") == nil && minutes("abc") == nil && minutes("1h75") == nil && minutes("2000") == nil)
    let essay = dayItems()[2]
    try checks.check("Only changed fields become changes",
                     (try TaskText.changes(essay, title: " Escribir el ensayo de historia económica ", due: "hoy 09:30", duration: "1 h 30", today: today, calendar: calendar)) == [])
    try checks.check("Editable texts round-trip", TaskText.editableDue(essay.due, today: today, calendar: calendar) == "hoy 09:30"
                     && TaskText.editableDue(TaskDue(date: "2026-11-20"), today: today, calendar: calendar) == "20/11"
                     && TaskText.editableDue(TaskDue(date: "2027-01-03"), today: today, calendar: calendar) == "3/1/2027")
}

final class Recorder {
    var completed: [String] = [], edits: [(String, [TaskChange])] = [], starts: [(String, Int?, Bool)] = [], tabs: [TaskTab] = [], kept: [String] = []
    func attach(_ column: TaskColumnView) {
        column.onComplete = { self.completed.append($0) }
        column.onEdit = { self.edits.append(($0, $1)) }
        column.onStart = { self.starts.append(($0, $1, $2)) }
        column.onSelectTab = { self.tabs.append($0) }
        column.onKeepMine = { self.kept.append($0) }
    }
}

/// Sets a field's text the way typing does: through its field editor when it is being edited.
func type(_ field: NSTextField, _ text: String) {
    if let editor = field.currentEditor() as? NSTextView { editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length)) }
    else { field.stringValue = text }
}
func command(_ field: NSTextField, _ selector: Selector) {
    // Whichever field of the row holds the field editor, as with a real key press.
    (field.window?.firstResponder as? NSTextView)?.doCommand(by: selector)
}
func key(_ view: NSView, _ code: UInt16, _ characters: String) {
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: view.window?.windowNumber ?? 0,
                                 context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    view.keyDown(with: event)
}
func hover(_ view: NSView, _ inside: Bool) {
    let event = NSEvent.enterExitEvent(with: inside ? .mouseEntered : .mouseExited, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
    inside ? view.mouseEntered(with: event) : view.mouseExited(with: event)
}
func doubleClick(_ view: NSView) {
    let point = view.convert(NSPoint(x: view.bounds.midX, y: 12), to: nil)
    let event = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: view.window?.windowNumber ?? 0,
                                   context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!
    view.mouseDown(with: event)
}

func interactionChecks(_ checks: Checks) throws {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 360, height: 900), today: today, calendar: calendar)
    let recorder = Recorder(); recorder.attach(column)
    column.update(items: dayItems(), today: today, states: dayStates, capacity: TaskCapacity(committedMinutes: 330, freeMinutes: 240))
    let window = host(column, dark: false)
    let essay = column.rows["essay"]!

    essay.checkbox!.performClick(nil)
    column.rows["mail"]!.checkbox!.performClick(nil)
    try checks.check("Checkbox completes; on a done task it reopens through an edit",
                     recorder.completed == ["essay"] && recorder.edits.count == 1 && recorder.edits[0].0 == "mail" && recorder.edits[0].1 == [.uncomplete])
    recorder.edits = []

    essay.start(alt: false); essay.start(alt: true)
    column.rows["roadmap"]!.playButton.performClick(nil)
    try checks.check("▶ starts with the task id and its estimate; ⌥ opens the session panel",
                     recorder.starts.map(\.0) == ["essay", "essay", "roadmap"] && recorder.starts.map(\.1) == [90, 90, 30]
                     && recorder.starts.map(\.2) == [false, true, false])
    hover(column.rows["essay"]!, true)
    try checks.check("▶ appears on hover only", !essay.playButton.isHidden && column.rows["meeting"]!.playButton.isHidden)
    column.layoutSubtreeIfNeeded()
    try checks.check("▶ sits right of the title area, before the due time", essay.playButton.frame.maxX <= essay.bounds.width - 10 - 30
                     && essay.playButton.frame.minX > essay.textX)
    hover(essay, false)

    column.rows["roadmap"]!.keepButton!.performClick(nil)
    try checks.check("Conflict offers «Quedarme con esta»", recorder.kept == ["roadmap"] && column.rows["meeting"]!.keepButton == nil)

    try checks.check("Subtasks start folded", essay.childBoxes.isEmpty && essay.subtasksButton?.title == "▸ 1/3 subtareas")
    let folded = essay.frame.height
    essay.subtasksButton!.performClick(nil)
    try checks.check("Subtasks unfold inside the row", essay.childBoxes.count == 3 && essay.frame.height == folded + 3 * 28 + 4
                     && column.rows["meeting"]!.frame.minY >= essay.frame.maxY)
    essay.childBoxes[1].performClick(nil); essay.childBoxes[0].performClick(nil)
    try checks.check("Subtask checkboxes complete or reopen the subtask", recorder.completed.last == "sources"
                     && recorder.edits.last?.0 == "outline" && recorder.edits.last?.1 == [.uncomplete])
    recorder.edits = []

    // Inline editing: double click, Intro saves the changed fields only.
    doubleClick(essay)
    guard let editor = essay.editor else { throw NSError(domain: "Double click opens the inline editor", code: 1) }
    try checks.check("Double click opens the editor with the current values and focuses the title",
                     editor.title.stringValue == "Escribir el ensayo de historia económica" && editor.due.stringValue == "hoy 09:30"
                     && editor.duration.stringValue == "1 h 30" && window.firstResponder === editor.title.currentEditor())
    type(editor.title, "Escribir el ensayo"); type(editor.due, "mañana 10:00"); type(editor.duration, "2 h")
    command(editor.title, #selector(NSResponder.insertNewline(_:)))
    try checks.check("Intro saves one change per edited field and closes the editor",
                     recorder.edits.count == 1 && recorder.edits[0].0 == "essay"
                     && recorder.edits[0].1 == [.setTitle("Escribir el ensayo"), .setDue(TaskDue(date: "2026-11-10", time: "10:00")), .setEstimate(120)]
                     && essay.editor == nil && window.firstResponder === essay)
    recorder.edits = []

    key(essay, 36, "\r")
    type(essay.editor!.title, "Otro título")
    command(essay.editor!.title, #selector(NSResponder.cancelOperation(_:)))
    try checks.check("Intro on a focused row edits it; Esc cancels without changes", recorder.edits.isEmpty && essay.editor == nil)

    essay.beginEditing(); type(essay.editor!.title, "  ")
    command(essay.editor!.title, #selector(NSResponder.insertNewline(_:)))
    try checks.check("An empty title stays in the editor with an explanation",
                     essay.editor?.error == "El título no puede quedar vacío" && recorder.edits.isEmpty)
    type(essay.editor!.title, "Escribir el ensayo de historia económica"); type(essay.editor!.due, "32/13")
    command(essay.editor!.title, #selector(NSResponder.insertNewline(_:)))
    try checks.check("An invalid date stays in the editor and focuses the date", essay.editor?.error?.hasPrefix("Fecha no válida") == true
                     && recorder.edits.isEmpty && window.firstResponder === essay.editor!.due.currentEditor())
    column.update(items: dayItems(), today: today, states: ["essay": .pending], capacity: column.capacity)
    try checks.check("A new input keeps the open editor (rows are reused by id)", column.rows["essay"] === essay && essay.editor != nil)
    type(essay.editor!.due, "hoy 09:30")
    command(essay.editor!.title, #selector(NSResponder.insertNewline(_:)))
    try checks.check("Intro without changes closes without a callback", essay.editor == nil && recorder.edits.isEmpty)

    essay.beginEditing()
    var refreshed = dayItems(); let at = refreshed.firstIndex { $0.id == "essay" }!
    refreshed[at].estimateMinutes = (refreshed[at].estimateMinutes ?? 0) + 15
    column.update(items: refreshed, today: today, states: [:], capacity: column.capacity)
    type(essay.editor!.title, "Ensayo revisado")
    command(essay.editor!.title, #selector(NSResponder.insertNewline(_:)))
    try checks.check("A refresh during editing is not reverted: only the edited field is emitted",
                     recorder.edits.count == 1 && recorder.edits[0].1 == [.setTitle("Ensayo revisado")])
    recorder.edits.removeAll()
    column.update(items: dayItems(), today: today, states: [:], capacity: column.capacity)

    window.makeFirstResponder(essay); key(essay, 49, " ")
    key(essay, 125, "")
    try checks.check("Space completes the focused row; arrows move between rows",
                     recorder.completed.last == "essay" && window.firstResponder === column.rows["meeting"])
    key(column.rows["meeting"]!, 126, ""); key(essay, 126, "")
    try checks.check("Up arrow crosses into «Atrasadas»", window.firstResponder === column.rows["practice"])

    try checks.check("Dragging a row exports the task id under TasksUI.dragType",
                     essay.pasteboardItem().string(forType: TasksUI.dragType) == "essay" && TasksUI.dragType.rawValue == "local.angel.deepwork.task-id"
                     && essay.pasteboardItem().string(forType: .string) == essay.item.title)

    // Tabs
    column.tabButtons[.inbox]!.performClick(nil); column.select(.inbox)
    try checks.check("Selecting a tab reports it once and shows its rows", recorder.tabs == [.inbox] && column.tab == .inbox
                     && Set(column.rows.keys) == ["gift", "article", "quote", "rust"])
    try checks.check("Capacity shows on Hoy only", column.scroll.frame.minY == TaskColumnView.tabsHeight)
    column.select(.today)
    try checks.check("Capacity header sits under the tabs on Hoy", column.scroll.frame.minY == TaskColumnView.tabsHeight + TaskColumnView.capacityHeight)
    try checks.check("Tab labels carry the open count", column.tabButtons[.today]!.title == "Hoy 6"
                     && column.tabButtons[.today]!.accessibilityLabel() == "Hoy, 6 tareas" && column.tabButtons[.tomorrow]!.accessibilityValue() as? Int == 0)

    // AI mode
    column.update(items: dayItems(), today: today, states: dayStates, aiMode: true, capacity: column.capacity)
    column.rows["essay"]!.subtasksButton!.performClick(nil)
    let completedBefore = recorder.completed.count
    window.makeFirstResponder(column.rows["essay"]!); key(column.rows["essay"]!, 49, " ")
    try checks.check("AI mode hides every completion checkbox and ignores Space",
                     column.rows.values.allSatisfy { $0.checkbox == nil && $0.childBoxes.isEmpty } && recorder.completed.count == completedBefore
                     && !column.rows["essay"]!.accessibilityCustomActions()!.contains { $0.name == "Completar" })

    try checks.check("Hidden fixture never activates the app", !window.isVisible && !NSApp.isActive)
}

func accessibilityChecks(_ checks: Checks) throws {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 360, height: 900), today: today, calendar: calendar)
    column.update(items: dayItems(), today: today, states: dayStates, capacity: TaskCapacity(committedMinutes: 270, freeMinutes: 360))
    let window = host(column, dark: false)
    column.rows["essay"]!.subtasksButton!.performClick(nil)
    hover(column.rows["meeting"]!, true)
    column.layoutSubtreeIfNeeded()
    let buttons = descendants(column).compactMap { $0 as? TaskButton }.filter { !$0.isHidden }
    try checks.check("Every control has a VoiceOver label", !buttons.isEmpty && buttons.allSatisfy { !($0.accessibilityLabel() ?? "").isEmpty })
    for small in buttons where small.frame.width < 24 || small.frame.height < 24 { fputs("small: \(small.accessibilityLabel() ?? "") \(small.frame)\n", stderr) }
    try checks.check("Hit areas are at least 24 px", buttons.allSatisfy { $0.frame.width >= 24 && $0.frame.height >= 24 })
    let rows = Array(column.rows.values)
    try checks.check("Every row is a labelled element with actions", rows.allSatisfy {
        $0.isAccessibilityElement() && !($0.accessibilityLabel() ?? "").isEmpty && ($0.accessibilityCustomActions()?.map(\.name) ?? []).contains("Empezar")
    })
    let essay = column.rows["essay"]!
    try checks.check("Controls name their task", essay.checkbox?.accessibilityLabel() == "Completar «Escribir el ensayo de historia económica»"
                     && essay.playButton.accessibilityLabel() == "Empezar «Escribir el ensayo de historia económica»"
                     && essay.subtasksButton?.accessibilityLabel() == "Ocultar subtareas"
                     && essay.childBoxes[0].accessibilityLabel() == "Marcar como pendiente «Esquema»"
                     && column.rows["mail"]!.checkbox?.accessibilityRole() == .checkBox && column.rows["mail"]!.checkbox?.accessibilityValue() as? Int == 1)
    try checks.check("Capacity is announced", (column.accessibilityChildren() ?? []).contains {
        ($0 as? NSAccessibilityElement)?.accessibilityLabel() == "Capacidad: 4 h 30 comprometidas de 6 h libres" })
    let reading = (column.document.accessibilityChildren() ?? []).map { ($0 as? TaskRowView)?.item.id ?? ($0 as? NSAccessibilityElement)?.accessibilityLabel() ?? "?" }
    try checks.check("VoiceOver reads section titles in place", Array(reading.prefix(4)) == ["Atrasadas · 2", "invoice", "practice", "Hoy · 5"])
    let ordered = column.orderedRows
    try checks.check("Rows never overlap", zip(ordered, ordered.dropFirst()).allSatisfy { $0.frame.maxY <= $1.frame.minY })
    _ = window
}

func tokenChecks(_ checks: Checks) throws {
    for dark in [false, true] {
        let style = TaskStyle(dark: dark), name = dark ? "dark" : "light"
        let texts = [style.foreground, style.muted, style.danger]
        try checks.check("\(name): text ≥ 4.5:1 on background and hover", texts.allSatisfy {
            TaskStyle.contrast($0, style.background) >= 4.5 && TaskStyle.contrast($0, style.soft) >= 4.5 })
        let marks = [style.control, style.origin(.todoist), style.origin(personal), style.origin(budgy), style.origin(.notion(workspace: "CutMax", database: "x"))]
        try checks.check("\(name): checkbox ring and origin dots ≥ 3:1", marks.allSatisfy {
            TaskStyle.contrast($0, style.background) >= 3 && TaskStyle.contrast($0, style.soft) >= 3 })
    }
    let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let sources = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)!.compactMap { $0 as? URL }
        .filter { $0.pathExtension == "swift" && !$0.path.contains("/tests/") && $0.lastPathComponent != "TaskStyle.swift" }
    let literal = try sources.filter { try String(contentsOf: $0, encoding: .utf8).range(of: #"NSColor\(|srgbRed|\.systemRed|NSColor\.[a-z]+Color\b"#, options: .regularExpression) != nil }
    try checks.check("Colours come only from TaskStyle", sources.count >= 4 && literal.isEmpty)
}

func performanceChecks(_ checks: Checks) throws {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 360, height: 800), today: today, calendar: calendar)
    let window = host(column, dark: false)
    let day = (0..<3).flatMap { copy in dayItems().map { item -> TaskItem in
        var value = item; value.id += "-\(copy)"; value.parentID = value.parentID.map { $0 + "-\(copy)" }; return value } }
    column.update(items: day, today: today, states: dayStates); column.layoutSubtreeIfNeeded()
    var states = dayStates; states["essay-1"] = .pending
    let start = Date()
    column.update(items: day, today: today, states: states); column.layoutSubtreeIfNeeded(); column.display()
    let elapsed = Date().timeIntervalSince(start) * 1000
    fputs("update+layout+draw of \(day.count) tasks: \(String(format: "%.1f", elapsed)) ms\n", stderr)
    try checks.check("A refreshed day (\(day.count) tasks) lays out and draws under 16 ms", elapsed < 16)
    _ = window
}
