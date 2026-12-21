import AppKit
import MotionSystem
import TasksDomain
@testable import TasksUI

func ids(_ section: TaskSection) -> [String] { section.items.map(\.id) }

func groupingChecks(_ checks: Checks) throws {
    let items = dayItems()
    let todayList = TaskListing(tab: .now, items: items, today: today, calendar: calendar)
    try checks.check("Ahora: «Atrasadas · N», «Después», «Hecho · N»",
                     todayList.sections.map(\.title) == ["Atrasadas · 2", "Después", "Hecho · 1"] && ids(todayList.sections[0]) == ["invoice", "practice"])
    try checks.check("Today orders open tasks by time, then by priority; done ones apart",
                     ids(todayList.sections[1]) == ["essay", "meeting", "roadmap", "gestor"] && ids(todayList.sections[2]) == ["mail"])
    let workFirst = TaskListing(tab: .now, items: items, today: today, calendar: calendar, first: { $0.id == "gestor" })
    try checks.check("Projects listed first go before others of the same day and time, over priority",
                     ids(workFirst.sections[1]) == ["essay", "meeting", "gestor", "roadmap"])
    let projects = TaskProjects(of: ["gestor": "CutMax", "roadmap": "Personal"], first: ["CutMax"])
    try checks.check("TaskProjects marks the tasks of projects listed first", projects.isFirst("gestor") && !projects.isFirst("roadmap") && !projects.isFirst("essay"))
    let working = TaskListing(tab: .now, items: items, today: today, calendar: calendar, context: TaskColumnContext(activeID: "meeting"))
    try checks.check("The task in progress goes to «En curso»", working.sections.map(\.title) == ["Atrasadas · 2", "En curso", "Después", "Hecho · 1"]
                     && ids(working.sections[1]) == ["meeting"] && ids(working.sections[2]) == ["essay", "roadmap", "gestor"])
    let picked = ["p2a", "none", "p1a", "p3", "p2b", "p1b"]
    let prioritised = [task("p2a", "A", due: "2026-11-09", priority: 2), task("none", "B", due: "2026-11-09"), task("p1a", "C", due: "2026-11-09", priority: 1),
                       task("p3", "D", due: "2026-11-09", priority: 3), task("p2b", "E", due: "2026-11-09", priority: 2), task("p1b", "F", due: "2026-11-09", priority: 1)]
    let split = TaskListing(tab: .now, items: prioritised, today: today, calendar: calendar, context: TaskColumnContext(today: TaskToday(order: picked)))
    try checks.check("«Hoy» splits by priority, P1 first and in colour, each part in the list's order",
                     split.sections.map(\.title) == ["Hoy · P1", "Hoy · P2", "Hoy · P3", "Hoy · Sin prioridad"]
                     && split.sections.map(ids) == [["p1a", "p1b"], ["p2a", "p2b"], ["p3"], ["none"]] && split.sections.map(\.urgent) == [true, false, false, false])
    let same = TaskListing(tab: .now, items: prioritised.filter { $0.priority == 2 }, today: today, calendar: calendar,
                           context: TaskColumnContext(today: TaskToday(order: ["p2b", "p2a"])))
    try checks.check("A list of one priority stays a single «Hoy» in its order",
                     same.sections.map(\.title) == ["Hoy"] && same.sections.map(ids) == [["p2b", "p2a"]] && !same.sections[0].urgent)
    let byProject = split.grouped(by: TaskProjects(of: [:], first: []))
    try checks.check("«Agrupar por proyecto» keeps no «Hoy» of its own: the list's tasks are regrouped by priority like any pending task",
                     byProject.map(\.title) == ["Sin proyecto · 6"] && byProject.flatMap(ids) == ["p1a", "p1b", "p2a", "p2b", "p3", "none"])
    func meta(_ id: String, _ tab: TaskTab = .now, notes: [String: String] = [:]) -> [String] {
        todayList.meta(items.first { $0.id == id }!, context: TaskColumnContext(notes: notes), tab: tab)
    }
    try checks.check("Meta line: origin · project · time, or why it has none; «aplazada N veces» last, never beside the title",
                     meta("essay") == ["Todoist", "Universidad", "9:30"] && meta("gestor") == ["Todoist", "Personal", "sin hora"]
                     && meta("invoice") == ["Todoist", "CutMax", "del viernes", "aplazada 3 veces"] && meta("practice") == ["Notion", "Universidad", "de ayer"]
                     && meta("mail") == ["Todoist", "CutMax"] && meta("gym", .later) == ["Todoist", "Personal", "8:00"] && meta("gift", .inbox) == ["Todoist", "Personal"]
                     && meta("later", .later) == ["Todoist", "vuelve el 20 nov"] && meta("gym", .all) == ["Todoist", "Personal", "vuelve mañana a las 8:00"]
                     && meta("essay", .all) == ["Todoist", "Universidad", "hoy 9:30"] && meta("gestor", .all) == ["Todoist", "Personal", "hoy"]
                     && meta("roadmap", notes: ["roadmap": "vence hoy · sin hueco"]) == ["Notion Budgy", "Producto", "vence hoy · sin hueco"])
    try checks.check("Subtasks go inside their parent, not as rows of their own",
                     todayList.children["essay"]?.map(\.id) == ["outline", "sources", "draft"]
                     && !todayList.sections.flatMap(\.items).contains { $0.parentID != nil })
    let later = TaskListing(tab: .later, items: items, today: today, calendar: calendar)
    try checks.check("Todavía no: «Mañana», «Más adelante», «Esperando a alguien», «Algún día»",
                     later.sections.map(\.title) == ["Mañana", "Más adelante", "Esperando a alguien", "Algún día"]
                     && later.sections.map(ids) == [["gym", "slides"], ["later"], ["quote"], ["rust"]])
    let inbox = TaskListing(tab: .inbox, items: items, today: today, calendar: calendar)
    try checks.check("Bandeja: only what has no day and no bucket; done ones hidden",
                     inbox.sections.map(\.title) == [nil] && inbox.sections.map(ids) == [["gift", "article"]])
    let all = TaskListing(tab: .all, items: items, today: today, calendar: calendar)
    try checks.check("Todo: every open task by state, later ones by day then the parked ones",
                     all.sections.map(\.title) == ["Ahora · 6", "Bandeja · 2", "Todavía no · 5"]
                     && all.sections.map(ids) == [["invoice", "practice", "essay", "meeting", "roadmap", "gestor"], ["gift", "article"],
                                                  ["gym", "slides", "later", "quote", "rust"]])
    let calm = TaskListing(tab: .now, items: items.filter { $0.due?.date != "2026-11-06" && $0.due?.date != "2026-11-08" }, today: today, calendar: calendar)
    try checks.check("Without overdue tasks there is no «Atrasadas»", calm.sections.map(\.title) == ["Después", "Hecho · 1"])
    try checks.check("Tab counts are open tasks", TaskListing.openCount(.now, items: items, today: today, calendar: calendar) == 6
                     && TaskListing.openCount(.inbox, items: items, today: today, calendar: calendar) == 2
                     && TaskListing.openCount(.later, items: items, today: today, calendar: calendar) == 5
                     && TaskListing.openCount(.all, items: items, today: today, calendar: calendar) == 13)
    func unified(_ items: [TaskItem], _ context: TaskColumnContext = TaskColumnContext(), open: Bool = false,
                 first: @escaping (TaskItem) -> Bool = { _ in false }) -> TaskListing {
        TaskListing.unified(items: items, today: today, calendar: calendar, context: context, laterOpen: open, first: first)
    }
    let tray = unified(items)
    try checks.check("Bandeja única: by priority, overdue, today and undated together, «Más adelante» folded, «Hecho» last",
                     tray.sections.map(\.title) == ["P1 · 1", "P2 · 1", "P3 · 1", "Sin prioridad · 5", "Más adelante · 5 ▸", "Hecho · 1"]
                     && tray.sections.map(ids) == [["essay"], ["invoice"], ["roadmap"], ["practice", "meeting", "gestor", "gift", "article"], [], ["mail"]]
                     && tray.sections.map(\.urgent) == [true, false, false, false, false, false])
    try checks.check("Bandeja única: undated ones keep the origin's order unless their project is listed first",
                     ids(unified(items, first: { $0.id == "article" }).sections[3]) == ["practice", "meeting", "gestor", "article", "gift"])
    var busy = TaskColumnContext(); busy.running = ["meeting", "gestor"]; busy.planned = ["roadmap", "gym"]
    let occupied = unified(items, busy, open: true)
    try checks.check("Bandeja única: «En curso» on top; tasks waiting in a block leave it; «Más adelante» unfolds",
                     occupied.sections.map(\.title) == ["En curso", "P1 · 1", "P2 · 1", "Sin prioridad · 3", "Más adelante · 4 ▾", "Hecho · 1"]
                     && Array(occupied.sections.map(ids).prefix(4)) == [["meeting", "gestor"], ["essay"], ["invoice"], ["practice", "gift", "article"]]
                     && Set(ids(occupied.sections[4])) == ["slides", "later", "quote", "rust"])
    try checks.check("Bandeja única: the active task joins «En curso» once",
                     unified(items, TaskColumnContext(activeID: "meeting")).sections.first.map { [$0.title, ids($0).joined()] } == ["En curso", "meeting"])
    let ghost = TaskItem(id: "gestor:todoist::g1", origin: .todoist, originID: "g1", title: "Propuesta sin cargar", version: "")
    let gestorDay = unified(items, TaskColumnContext(today: TaskToday(order: ["slides", ghost.id], missing: [ghost])))
    let gestorOpen = gestorDay.sections.filter { !TaskListing.isLater($0) && $0.title?.hasPrefix("Hecho") != true }.flatMap(ids)
    try checks.check("Bandeja única: Gestor's day list counts as today whatever its date, and a task of it not loaded yet is listed (dimmed by the row)",
                     gestorOpen.contains("slides") && gestorOpen.contains(ghost.id)
                     && gestorDay.sections.first { TaskListing.isLater($0) }?.title == "Más adelante · 4 ▸")
    try checks.check("Bandeja única: a list without priorities is one «Por hacer · N»",
                     unified(items.filter { ["meeting", "gestor", "gift"].contains($0.id) }).sections.map(\.title) == ["Por hacer · 3"])
    try checks.check("The notch's agenda follows the bandeja without the folded «Más adelante»",
                     busy.agenda(items, today: today, calendar: calendar, first: { _ in false }).map(\.id)
                     == ["meeting", "gestor", "essay", "invoice", "practice", "gift", "article", "mail"])
}

func textChecks(_ checks: Checks) throws {
    try checks.check("The origin is named in text", TaskText.origin(.todoist) == "Todoist" && TaskText.origin(personal) == "Notion"
                     && TaskText.origin(budgy) == "Notion Budgy")
    try checks.check("Durations read as in the design", [TaskText.duration(45), TaskText.duration(60), TaskText.duration(90), TaskText.duration(65)] == ["45 min", "1 h", "1 h 30", "1 h 05"])
    let items = Dictionary(uniqueKeysWithValues: dayItems().map { ($0.id, $0) })
    let todayKey = "2026-11-09"
    try checks.check("Due text: past days by name, today's rows only the time",
                     TaskText.due(items["invoice"]!.due, today: today, calendar: calendar, omitDay: todayKey) == "6 nov"
                     && TaskText.due(items["practice"]!.due, today: today, calendar: calendar, omitDay: todayKey) == "ayer 17:00"
                     && TaskText.due(items["essay"]!.due, today: today, calendar: calendar, omitDay: todayKey) == "09:30"
                     && TaskText.due(items["gestor"]!.due, today: today, calendar: calendar, omitDay: todayKey) == nil
                     && TaskText.due(items["gym"]!.due, today: today, calendar: calendar) == "mañana 08:00"
                     && TaskText.due(TaskDue(date: "2025-11-06"), today: today, calendar: calendar) == "6 nov 2025")
    try checks.check("Metadata: project, discreet priority, «aplazada N veces»; no duration",
                     TaskText.details(items["invoice"]!) == ["CutMax", "P2", "aplazada 3 veces"]
                     && TaskText.details(items["gift"]!) == ["Personal"] && TaskText.postponed(1) == "aplazada 1 vez")
    try checks.check("State texts name the origin",
                     TaskText.state(.pending, origin: budgy) == "Pendiente de guardar en Notion Budgy"
                     && TaskText.state(.failed("sin conexión"), origin: .todoist) == "No se guardó en Todoist: sin conexión"
                     && TaskText.state(.undoRefused, origin: .todoist) == "No se puede deshacer: cambió en Todoist"
                     && TaskText.state(.conflict, origin: budgy) == "Cambió en Notion Budgy")
    let hoy = TaskText.load(TaskCapacity(committedMinutes: 330, freeMinutes: 60))
    try checks.check("Load: planned against free, as the design writes it",
                     hoy.left == "5 h 30 planificadas" && hoy.right == "1 h libre" && abs(hoy.ratio - 0.846) < 0.001
                     && TaskText.load(TaskCapacity(committedMinutes: 250, freeMinutes: 250)).right == "4 h 10 libres"
                     && TaskText.load(TaskCapacity(committedMinutes: 390, freeMinutes: 0)).right == "0 libre"
                     && TaskText.load(TaskCapacity(committedMinutes: 0, freeMinutes: 0)).ratio == 0)
    let over = TaskText.load(TaskCapacity(committedMinutes: 330, freeMinutes: 60, unplacedMinutes: 140))
    let exact = TaskText.load(TaskCapacity(committedMinutes: 330, freeMinutes: 60, unplacedMinutes: 60))
    try checks.check("Load: an unplaced need above the free gaps reads «N de más» on a full bar",
                     over.right == "1 h 20 de más" && over.ratio == 1 && over.excess == 80
                     && exact.right == "1 h libre" && exact.excess == 0 && abs(exact.ratio - 0.846) < 0.001
                     && TaskText.load(TaskCapacity(committedMinutes: 120, freeMinutes: 0, unplacedMinutes: 45)).right == "45 min de más")
    let overColumn = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 600), today: today, calendar: calendar)
    overColumn.update(items: [], today: today, context: TaskColumnContext(capacities: [.now: TaskCapacity(committedMinutes: 330, freeMinutes: 60, unplacedMinutes: 140)]))
    try checks.check("VoiceOver reads the day's excess", overColumn.accessibilityChildren()?.contains {
        ($0 as? NSAccessibilityElement)?.accessibilityLabel() == "5 h 30 planificadas, 1 h 20 de más" } == true)
    try checks.check("Overdue notes", TaskText.overdue("2026-11-05", today: today, calendar: calendar) == "del jueves"
                     && TaskText.overdue("2026-10-30", today: today, calendar: calendar) == "del 30 oct" && TaskText.clock("09:30") == "9:30" && TaskText.clock("17:30") == "17:30")
    let essay = items["essay"]!, children = dayItems().filter { $0.parentID == "essay" }
    try checks.check("VoiceOver label carries every visible datum",
                     TaskText.accessibility(essay, children: children, state: nil, today: today, calendar: calendar)
                     == "Escribir el ensayo de historia económica. Todoist, Universidad. vence hoy 09:30. prioridad 1. 3 subtareas, 1 hecha")
    try checks.check("VoiceOver label adds done and state",
                     TaskText.accessibility(items["mail"]!, children: [], state: .undoRefused, today: today, calendar: calendar)
                     == "Responder correos. Todoist, CutMax. vence hoy 08:30. hecha. No se puede deshacer: cambió en Todoist")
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
    let essay = dayItems()[2]
    try checks.check("Only changed fields become changes",
                     (try TaskText.changes(essay, title: " Escribir el ensayo de historia económica ")) == []
                     && (try TaskText.changes(essay, title: "Ensayo")) == [.setTitle("Ensayo")])
    try checks.check("Editable texts round-trip", TaskText.editableDue(essay.due, today: today, calendar: calendar) == "hoy 09:30"
                     && TaskText.editableDue(TaskDue(date: "2026-11-20"), today: today, calendar: calendar) == "20/11"
                     && TaskText.editableDue(TaskDue(date: "2027-01-03"), today: today, calendar: calendar) == "3/1/2027")
}

final class Recorder {
    var completed: [String] = [], edits: [(String, [TaskChange])] = [], starts: [(String, Int?)] = [], tabs: [TaskTab] = [], kept: [String] = []
    func attach(_ column: TaskColumnView) {
        column.onComplete = { self.completed.append($0) }
        column.onEdit = { self.edits.append(($0, $1)) }
        column.onStart = { self.starts.append(($0, $1)) }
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
    for width: CGFloat in [280, 320] {
        let compact = TaskColumnView(frame: NSRect(x: 0, y: 0, width: width, height: 500), today: today, calendar: calendar)
        var pair = dayItems().filter { ["essay", "meeting"].contains($0.id) }
        for i in pair.indices { pair[i].title = "Revisar el informe de " + (i == 0 ? "enero" : "marzo") }
        compact.update(items: pair, today: today)
        let hostWindow = host(compact, dark: false)
        compact.layoutSubtreeIfNeeded()
        let rows = pair.compactMap { compact.rows[$0.id] }
        let frames = rows.map(\.frame), lines = rows.map(\.titleLines)
        compact.showHover("essay"); compact.layoutSubtreeIfNeeded()
        try checks.check("Stable distinct task names and actions at \(width)", rows.count == 2 && rows.map(\.frame) == frames
            && rows.map(\.titleLines) == lines && lines[0] != lines[1] && lines.allSatisfy { $0.count <= 2 }
            && compact.rows["essay"]?.playButton.isHidden == false && !hostWindow.isVisible)
        compact.frame.size.width = 580
        compact.layoutSubtreeIfNeeded()
        try checks.check("Width invalidates the title layout at \(width)", rows.allSatisfy { $0.titleLines == [$0.item.title] })
        pair[0].title = "Título actualizado"
        compact.frame.size.width = width
        compact.update(items: pair, today: today); compact.layoutSubtreeIfNeeded()
        try checks.check("A refreshed row keeps its identity and uses new measurements at \(width)",
            compact.rows[pair[0].id] === rows[0] && rows[0].titleLines == ["Título actualizado"] && rows[0].rightWidth == 0)
    }
    let recorder = Recorder(); recorder.attach(column)
    let alert = TaskAlert(title: "Tarea en riesgo:", text: "el ensayo se entrega hoy y no tiene hueco.")
    var ignored = 0
    column.onAlertIgnore = { ignored += 1 }
    column.update(items: dayItems(), today: today, states: dayStates,
                  context: TaskColumnContext(alert: alert, capacities: [.now: TaskCapacity(committedMinutes: 330, freeMinutes: 60)]))
    let window = host(column, dark: false)
    let essay = column.rows["essay"]!
    var planned = 0
    essay.onPlan = { planned += 1 }
    key(essay, 35, "p")
    try checks.check("Plan works through the keyboard and through accessibility", planned == 1
        && essay.accessibilityCustomActions()?.contains { $0.name == "Planificar…" } == true)
    essay.onPlan = nil
    column.alertIgnore.performClick(nil)
    try checks.check("The risk notice's «Ignorar» reports", ignored == 1 && !column.alertIgnore.isHidden
                     && column.alertIgnore.frame.maxY < column.scroll.frame.minY)

    essay.checkbox!.performClick(nil)
    column.rows["mail"]!.checkbox!.performClick(nil)
    try checks.check("Checkbox completes; on a done task it reopens through an edit",
                     recorder.completed == ["essay"] && recorder.edits.count == 1 && recorder.edits[0].0 == "mail" && recorder.edits[0].1 == [.uncomplete])
    recorder.edits = []

    essay.start()
    column.rows["roadmap"]!.playButton.performClick(nil)
    try checks.check("▶ starts with the task id and no duration (the block is one hour)",
                     recorder.starts.map(\.0) == ["essay", "roadmap"] && recorder.starts.map(\.1) == [nil, nil])
    hover(column.rows["essay"]!, true)
    try checks.check("▶ appears on hover only", !essay.playButton.isHidden && column.rows["meeting"]!.playButton.isHidden)
    column.layoutSubtreeIfNeeded()
    try checks.check("▶ sits right of the title area, at the row's inset (no estimate column)", essay.rightWidth == 0
                     && essay.playButton.frame.maxX <= essay.bounds.width - TaskRowView.inset + 0.5
                     && essay.playButton.frame.minX > essay.textX && essay.playButton.frame.size == NSSize(width: 28, height: 28))
    hover(essay, false)
    // The hovered row grows and pushes the rest: a row that moves away from a still pointer gets no mouseExited.
    let meeting = column.rows["meeting"]!
    hover(meeting, true)
    TaskRowView.pointer = { _ in NSPoint(x: -500, y: -500) }
    meeting.updateTrackingAreas()
    try checks.check("A row that moved away from the pointer drops its hover and ▶", !meeting.hovered && meeting.playButton.isHidden)
    let pointerArea = meeting.trackingAreas.first { $0.owner as? TaskRowView === meeting && $0.options.contains(.inVisibleRect) }
    TaskRowView.pointer = { window in meeting.convert(NSPoint(x: meeting.bounds.midX, y: meeting.bounds.midY), to: nil) }
    hover(meeting, true); meeting.updateTrackingAreas()
    try checks.check("A row still under the pointer keeps its hover", meeting.hovered)
    let rowAreas = meeting.trackingAreas.filter { $0.owner as? TaskRowView === meeting }
    try checks.check("Scrolling keeps the row's single AppKit-managed visible tracking area",
                     rowAreas.count == 1 && rowAreas.first === pointerArea)
    hover(meeting, false); TaskRowView.pointer = { _ in nil }

    column.rows["roadmap"]!.keepButton!.performClick(nil)
    try checks.check("Conflict offers «Quedarme con esta»", recorder.kept == ["roadmap"] && column.rows["meeting"]!.keepButton == nil)

    let childrenHeight: CGFloat = 8 + 3 * 24 + 2 * 4, below = column.rows["meeting"]!.frame.minY >= essay.frame.maxY
    try checks.check("Subtasks show inside the row", essay.childBoxes.count == 3 && essay.frame.height == essay.preferredHeight
                     && essay.childrenHeight == childrenHeight && below)
    essay.childBoxes[1].performClick(nil); essay.childBoxes[0].performClick(nil)
    try checks.check("Subtask checkboxes complete or reopen the subtask", recorder.completed.last == "sources"
                     && recorder.edits.last?.0 == "outline" && recorder.edits.last?.1 == [.uncomplete])
    recorder.edits = []

    // Inline editing («Editores relajados», 21/12/2026): title, project and priority, no date; Intro saves the changed fields only.
    doubleClick(essay)
    guard let editor = essay.editor else { throw NSError(domain: "Double click opens the inline editor", code: 1) }
    try checks.check("Double click opens the editor (title, project, priority; no date) with the current values and focuses the title",
                     editor.title.stringValue == "Escribir el ensayo de historia económica" && editor.fields.count == 1
                     && editor.chosenPriority == essay.item.priority && editor.priority.title == TaskRowView.priorityTitle(essay.item.priority)
                     && !editor.project.isEnabled && window.firstResponder === editor.title.currentEditor())
    try checks.check("While editing, the checkbox and subtask boxes hide; the project chip keeps room for its name",
                     essay.checkbox?.isHidden == true && essay.childBoxes.allSatisfy(\.isHidden)
                     && editor.project.frame.width >= min(editor.project.intrinsicContentSize.width, 90))
    type(editor.title, "Escribir el ensayo")
    essay.choosePriority(2)
    try checks.check("Choosing a priority shows it on the flag chip before saving",
                     essay.editor?.priority.title == "P2" && essay.editor?.priority.mark == .flag(priority: 2) && recorder.edits.isEmpty)
    command(editor.title, #selector(NSResponder.insertNewline(_:)))
    try checks.check("Intro saves one change per edited field and closes the editor; the due stays as it was",
                     recorder.edits.count == 1 && recorder.edits[0].0 == "essay"
                     && recorder.edits[0].1 == [.setTitle("Escribir el ensayo"), .setPriority(2)]
                     && essay.editor == nil && window.firstResponder === essay)
    recorder.edits = []
    let flags = EditorChip.menu(TaskRowViewMenuProbe.priorityItems(essay))
    try checks.check("The flag's menu lists the four priorities with ⌘1–4 and ticks the chosen one",
                     flags.items.map(\.title) == ["Prioridad 1", "Prioridad 2", "Prioridad 3", "Sin prioridad"]
                     && flags.items.map(\.keyEquivalent) == ["1", "2", "3", "4"] && flags.items.allSatisfy { $0.keyEquivalentModifierMask == .command })

    key(essay, 36, "\r")
    type(essay.editor!.title, "Otro título")
    command(essay.editor!.title, #selector(NSResponder.cancelOperation(_:)))
    try checks.check("Intro on a focused row edits it; Esc cancels without changes", recorder.edits.isEmpty && essay.editor == nil)

    essay.beginEditing(); type(essay.editor!.title, "  ")
    command(essay.editor!.title, #selector(NSResponder.insertNewline(_:)))
    try checks.check("An empty title stays in the editor with an explanation",
                     essay.editor?.error == "El título no puede quedar vacío" && recorder.edits.isEmpty)
    type(essay.editor!.title, "Escribir el ensayo de historia económica")
    column.update(items: dayItems(), today: today, states: ["essay": .pending], context: column.context)
    try checks.check("A new input keeps the open editor (rows are reused by id)", column.rows["essay"] === essay && essay.editor != nil)
    command(essay.editor!.title, #selector(NSResponder.insertNewline(_:)))
    try checks.check("Intro without changes closes without a callback", essay.editor == nil && recorder.edits.isEmpty)

    essay.beginEditing()
    var refreshed = dayItems(); let at = refreshed.firstIndex { $0.id == "essay" }!
    refreshed[at].due = TaskDue(date: "2026-11-09", time: "10:30")
    column.update(items: refreshed, today: today, states: [:], context: column.context)
    type(essay.editor!.title, "Ensayo revisado")
    command(essay.editor!.title, #selector(NSResponder.insertNewline(_:)))
    try checks.check("A refresh during editing is not reverted: only the edited field is emitted",
                     recorder.edits.count == 1 && recorder.edits[0].1 == [.setTitle("Ensayo revisado")])
    recorder.edits.removeAll()
    column.update(items: dayItems(), today: today, states: [:], context: column.context)

    // The editor never traps: one line of chips and «Guardar» inside the card, esc cancels, a click outside saves.
    func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    let other = column.rows.values.first { $0 !== essay && !$0.item.completed }!
    essay.beginEditing()
    try checks.check("The editor shows the project, the flag and «Guardar» on one line inside the card", essay.editor.map { e in
        e.buttons.allSatisfy { !$0.isHidden && $0.superview === essay && essay.bounds.contains($0.frame) }
        && e.project.frame.maxX <= e.priority.frame.minX && e.priority.frame.maxX <= e.save.frame.minX
        && Set(e.buttons.map { $0.frame.minY }).count == 1 && e.title.frame.maxY <= e.save.frame.minY } == true)
    essay.beginEditing(); type(essay.editor!.title, "Ensayo por botón"); _ = essay.editor!.save.accessibilityPerformPress()
    try checks.check("«Guardar» saves like Intro", essay.editor == nil && recorder.edits.count == 1 && recorder.edits[0].1 == [.setTitle("Ensayo por botón")])
    recorder.edits.removeAll()
    essay.beginEditing(); type(essay.editor!.title, "Ensayo al salir")
    window.makeFirstResponder(essay.editor!.priority); settle()
    try checks.check("Moving between the editor's own controls keeps it open", essay.editor != nil && recorder.edits.isEmpty)
    window.makeFirstResponder(other); settle()
    try checks.check("Clicking another task saves the editor and leaves focus there",
                     essay.editor == nil && recorder.edits.count == 1 && recorder.edits[0].1 == [.setTitle("Ensayo al salir")] && window.firstResponder === other)
    recorder.edits.removeAll()
    essay.beginEditing(); type(essay.editor!.title, "  "); window.makeFirstResponder(other); settle()
    try checks.check("A wrong value on leaving shows the error, keeps the editor and does not pull focus back",
                     essay.editor?.error == "El título no puede quedar vacío" && recorder.edits.isEmpty && window.firstResponder === other
                     && essay.frame.height == essay.preferredHeight && essay.editor!.save.frame.minY > 54)
    essay.cancelEditing()
    essay.beginEditing()
    if let e = essay.editor {
        try checks.check("⇥ reaches the flag and «Guardar», then the title again (the project chip is information only)",
                         e.title.nextKeyView === e.priority && e.priority.nextKeyView === e.save && e.save.nextKeyView === e.title)
        window.makeFirstResponder(e.save); settle(); key(essay, 53, "\u{1b}")
        try checks.check("Esc on an editor control cancels it and leaves focus on the row", essay.editor == nil && recorder.edits.isEmpty
                         && window.firstResponder === essay)
    }
    recorder.edits.removeAll()
    column.update(items: dayItems(), today: today, states: [:], context: column.context)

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
                     && Set(column.rows.keys) == ["gift", "article"])
    try checks.check("Bandeja counts what is unsorted and what is not yet", column.load?.left == "2 sin ordenar" && column.load?.right == "5 en Todavía no"
                     && column.scroll.frame.minY == 16 + 29 + 12 + 24 + 12 && column.alertIgnore.isHidden)
    column.select(.later)
    try checks.check("Todavía no counts what has a day and what is parked", column.load?.left == "3 con día"
                     && column.load?.right == "2 en espera o Algún día" && Set(column.rows.keys) == ["gym", "slides", "later", "quote", "rust"])
    column.select(.all)
    try checks.check("Todo lists every open task without a load line", column.load == nil && column.rows.count == 13)
    column.select(.now)
    try checks.check("The notice sits under the load on Ahora", column.scroll.frame.minY > 16 + 29 + 12 + 24 + 12 + 60 && column.load?.right == "1 h libre")
    try checks.check("Only the Bandeja names its count", column.tabButtons[.now]!.title == "Ahora" && column.tabButtons[.inbox]!.title == "Bandeja · 2"
                     && column.tabButtons[.later]!.title == "Todavía no" && column.tabButtons[.all]!.title == "Todo"
                     && column.tabButtons[.now]!.accessibilityLabel() == "Ahora, 6 tareas" && column.tabButtons[.later]!.accessibilityValue() as? Int == 0)
    let tabFrames = TaskTab.allCases.map { column.tabButtons[$0]!.frame }
    try checks.check("The four tabs fit the tray side by side, each wide enough for its title",
                     zip(tabFrames, tabFrames.dropFirst()).allSatisfy { $0.maxX <= $1.minX } && tabFrames.last!.maxX <= column.bounds.width - 1 - TaskColumnView.padding
                     && TaskTab.allCases.allSatisfy { column.tabButtons[$0]!.frame.width >= column.style.width(column.tabButtons[$0]!.title, column.style.font(12, .semibold)) + 8 })
    column.emptyHint = "Conecta Todoist o Notion para ver tus tareas"
    try checks.check("Nothing connected: the hint instead of rows", column.rows.isEmpty && column.document.empty == "Conecta Todoist o Notion para ver tus tareas")
    try checks.check("Nothing connected without a settings action: no button", column.emptyAction.isHidden)
    var connected = 0
    column.onConnect = { connected += 1 }
    column.captureHint = "⌥Espacio para apuntar"
    column.layoutSubtreeIfNeeded()
    try checks.check("Nothing connected: «Abrir Ajustes» under the hint, and no capture line",
                     !column.emptyAction.isHidden && column.emptyAction.title == "Abrir Ajustes" && column.document.emptyDetail == nil
                     && column.emptyAction.accessibilityRole() == .button && column.emptyAction.frame.minY > column.document.emptyTop + 17)
    column.emptyAction.performClick(nil)
    try checks.check("«Abrir Ajustes» runs the connect action", connected == 1)
    column.emptyHint = nil
    let inboxOnly = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 600), today: today, calendar: calendar)
    inboxOnly.captureHint = "⌥Espacio para apuntar"
    inboxOnly.update(items: dayItems().filter { $0.due == nil }, today: today)
    inboxOnly.select(.now); inboxOnly.layoutSubtreeIfNeeded()
    let waiting = inboxOnly.openCount(.inbox)
    try checks.check("An empty Ahora says how to add a task and offers the Bandeja's tasks",
                     inboxOnly.openCount(.now) == 0 && waiting > 0 && inboxOnly.document.empty == "Nada para ahora"
                     && inboxOnly.document.emptyDetail == "⌥Espacio para apuntar"
                     && !inboxOnly.emptyAction.isHidden && inboxOnly.emptyAction.title == "Ver la bandeja · \(waiting)"
                     && inboxOnly.emptyAction.frame.minY >= inboxOnly.document.detailRect(width: 320).maxY)
    inboxOnly.emptyAction.performClick(nil)
    try checks.check("«Ver la bandeja» opens the Bandeja", inboxOnly.tab == .inbox && inboxOnly.emptyAction.isHidden)
    inboxOnly.update(items: [], today: today)
    try checks.check("An empty Bandeja reads as done, with the capture line and no button",
                     inboxOnly.document.empty == "Todo ordenado: la bandeja está vacía" && inboxOnly.document.emptyDetail == "⌥Espacio para apuntar"
                     && inboxOnly.emptyAction.isHidden && (inboxOnly.document.accessibilityChildren()?.count ?? 0) >= 2)

    try checks.check("Hidden fixture never activates the app", !window.isVisible && !NSApp.isActive)
}

func accessibilityChecks(_ checks: Checks) throws {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 360, height: 900), today: today, calendar: calendar)
    column.update(items: dayItems(), today: today, states: dayStates, context: TaskColumnContext(capacities: [.now: TaskCapacity(committedMinutes: 270, freeMinutes: 360)]))
    let window = host(column, dark: false)
    hover(column.rows["meeting"]!, true)
    column.layoutSubtreeIfNeeded()
    let buttons = descendants(column).compactMap { $0 as? TaskButton }.filter { !$0.isHidden }
    try checks.check("Every control has a VoiceOver label", !buttons.isEmpty && buttons.allSatisfy { !($0.accessibilityLabel() ?? "").isEmpty })
    for small in buttons where small.frame.width < 24 || small.frame.height < 24 { fputs("small: \(small.accessibilityLabel() ?? "") \(small.frame)\n", stderr) }
    try checks.check("Hit areas are at least 24 px", buttons.allSatisfy { $0.frame.width >= 24 && $0.frame.height >= 24 })
    let rows = Array(column.rows.values)
    try checks.check("Every row is a labelled element with actions; open ones can start", rows.allSatisfy {
        $0.isAccessibilityElement() && !($0.accessibilityLabel() ?? "").isEmpty && ($0.accessibilityCustomActions()?.map(\.name) ?? []).contains("Empezar") != $0.item.completed
    })
    let essay = column.rows["essay"]!
    try checks.check("Controls name their task", essay.checkbox?.accessibilityLabel() == "Completar «Escribir el ensayo de historia económica»"
                     && essay.playButton.accessibilityLabel() == "Empezar «Escribir el ensayo de historia económica»"
                     && essay.childBoxes[0].accessibilityLabel() == "Marcar como pendiente «Esquema»"
                     && column.rows["mail"]!.checkbox?.accessibilityRole() == .checkBox && column.rows["mail"]!.checkbox?.accessibilityValue() as? Int == 1)
    try checks.check("Capacity is announced", (column.accessibilityChildren() ?? []).contains {
        ($0 as? NSAccessibilityElement)?.accessibilityLabel() == "4 h 30 planificadas, 6 h libres" })
    let reading = (column.document.accessibilityChildren() ?? []).map { ($0 as? TaskRowView)?.item.id ?? ($0 as? NSAccessibilityElement)?.accessibilityLabel() ?? "?" }
    try checks.check("VoiceOver reads section titles in place", Array(reading.prefix(4)) == ["Atrasadas · 2", "invoice", "practice", "Después"])
    let ordered = column.orderedRows
    try checks.check("Rows never overlap", zip(ordered, ordered.dropFirst()).allSatisfy { $0.frame.maxY <= $1.frame.minY })
    _ = window
}

func tokenChecks(_ checks: Checks) throws {
    for (name, appearance) in [("light", NSAppearance(named: .aqua)!), ("dark", NSAppearance(named: .darkAqua)!)] {
        var failure: Error?
        appearance.performAsCurrentDrawingAppearance { do {
        let style = TaskStyle()
        let texts = [style.foreground, style.muted, style.danger, style.postponed]
        try checks.check("\(name): text ≥ 4.5:1 on background, hover, tray, notice and the task in progress", texts.allSatisfy {
            TaskStyle.contrast($0, style.background) >= 4.5 && TaskStyle.contrast($0, style.soft) >= 4.5 && TaskStyle.contrast($0, style.activeBackground) >= 4.5 }
            && TaskStyle.contrast(style.muted, style.tray) >= 4.5 && TaskStyle.contrast(style.foreground, style.alertBackground) >= 4.5
            && TaskStyle.contrast(style.active, style.activeBackground) >= 4.5)
        try checks.check("\(name): the start controls' accent glyph ≥ 4.5:1 on their quiet fill",
            TaskStyle.contrast(style.startGlyph, style.startFill) >= 4.5)
        let marks = [style.control, style.origin(.todoist), style.origin(personal), style.origin(budgy), style.origin(.notion(workspace: "CutMax", database: "x"))]
        try checks.check("\(name): checkbox ring and origin dots ≥ 3:1", marks.allSatisfy {
            TaskStyle.contrast($0, style.background) >= 3 && TaskStyle.contrast($0, style.soft) >= 3 })
        try checks.check("\(name): checks and the ▶ on a foreground fill ≥ 4.5:1, the selected tab stands on the tray",
            TaskStyle.contrast(style.onForeground, style.foreground) >= 4.5 && TaskStyle.contrast(style.foreground, style.pillBackground) >= 4.5)
        } catch { failure = error } }
        if let failure { throw failure }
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
    let day = paddedDay(3)
    column.update(items: day, today: today, states: dayStates); column.layoutSubtreeIfNeeded()
    let idleRow = column.rows["meeting-1"]!
    try checks.check("Idle rows defer hover-only play/more buttons until hovered or focused",
        idleRow.subviews.count == 1 && idleRow.subviews[0] === idleRow.checkbox
            && (idleRow.accessibilityCustomActions()?.map(\.name) ?? []).contains("Empezar"))
    hover(idleRow, true)
    try checks.check("Hovering an idle row materializes its play and more buttons",
        !idleRow.playButton.isHidden && !idleRow.moreButton.isHidden)
    hover(idleRow, false)
    var states = dayStates; states["essay-1"] = .pending
    let start = Date()
    column.update(items: day, today: today, states: states); column.layoutSubtreeIfNeeded(); column.display()
    let elapsed = Date().timeIntervalSince(start) * 1000
    fputs("update+layout+draw of \(day.count) tasks: \(String(format: "%.1f", elapsed)) ms\n", stderr)
    try checks.check("A refreshed day (\(day.count) tasks) lays out and draws under 16 ms", elapsed < 16)
    _ = window
}


/// The priority rows the editor's flag chip offers (read through the chip's own closure).
enum TaskRowViewMenuProbe {
    static func priorityItems(_ row: TaskRowView) -> [EditorChip.Item] {
        row.beginEditing(); defer { row.cancelEditing() }
        return row.editor?.priority.items?() ?? []
    }
}
