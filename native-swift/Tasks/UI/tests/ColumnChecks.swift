import AppKit
import TasksDomain
@testable import TasksUI

let projectList = ["Bazar", "Tienda", "Personal", "Universidad"].map { TaskProject(name: $0) }
let projectOf = ["invoice": "Tienda", "mail": "Tienda", "practice": "Universidad", "essay": "Universidad", "slides": "Universidad", "meeting": "Bazar",
                 "roadmap": "Bazar", "quote": "Bazar", "gestor": "Personal", "gym": "Personal", "gift": "Personal", "rust": "Personal"]

final class Recorder {
    var completed: [String] = [], edits: [(String, [TaskChange])] = [], starts: [String] = [], kept: [String] = []
    func attach(_ column: TaskColumnView) {
        column.onComplete = { self.completed.append($0) }
        column.onEdit = { self.edits.append(($0, $1)) }
        column.onStart = { self.starts.append($0) }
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


func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }

func columnChecks(_ checks: Checks) throws {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 900), today: today, calendar: calendar), recorder = Recorder()
    recorder.attach(column)
    var context = TaskColumnContext(activeID: "meeting")
    context.blocks = [TaskBlockOption(id: "b1", label: "Hoy 16:00 · Estudiar")]
    context.memos = [TaskMemo(id: "cumple", title: "Cumpleaños de Marta", day: "2026-11-12", daysLeft: 3, yearly: true)]
    column.projects = TaskProjects(list: projectList, of: projectOf)
    column.toggleParked()
    column.update(items: dayItems(), today: today, states: dayStates, context: context)
    let window = host(column), essay = column.rows["essay"]!, gift = column.rows["gift"]!

    // Views, not time: it says the same however busy the Mac is.
    window.displayIfNeeded()
    let built = column.rows.values.flatMap(\.subviews).filter { $0 is TaskButton }.map(\.subviews.count)
    try checks.check("A row's buttons are drawn, not built of views (\(built.reduce(0, +)) in \(built.count) buttons)", !built.isEmpty && built.allSatisfy { $0 == 0 })

    let bare = column.rows["gestor"]!, soon = column.rows["later"]!
    try checks.check("Every dated row shows its day (including today)",
        essay.shownDate == "hoy 9:30" && bare.shownDate == "hoy" && bare.dateText == "hoy" && !bare.dateButton.isHidden && bare.dateButton.accessibilityLabel()?.contains("hoy") == true && soon.shownDate == soon.dateText)
    window.makeFirstResponder(bare)
    column.update(items: dayItems(), today: calendar.date(byAdding: .day, value: 1, to: today)!, states: dayStates, context: context)
    try checks.check("Midnight: the task with the keyboard updates its day and keeps focus", window.firstResponder === bare && column.rows["gestor"] === bare
        && column.listing.sections.contains { $0.title == "Siguiente" && ids($0).contains("gestor") } && bare.shownDate == "de ayer"
        && column.rows["practice"]?.dateButton.title == "del domingo")
    window.makeFirstResponder(nil); column.update(items: dayItems(), today: today, states: dayStates, context: context)
    let read = (column.document.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
    let headings = read.filter { $0.accessibilityRole()?.rawValue == "AXHeading" }.compactMap { $0.accessibilityLabel() }, titles = column.listing.sections.filter { $0.kind != .parked }.compactMap(\.title)
    try checks.check("The groups' names are headings, in their place (\(headings) for \(titles))", titles.contains("Con fecha") && Array(headings.prefix(titles.count)) == titles)
    try checks.check("Under the title, project and origin; the project's workspace is not said twice", essay.look.meta == ["Universidad", "Todoist"] && column.rows["roadmap"]!.look.meta == ["Bazar", "Notion"]
        && column.rows["article"]!.look.meta == ["Lecturas", "Notion"] && column.rows["later"]!.look.meta == ["Todoist"])
    let spoken = (essay.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityProtocol }.first { $0.accessibilityRole() == .checkBox }
    try checks.check("VoiceOver reads what the circle does, not its picture", spoken?.accessibilityLabel() == "Completar «\(essay.item.title)»"
        && spoken?.accessibilityValue() as? Int == 0 && column.newTask.accessibilityRole() == .button)
    essay.checkbox.performClick(nil); column.rows["mail"]!.checkbox.performClick(nil)
    try checks.check("The circle completes; on a done task it reopens", recorder.completed == ["essay"] && recorder.edits.map(\.1) == [[.uncomplete]])
    essay.childBoxes[1].performClick(nil); essay.childBoxes[0].performClick(nil)
    try checks.check("So do the subtasks', inside the row", recorder.completed.last == "sources" && recorder.edits.last?.0 == "outline" && essay.childBoxes.count == 3)
    column.rows["roadmap"]!.keepButton?.performClick(nil)
    try checks.check("A conflict offers «Quedarme con esta»", recorder.kept == ["roadmap"] && column.rows["gestor"]!.keepButton == nil)

    var linked = dayItems(), links: [String] = []
    linked[linked.firstIndex { $0.id == "later" }!].notes = "Mirar talla\nhttps://tienda.es/bufanda"
    column.onOpenLink = { links.append($0) }
    column.update(items: linked, today: today, states: dayStates, context: context); column.layoutSubtreeIfNeeded()
    let withLink = column.rows["later"]!, open = withLink.openButton
    open?.performClick(nil); key(withLink, 31, "o")
    try checks.check("«Abrir» shows only on a task with a link, and by click or O", links == ["later", "later"] && open?.toolTip == "tienda.es" && column.rows.values.filter { $0.openButton != nil }.count == 1)
    hover(withLink, true); column.layoutSubtreeIfNeeded()
    try checks.check("…never under ▶ and «⋯»", open!.frame.maxX <= withLink.moreButton.frame.minX && open!.frame.minX >= TaskRowView.textX)
    hover(withLink, false); column.update(items: dayItems(), today: today, states: dayStates, context: context)
    try checks.check("An idle row keeps no hover buttons", gift.subviews.filter { !$0.isHidden }.count == 1 && gift.subviews.count == 2)
    hover(gift, true); column.layoutSubtreeIfNeeded()
    try checks.check("Hover shows ▶, «⋯» and where to put a date, side by side inside the row", !gift.playButton.isHidden && !gift.moreButton.isHidden && !gift.dateButton.isHidden
        && gift.moreButton.frame.maxX <= gift.playButton.frame.minX && !gift.dateButton.frame.intersects(gift.playButton.frame)
        && [gift.playButton, gift.moreButton, gift.dateButton].allSatisfy { gift.bounds.contains($0.frame) })
    if let dated = column.orderedRows.first(where: { !$0.item.completed && $0.dateWidth > 0 && $0.titleLines.count == 1 && !$0.look.placeholder }) {
        hover(dated, true); column.layoutSubtreeIfNeeded()
        let edge = NSPoint(x: dated.dateButton.frame.maxX - 8, y: dated.dateButton.frame.maxY - 1)
        try checks.check("The whole date answers for the date, down to its edge over ▶", dated.hitTest(dated.convert(edge, to: dated.superview)) === dated.dateButton && dated.dateButton.frame.height >= 24)
        hover(dated, false)
    }
    gift.playButton.performClick(nil)
    try checks.check("▶ starts the task", recorder.starts == ["gift"])
    TaskRowView.pointer = { _ in NSPoint(x: -500, y: -500) }
    gift.updateTrackingAreas()
    try checks.check("A row that moved away from a still pointer drops its hover", !gift.hovered && gift.playButton.isHidden)
    TaskRowView.pointer = { _ in nil }

    // Dates, from the row's own menu.
    func pick(_ title: String, _ row: TaskRowView) { (row.dateItems().first { $0.title.hasPrefix(title) } as! TaskMenuAction).runAction() }
    recorder.edits = []
    pick("Mañana", gift); pick("Quitar fecha", essay)
    try checks.check("Choosing a day writes it; «Quitar» takes it off (\(recorder.edits))", recorder.edits.map(\.1) == [[.setDue(TaskDue(date: "2026-11-10"))], [.setDue(nil)]])
    let menu = gift.rowMenu()
    try checks.check("The row's menu has the date and the blocks as submenus", menu.items.first { $0.title == "Fecha" }?.submenu?.items.first?.title.hasPrefix("Hoy") == true
        && menu.items.first { $0.title == "Añadir a un bloque" }?.submenu?.items.map(\.title) == ["Hoy 16:00 · Estudiar"])
    column.keepsDates = { $0 != bazar }
    try checks.check("A board without dates says so and VoiceOver is not offered them", column.rows["roadmap"]!.dateItems().count == 1
        && column.rows["roadmap"]!.accessibilityCustomActions()?.contains { $0.name.hasPrefix("Fecha") } == false && gift.accessibilityCustomActions()?.contains { $0.name == "Fecha: Lunes" } == true)

    // Keyboard.
    window.makeFirstResponder(essay); key(essay, 49, " "); key(essay, 125, "")
    try checks.check("Space completes; ↓ goes to the next row", recorder.completed.last == "essay" && window.firstResponder === column.rows["invoice"])
    recorder.edits = []; window.makeFirstResponder(gift)
    key(gift, 0, "a"); key(gift, 51, "\u{7f}")
    try checks.check("A sends it to «Algún día», ⌫ deletes it", recorder.edits.map(\.1) == [[.setLabel(TaskLabels.someday, add: true)], [.delete]])
    var captures = 0; column.onNewTask = { captures += 1 }
    key(gift, 45, "n"); column.newTask.performClick(nil)
    try checks.check("N and «Nueva tarea» open the one field", captures == 2)
    try checks.check("A drag carries the task's id and title", gift.pasteboardItem().string(forType: TasksUI.dragType) == "gift" && gift.pasteboardItem().string(forType: .string) == gift.item.title)

    // «Que no se te olvide».
    var opened: [String] = []; column.onOpen = { opened.append($0) }; recorder.edits = []
    let memo = column.memoRows[0]
    _ = memo.accessibilityPerformPress(); key(memo, 51, "\u{7f}")
    try checks.check("Memos close the list: they open in their origin and can be deleted", memo.when == "en 3 días" && opened == ["cumple"] && recorder.edits.map(\.1) == [[.delete]]
        && column.rows.values.allSatisfy { $0.frame.maxY < memo.frame.minY })

    try checks.check("A birthday comes back every year: it has no circle", memo.checkbox == nil && memo.menu(for: NSApp.currentEvent ?? NSEvent())?.items.map(\.title) == ["Abrir", "Eliminar"])
    context.memos = [TaskMemo(id: "gym", title: "Entregar la memoria", day: "2026-11-10", daysLeft: 1), TaskMemo(id: "seguro", title: "Renovar el seguro", day: "2026-11-11", daysLeft: 2), context.memos[0]]
    func show(_ states: [String: TaskMemoState]) { context.memoStates = states; column.update(items: dayItems(), today: today, states: dayStates, context: context) }
    var asked: [String] = []; column.onCompleteMemo = { asked.append($0) }; recorder.edits = []; opened = []
    show([:])
    let delivery = column.memoRows[0], other = column.memoRows[1]
    func ticked(_ row: TaskMemoRow) -> Bool { row.checkbox?.accessibilityValue() as? Int == 1 }
    delivery.checkbox?.performClick(nil); let alone = ticked(delivery)
    show(["gym": .saving]); delivery.checkbox?.performClick(nil); key(delivery, 49, " ")
    try checks.check("A delivery's circle asks once and shows only what became of it; it never deletes nor opens", !alone && ticked(delivery) && asked == ["gym"] && recorder.edits.isEmpty && opened.isEmpty)
    show(["gym": .refused("Todoist no lo admite")]); let refused = !ticked(delivery) && delivery.toolTip == "Entregar la memoria\nTodoist no lo admite"
    key(delivery, 49, " ")
    try checks.check("Refused, it is open, says why and can be asked again, with Space too", refused && asked == ["gym", "gym"])
    show(["gym": .waiting, "seguro": .saving]); window.makeFirstResponder(other)
    let waiting = ticked(delivery) && delivery.toolTip?.contains("Pendiente") == true
    context.memos.removeFirst(); show(["seguro": .saving])
    try checks.check("One leaving takes neither the circle nor the keyboard from the next", waiting && column.memoRows.first === other && ticked(other) && window.firstResponder === other && delivery.superview == nil)

    // The project filter, at the foot.
    var filters: [Set<String>] = [], adding = false; column.onFilterProjects = { filters.append($0) }
    func filter(_ title: String) { let item = column.filterMenu(adding: { adding }).items.first { $0.title == title } as! TaskMenuAction; item.runAction() }
    filter("Bazar"); adding = true; filter("Universidad"); adding = false
    try checks.check("The filter keeps one project; ⌘ adds another", filters == [["Bazar"], ["Bazar", "Universidad"]] && column.filterButton.title == "Bazar y Universidad"
        && Set(column.listing.sections.flatMap(ids)).isSubset(of: ["meeting", "roadmap", "practice", "essay", "slides", "quote"]))
    try checks.check("A located task shows even if the filter hides it, until Esc", column.reveal("gift") && column.listing.sections.first?.title == "Fuera del filtro · Esc para volver"
        && window.firstResponder === column.rows["gift"])
    column.clearResult(); filter("Todo")
    try checks.check("«Todo» shows every project again", column.projects.filter.isEmpty && column.filterButton.title == "Todo" && column.rows["gift"] != nil)
    column.parkedToggle.handler(); let folded = column.rows["quote"] == nil && column.parkedToggle.accessibilityLabel() == "Más tarde · 5, plegado"
    column.parkedToggle.handler()
    try checks.check("«Más tarde» folds and unfolds in place", folded && column.rows["quote"] != nil && column.parkedToggle.accessibilityLabel() == "Más tarde · 5, desplegado")

    column.layoutSubtreeIfNeeded()
    let ordered = column.orderedRows, shown = descendants(column).compactMap { $0 as? TaskButton }.filter { !$0.isHidden }
    try checks.check("Rows never overlap nor leave the column", zip(ordered, ordered.dropFirst()).allSatisfy { $0.frame.maxY <= $1.frame.minY } && ordered.allSatisfy { column.document.bounds.contains($0.frame) })
    let small = shown.filter { $0.frame.width < 24 || $0.frame.height < 24 }.map { "\($0.accessibilityLabel() ?? "") \($0.frame)" }
    try checks.check("Every control has a VoiceOver label and at least 24 px \(small)", shown.allSatisfy { !($0.accessibilityLabel() ?? "").isEmpty && $0.frame.width >= 24 && $0.frame.height >= 24 })

    var connected = 0; column.onConnect = { connected += 1 }
    column.emptyHint = "Conecta Todoist o Notion para ver tus tareas"; column.emptyAction.performClick(nil)
    try checks.check("Nothing connected: the hint and «Abrir Ajustes» instead of rows", column.rows.isEmpty && column.memoRows.isEmpty && column.document.empty == column.emptyHint
        && !column.emptyAction.isHidden && connected == 1 && column.newTask.isHidden)
    column.emptyHint = nil; column.captureHint = "⌥Espacio para apuntar"; column.update(items: [], today: today)
    try checks.check("An empty list says how to add a task", column.document.empty == "Nada pendiente" && column.document.emptyDetail == "⌥Espacio para apuntar" && column.emptyAction.isHidden)
    try checks.check("Hidden fixture never activates the app", !window.isVisible && !NSApp.isActive)
}

/// «¿Qué haces a las 13:00?».
func fillingChecks(_ checks: Checks) throws {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 900), today: today, calendar: calendar), recorder = Recorder()
    recorder.attach(column)
    var picked: [String] = [], cancelled = 0; column.onPick = { picked.append($0) }; column.onCancelFilling = { cancelled += 1 }
    column.update(items: dayItems(), today: today)
    let window = host(column)
    column.filling = calendar.date(bySettingHour: 13, minute: 0, second: 0, of: today)
    let first = column.orderedRows[0]
    try checks.check("The heading asks, and one suggestion goes first with its reason", (column.accessibilityChildren()?.first as? NSAccessibilityElement)?.accessibilityLabel() == "¿Qué haces a las 13:00?"
        && first.item.id == "invoice" && first.metaText == "Lo primero, era para el viernes" && first.look.highlight?.hour == 13 && column.orderedIDs.filter { $0 == "invoice" }.count == 1
        && column.orderedRows.dropFirst().allSatisfy { $0.look.highlight == nil })
    _ = first.accessibilityCustomActions()?.first { $0.name == "Añadir al bloque" }?.handler?()
    let gift = column.rows["gift"]!
    window.makeFirstResponder(gift); key(gift, 36, "\r")
    try checks.check("A click or ↵ toggles the task for the block and opens nothing", picked == ["invoice", "gift"] && gift.editor == nil && column.detail == nil && !gift.showsPlay)
    first.checkbox.performClick(nil)
    try checks.check("Its square checkbox toggles it too and never marks it done", picked == ["invoice", "gift", "invoice"] && recorder.completed.isEmpty && recorder.edits.isEmpty)
    // Every part of a row answers: its checkbox by keyboard and VoiceOver, its date and its subtasks' circles.
    let parent = column.orderedRows.first { !$0.childBoxes.isEmpty }!
    picked = []; key(gift, 49, " "); _ = gift.accessibilityCustomActions()?.first?.handler?(); gift.dateButton.performClick(nil); parent.childBoxes[0].performClick(nil)
    try checks.check("Space, VoiceOver, the date and a subtask's circle toggle the row too, and nothing is done (\(picked))",
        picked == ["gift", "gift", "gift", parent.item.id] && recorder.completed.isEmpty && recorder.edits.isEmpty && gift.accessibilityCustomActions()?.count == 1)
    // VoiceOver hears the checkbox as a checkBox and the rest as toggle buttons, also after hover.
    parent.hovered = true; parent.hovered = false
    let restButtons: [TaskButton] = [parent.dateButton] + parent.childBoxes
    try checks.check("The checkbox is a checkBox with its help, and the date/subtasks say they add to the block",
        parent.checkbox.accessibilityRole() == .checkBox && parent.checkbox.accessibilityHelp() == "Se añadirá al bloque"
        && restButtons.allSatisfy { $0.accessibilityLabel() == "Añadir «\(parent.item.title)» al bloque" && $0.accessibilityRole() == .button })
    // Composing controls: duration pills (hiding those that do not fit) and explicit Poner/Empezar button.
    var durationAsked = 0, committed = 0
    column.onComposeDuration = { durationAsked = $0 }; column.onComposeCommit = { committed += 1 }
    let start = calendar.date(bySettingHour: 13, minute: 0, second: 0, of: today)!
    column.composing = TaskBlockComposition(start: start, end: start.addingTimeInterval(3600), limit: start.addingTimeInterval(5400), tasks: ["invoice", "gift"], starts: false)
    try checks.check("Composing shows fitting duration pills (hiding those that do not fit) and «Poner bloque»",
        column.composeDurationPills.count == 5 && !column.composeDurationPills[2].isHidden && column.composeDurationPills[3].isHidden
        && column.composeCommit.title == "Poner bloque")
    column.composeDurationPills[2].performClick(nil); column.composeCommit.performClick(nil)
    try checks.check("Duration pill and «Poner» invoke their callbacks", durationAsked == 90 && committed == 1)
    column.composing = TaskBlockComposition(start: start, end: start.addingTimeInterval(3600), limit: start.addingTimeInterval(7200), tasks: [], starts: false)
    column.update(items: dayItems().filter { $0.id != "invoice" }, today: today)
    try checks.check("Then the next one is suggested", column.orderedRows.first?.metaText == "Lo primero, era para ayer")
    column.update(items: dayItems().filter { $0.due == nil }, today: today)
    try checks.check("With no near date there is no suggestion", column.listing.sections.first?.kind == .pending && column.listing.sections.first?.title == nil)
    key(column.rows["gift"]!, 53, "\u{1b}")
    window.makeFirstResponder(column.rows["gift"]!); picked = []
    let asking = column.taskMenu().items.filter { !$0.isSeparatorItem }
    (asking.last as? TaskMenuAction)?.runAction()
    try checks.check("«Tarea» offers only to add/remove from the block, and does it", asking.map(\.title) == ["Nueva tarea", "Añadir al bloque"] && picked == ["gift"] && recorder.completed.isEmpty)
    column.filling = nil
    try checks.check("Esc leaves the gap and the list is itself again", cancelled == 1 && column.rows["gift"]?.look.filling == false)
    column.update(items: dayItems(), today: today)
    let again = column.orderedRows.first { !$0.childBoxes.isEmpty }!
    try checks.check("…and to VoiceOver a box and a menu again", again.checkbox.accessibilityRole() == .checkBox && again.childBoxes[0].accessibilityRole() == .checkBox
        && again.dateButton.accessibilityRole() == .popUpButton && again.childBoxes[0].accessibilityLabel()?.hasPrefix("Poner") == false)
    column.update(items: dayItems(), today: today); window.makeFirstResponder(column.rows["gift"]!)
    let usual = column.taskMenu().items; (usual.first { $0.title == "Completar" } as? TaskMenuAction)?.runAction()
    try checks.check("…and «Tarea» completes it again", recorder.completed == ["gift"] && usual.contains { $0.title == "Fecha…" })
}

func editorChecks(_ root: URL, _ checks: Checks) throws {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 900), today: today, calendar: calendar), recorder = Recorder()
    recorder.attach(column)
    column.toggleParked()
    column.update(items: dayItems(), today: today)
    let window = host(column), essay = column.rows["essay"]!, other = column.rows["gift"]!
    func enter() { command(essay.editor!.title, #selector(NSResponder.insertNewline(_:))) }
    func written() -> [[TaskChange]] { defer { recorder.edits = [] }; return recorder.edits.map(\.1) }

    doubleClick(essay)
    guard let editor = essay.editor else { throw NSError(domain: "Double click opens the editor", code: 1) }
    try checks.check("Double click edits in place: title, project, date and priority inside the card, the title focused", editor.title.stringValue == essay.item.title && editor.date.title == "Hoy"
        && editor.priority.title == "P1" && !editor.project.isEnabled && window.firstResponder === editor.title.currentEditor()
        && editor.controls.allSatisfy { essay.bounds.contains($0.frame) } && editor.project.frame.maxX <= editor.date.frame.minX && essay.checkbox.isHidden)
    type(editor.title, "Escribir el ensayo"); editor.choosePriority(2)
    editor.dateItems().first { $0.title == "Viernes" }?.action()
    try checks.check("Nothing is written before «Guardar»", recorder.edits.isEmpty && editor.date.title == "Viernes" && editor.priority.title == "P2")
    enter()
    try checks.check("Intro writes one change per field, the date with its hour", written() == [[.setTitle("Escribir el ensayo"), .setDue(TaskDue(date: "2026-11-13", time: "09:30")), .setPriority(2)]]
        && essay.editor == nil && window.firstResponder === essay)

    essay.beginEditing(); type(essay.editor!.title, "Otro"); command(essay.editor!.title, #selector(NSResponder.cancelOperation(_:)))
    essay.beginEditing(); enter()
    try checks.check("Esc cancels, and Intro without changes writes nothing", essay.editor == nil && written().isEmpty)
    essay.beginEditing(); type(essay.editor!.title, "  "); enter()
    try checks.check("An empty title stays in the editor and says why", essay.editor?.error == "Ponle un título" && written().isEmpty)
    var refreshed = dayItems(); refreshed[refreshed.firstIndex { $0.id == "essay" }!].due = TaskDue(date: "2026-11-20")
    column.update(items: refreshed, today: today)
    type(essay.editor!.title, "Ensayo revisado"); enter()
    try checks.check("A refresh while editing is not reverted: only the edited field is written", written() == [[.setTitle("Ensayo revisado")]])
    essay.beginEditing(); type(essay.editor!.title, "Ensayo al salir")
    window.makeFirstResponder(essay.editor!.date); settle()
    try checks.check("Moving between its controls keeps it open", essay.editor != nil && recorder.edits.isEmpty)
    window.makeFirstResponder(other); settle()
    try checks.check("Leaving it saves and does not pull focus back", essay.editor == nil && written() == [[.setTitle("Ensayo al salir")]] && window.firstResponder === other)
    let sites = [TaskPlace(project: TaskProject(name: "Universidad"), detail: "Todoist", origin: .todoist, place: "p1"), TaskPlace(project: TaskProject(name: "Proyecto Bazar"), detail: "Notion", origin: bazar, place: "Tienda")]
    column.projects = TaskProjects(list: projectList, of: projectOf); column.places = { _ in sites }; column.update(items: dayItems(), today: today)
    essay.beginEditing(); let chip = essay.editor!
    try checks.check("The project can be chosen, the one it is in ticked", chip.project.isEnabled && chip.project.title == "Universidad" && chip.projectItems().map(\.on) == [true, false] && chip.projectItems().map(\.detail) == ["Todoist", "Notion"])
    type(chip.title, "Ensayo de tienda"); chip.projectItems()[1].action(); essay.layoutSubtreeIfNeeded()
    try checks.check("…its name whole and nothing over anything", chip.project.title == "Proyecto Bazar" && chip.project.frame.width >= chip.project.intrinsicContentSize.width
        && chip.controls.allSatisfy { essay.bounds.contains($0.frame) } && !chip.controls.enumerated().contains { a in chip.controls.enumerated().contains { a.offset < $0.offset && a.element.frame.intersects($0.element.frame) } })
    try snapshot(essay, root.appendingPathComponent("editor-proyecto.png"))
    chip.save.performClick(nil)
    try checks.check("…and it is written last, where it goes", written() == [[.setTitle("Ensayo de tienda"), .move(to: bazar, place: "Tienda")]])
    essay.beginEditing(); essay.editor!.projectItems()[1].action(); essay.editor!.projectItems()[0].action(); enter()
    try checks.check("Back to the one it was in, nothing is written", written().isEmpty)
    column.places = { _ in [] }
    column.keepsDates = { _ in false }; essay.beginEditing()
    try checks.check("Where dates cannot be kept the chip says so", essay.editor?.date.isEnabled == false && essay.editor?.date.toolTip?.contains("no guarda fechas") == true)
    essay.endEditing()
    column.keepsDates = { _ in true }; essay.beginEditing(); type(essay.editor!.title, "Ensayo sin fila"); column.update(items: dayItems().filter { $0.id != "essay" }, today: today); settle()
    try checks.check("Its row gone from the list, what was written is saved", written() == [[.setTitle("Ensayo sin fila")]])
    column.update(items: dayItems(), today: today); let again = column.rows["essay"]!
    again.beginEditing(); type(again.editor!.title, "Ensayo al cerrar"); NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
    try checks.check("⌘Q with it open saves it there and then", written() == [[.setTitle("Ensayo al cerrar")]])
}

func tokenChecks(_ checks: Checks) throws {
    for name in [NSAppearance.Name.aqua, .darkAqua] {
        var weak: [String] = []
        NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
            let style = TaskStyle()
            for (text, color) in ["ink": style.foreground, "muted": style.muted, "overdue": style.overdue, "today": style.dueToday, "danger": style.danger, "active": style.active] {
                for back in [style.background, style.soft, Theme.canvas] where TaskStyle.contrast(color, back) < 4.5 { weak.append(text) }
            }
            if TaskStyle.contrast(style.control, style.background) < 3 { weak.append("circle") }
            if TaskStyle.contrast(style.onForeground, style.foreground) < 4.5 { weak.append("▶") }
            for hour in stride(from: 8.0, through: 24, by: 0.5) where TaskStyle.contrast(style.inkOnHour(hour), style.hour(hour)) < 4.5 { weak.append("hour \(hour)") }
        }
        try checks.check("\(name.rawValue): text ≥ 4.5:1, circles ≥ 3:1, at any hour (\(weak))", weak.isEmpty)
    }
    let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let sources = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)!.compactMap { $0 as? URL }
        .filter { $0.pathExtension == "swift" && !$0.path.contains("/tests/") && $0.lastPathComponent != "TaskStyle.swift" }
    let literal = try sources.filter { try String(contentsOf: $0, encoding: .utf8).range(of: #"NSColor\(|srgbRed|\.systemRed"#, options: .regularExpression) != nil }
    try checks.check("Colours come only from TaskStyle (\(literal.map(\.lastPathComponent)))", sources.count >= 4 && literal.isEmpty)
}

func performanceChecks(_ checks: Checks) throws {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 360, height: 800), today: today, calendar: calendar), window = host(column), day = paddedDay(3)
    column.update(items: day, today: today, states: dayStates); column.layoutSubtreeIfNeeded()
    var states = dayStates; states["essay-1"] = .pending
    let start = Date()
    column.update(items: day, today: today, states: states); column.layoutSubtreeIfNeeded(); column.display()
    let elapsed = Date().timeIntervalSince(start) * 1000
    try checks.check("A refreshed day (\(day.count) tasks) lays out and draws under 16 ms (\(String(format: "%.1f", elapsed)))", inTime(elapsed, under: 16))
    _ = window
}

/// A drag over the column, as AppKit tells it.
private final class Drag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard.withUniqueName()
    let draggingDestinationWindow: NSWindow?, draggingLocation: NSPoint
    init(_ id: String, _ window: NSWindow, _ at: NSPoint) { draggingDestinationWindow = window; draggingLocation = at; super.init(); draggingPasteboard.setString(id, forType: TasksUI.dragType) }
    deinit { draggingPasteboard.releaseGlobally() }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .generic] }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation = NSDraggingFormation.default, animatesToDestination = false, numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}

/// The board: where each task stands, and putting it somewhere else.
func boardChecks(_ checks: Checks) throws {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 1100, height: 800), today: today, calendar: calendar)
    var placed: [(String, TaskBucket, String?)] = [], paused = 0
    column.onPlace = { placed.append(($0, $1, $2)) }; column.onPause = { paused += 1 }
    column.board = true; column.heading = "Tareas"
    var context = TaskColumnContext(activeID: "meeting"); context.running = ["meeting"]; context.worked = ["essay": 80, "meeting": 10]; context.placed = ["later": .next]
    column.update(items: dayItems(), today: today, context: context); column.clock = "42:10"
    let window = host(column)
    func x(_ id: String) -> CGFloat { column.rows[id]!.frame.minX }
    let rows = column.orderedRows
    try checks.check("Board: three columns side by side, nothing folded, and no row over another", x("essay") < x("meeting") && x("meeting") < x("gym") && x("gym") == x("rust") && column.rows["quote"] != nil && column.parkedToggle.isHidden
        && rows.allSatisfy { a in column.document.bounds.contains(a.frame) && rows.allSatisfy { $0 === a || !$0.frame.intersects(a.frame) } })
    let running = column.rows["meeting"]!
    running.pauseButton?.performClick(nil)
    try checks.check("Board: the task in progress says what is left and pauses there; the rest, what was worked", running.clock == "42:10" && paused == 1 && column.rows["essay"]!.pauseButton == nil
        && column.rows["essay"]!.metaText == "Universidad · 1 h 20" && running.metaText == "Producto")
    try checks.check("Board: a day ahead among the next ones is when it is due", column.rows["later"]!.shownDate == "vence 20 nov" && column.rows["gym"]!.shownDate == "mañana 8:00" && column.rows["essay"]!.shownDate == "hoy 9:30")
    column.drop("essay", on: .doing, at: .zero); column.rows["essay"]!.perform(.doing); column.rows["gym"]!.perform(.next)
    try checks.check("Board: dropped, or from its menu, a task goes where he says", placed.map(\.0) == ["essay", "essay", "gym"] && placed.map(\.1) == [.doing, .doing, .next])
    func over(_ bucket: TaskBucket, _ id: String) -> Drag {
        let zone = column.document.zones.first { $0.bucket == bucket }!.rect
        return Drag(id, window, column.document.convert(NSPoint(x: zone.midX, y: zone.minY + 20), to: nil))
    }
    placed = []
    let there = over(.someday, "essay"), home = over(.next, "essay")
    let lights = column.draggingEntered(there) == .generic && column.document.over == .someday, refuses = column.draggingUpdated(home) == [] && column.document.over == nil
    try checks.check("Board: dragged over a place it lights up, and its own does not take it", lights && refuses && !column.performDragOperation(home) && placed.isEmpty)
    try checks.check("Board: let go there, it goes there", column.performDragOperation(there) && placed.map(\.0) == ["essay"] && placed.map(\.1) == [.someday] && column.document.over == nil)
    let days = column.dayItems(dayItems().first { $0.id == "gift" }!, at: .zero)
    (days.first as? TaskMenuAction)?.runAction()
    try checks.check("Board: «Con fecha» asks for a day to come, never today's", days.map(\.title) == ["Mañana", "Viernes", "Lunes", "Elegir día…"] && placed.last?.0 == "gift" && placed.last?.1 == .dated && placed.last?.2 == "2026-11-10")
    try checks.check("Board: every place takes what is dropped, down to the foot in the first two", column.document.zones.map(\.bucket) == [.next, .doing, .waiting, .dated, .someday]
        && column.document.zones[1].rect.maxY == column.document.frame.height && zip(column.document.zones, column.document.zones.dropFirst()).allSatisfy { !$0.rect.intersects($1.rect.insetBy(dx: 0, dy: 1)) })
    window.makeFirstResponder(column.rows["essay"]!); key(column.rows["essay"]!, 124, "")
    try checks.check("Board: → goes to the next column", window.firstResponder === running)
    column.filling = calendar.date(bySettingHour: 13, minute: 0, second: 0, of: today)
    try checks.check("Board: choosing for an hour goes back to the one list", !column.boardShown && column.rows["essay"]!.frame.minX == column.rows["gift"]!.frame.minX)
}

/// The column as the organizer shows it (320 px, on its canvas), dark as the app is.
func visualChecks(_ root: URL, _ checks: Checks) throws {
    func render(_ name: String, width: CGFloat = 320, _ prepare: (TaskColumnView) -> Void = { _ in }) throws {
        let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: width, height: 820), today: today, calendar: calendar)
        column.surface = Theme.canvas; column.heading = "Lunes 9"; column.subheading = "noviembre"
        column.projects = TaskProjects(list: projectList, of: projectOf)
        var context = TaskColumnContext()
        context.memos = [TaskMemo(id: "c", title: "Cumpleaños de Marta", day: "2026-11-12", daysLeft: 3, yearly: true), TaskMemo(id: "s", title: "Renovar el seguro del coche", day: "2026-12-04", daysLeft: 25)]
        column.update(items: dayItems(), today: today, context: context)
        let window = host(column); window.appearance = NSAppearance(named: .darkAqua)
        prepare(column)
        try snapshot(column, root.appendingPathComponent("tasks-\(name).png"))
        try checks.check("\(name): titles take two lines at most and footer ends before the date", column.rows.values.allSatisfy { $0.titleLines.count <= 2 && $0.metaBefore($0.dateButton) })
    }
    try render("dark"); try render("dark-280", width: 280)
    try render("dark-end") { $0.position = 9999 }
    try render("dark-hover") { hover($0.rows["roadmap"]!, true); $0.window?.makeFirstResponder($0.rows["gestor"]!); settle() }
    try render("dark-link") { column in
        var items = dayItems()
        for index in items.indices where ["invoice", "essay", "gestor", "slides"].contains(items[index].id) { items[index].notes = "https://github.com/a" }
        column.update(items: items, today: today); hover(column.rows["essay"]!, true); settle()
    }
    try render("dark-states") { column in
        var busy = TaskColumnContext(activeID: "meeting"); busy.running = ["meeting", "gestor"]
        column.update(items: dayItems(), today: today, states: dayStates, context: busy)
    }
    try render("dark-filling") { $0.filling = calendar.date(bySettingHour: 13, minute: 0, second: 0, of: today) }
    func board(_ name: String, _ width: CGFloat, items: [TaskItem] = dayItems()) throws {
        try render(name, width: width) { column in
            column.board = true; column.heading = "Tareas"; column.subheading = nil; column.clock = "42:10"
            var context = TaskColumnContext(activeID: "meeting"); context.running = ["meeting"]; context.started = ["roadmap"]; context.worked = ["roadmap": 50]; context.placed = ["later": .next]
            column.update(items: items, today: today, context: context)
        }
    }
    try board("board", 1384); try board("board-960", 904); try board("board-empty", 1104, items: [])
    try render("dark-edit") { $0.rows["practice"]!.beginEditing() }
}

private extension TaskRowView {
    func metaBefore(_ button: NSView) -> Bool {
        Self.textX + textWidth <= bounds.width - Self.trailing + 0.5 && (button.isHidden || metaX + metaWidth <= button.frame.minX + 6)
    }
}
