import AppKit
@testable import CaptureUI

func keyboardChecks(_ checks: Checks) throws {
    let (panel, view) = makePanel()
    var events: [String] = [], made: [CaptureTask] = []
    view.onCreateTask = { made.append($0); events.append("task:\($0.title)|\($0.destination.id)|\($0.project?.name ?? "-")|\($0.priority.map(String.init) ?? "-")") }
    view.onCreateRoutine = { events.append("routine:\($0.title)|\($0.startMinutes)") }
    view.onOpenResult = { events.append("open:\($0.id)") }
    var hides = 0; panel.onHide = { hides += 1 }
    view.onDismiss = { events.append("dismiss") }
    try checks.check("field is first responder in the hidden panel", view.field.currentEditor() != nil && !panel.isVisible)

    // Only the title is typed: no dates are read out of it, nothing but the chips under it.
    try checks.check("empty: the chips show, «Sin proyecto», no priority, nothing to save", !view.projectChip.isHidden && view.projectChip.title == "Sin proyecto"
        && view.priorityChip.title == "Prioridad" && !view.saveButton.isEnabled && view.lines.isEmpty)
    type("llamar mañana 17:30 #budgy", into: view)
    try checks.check("a task shows no rows or date chips; a typed # sets the project chip", view.lines.isEmpty && view.chipsView.isHidden
        && view.projectChip.title == "Budgy" && view.saveButton.isEnabled)
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ saves the title as typed (only the #tag leaves), then dismisses and clears",
        events == ["task:llamar mañana 17:30|notion-budgy|Budgy|-", "dismiss"] && view.text.isEmpty && made.last?.day == nil)
    try checks.check("a typed # is not remembered", view.projectChip.title == "Sin proyecto")

    // The project menu: logos, where each is saved, the pick stays for the next task.
    events = []; type("comprar pan", into: view)
    let projectItems = view.projectItems(), projectMenu = EditorChip.menu(projectItems)
    try checks.check("the project chip is the kit's chip with a menu", view.projectChip.items != nil && view.priorityChip.items != nil)
    try checks.check("the menu lists «Sin proyecto» and the projects with where they are saved",
        projectItems.map(\.title) == ["Sin proyecto", "Budgy", "CutMax"] && projectItems.map(\.detail) == ["Todoist", "Notion Budgy", "Todoist"]
        && projectMenu.items[0].state == .on && projectMenu.items[1].image != nil && projectMenu.items[1].attributedTitle?.string == "Budgy\tNotion Budgy")
    projectItems[2].action()
    try checks.check("picking a project shows it in the chip and keeps the title", view.projectChip.title == "CutMax" && view.text == "comprar pan")
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ saves in the picked project", events == ["task:comprar pan|todoist|CutMax|-", "dismiss"])
    try checks.check("the project stays for the next task", view.projectChip.title == "CutMax" && view.chosenProject?.name == "CutMax")
    command(#selector(NSResponder.insertTab(_:)), view)
    try checks.check("⇥ moves to the next project, wrapping to «Sin proyecto»", view.chosenProject == nil)
    command(#selector(NSResponder.insertTab(_:)), view)
    try checks.check("⇥ again: the first project", view.chosenProject?.name == "Budgy")
    command(#selector(NSResponder.insertBacktab(_:)), view)
    try checks.check("⇧⇥ goes back", view.chosenProject == nil)
    view.chosenProject = fixtureContext.projects[1]
    type("algo #budgy", into: view)
    try checks.check("a typed # wins over the pick", view.projectChip.title == "Budgy")
    view.projectItems()[2].action()
    try checks.check("picking from the menu replaces the typed #", view.text == "algo" && view.chosenProject?.name == "CutMax")

    // Priority: its menu or ⌘1–4, per task.
    events = []; type("llamar al banco", into: view)
    let priorityItems = view.priorityItems(), priorityMenu = EditorChip.menu(priorityItems)
    try checks.check("the priority menu has its flags and ⌘1–⌘4", priorityItems.map(\.title) == ["Prioridad 1", "Prioridad 2", "Prioridad 3", "Sin prioridad"]
        && priorityMenu.items.map(\.keyEquivalent) == ["1", "2", "3", "4"] && priorityMenu.items[3].state == .on && priorityMenu.items.allSatisfy { $0.image != nil })
    priorityItems[1].action()
    try checks.check("picking a priority shows it", view.chosenPriority == 2 && view.priorityChip.title == "P2" && view.priorityChip.mark == .flag(priority: 2))
    let commandOne = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                                      characters: "1", charactersIgnoringModifiers: "1", isARepeat: false, keyCode: 18)!
    try checks.check("⌘1 sets priority 1", view.performKeyEquivalent(with: commandOne) && view.priorityChip.title == "P1")
    _ = view.saveButton.accessibilityPerformPress()
    try checks.check("«Guardar» saves with the priority", events == ["task:llamar al banco|todoist|CutMax|1", "dismiss"])
    try checks.check("the priority is per task", view.chosenPriority == nil && view.priorityChip.title == "Prioridad")
    events = []; _ = view.saveButton.accessibilityPerformPress()
    try checks.check("«Guardar» with no title does nothing", events.isEmpty && !view.saveButton.isEnabled)
    view.chosenProject = nil

    // «#» typed: suggestions first; ⏎, ⇥ or a click completes the tag and keeps the panel open.
    events = []; type("revisar logo #", into: view)
    try checks.check("a bare # lists every project and hides the chips", view.lines.map(\.title) == ["Budgy", "CutMax"] && view.selection == 0
        && view.projectChip.isHidden)
    type("revisar logo #cut", into: view)
    command(#selector(NSResponder.insertTab(_:)), view)
    try checks.check("⇥ completes the tag and leaves the panel open", view.text == "revisar logo #CutMax " && events.isEmpty && view.projectChip.title == "CutMax")
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("then ⏎ saves the task in that project", events == ["task:revisar logo|todoist|CutMax|-", "dismiss"])

    // Search, routines and blocks are rows.
    events = []; type("/llamar", into: view)
    try checks.check("/ searches: rows, no chips", view.lines.count == 2 && view.projectChip.isHidden)
    command(#selector(NSResponder.moveDown(_:)), view)
    try checks.check("↓ moves the selection", view.selection == 1 && view.rowViews[1].selected && !view.rowViews[0].selected)
    command(#selector(NSResponder.moveDown(_:)), view)
    try checks.check("↓ stops at the last row", view.selection == 1)
    command(#selector(NSResponder.moveUp(_:)), view)
    try checks.check("↑ moves back", view.selection == 0)
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ on a result opens it", events == ["open:2", "dismiss"])

    events = []; type("meditar cada día", into: view)
    try checks.check("a problem row alone leaves nothing selected", view.selection == nil && view.lines.count == 1 && !view.lines[0].selectable)
    command(#selector(NSResponder.moveUp(_:)), view); command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("↑ and ⏎ cannot land on the problem row", view.selection == nil && events.isEmpty)

    type("gimnasio cada día 8:00", into: view)
    try checks.check("a routine shows its row and its chips", view.lines.count == 1 && !view.chipsView.isHidden && view.projectChip.isHidden)
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ creates the routine", events == ["routine:gimnasio|480", "dismiss"])

    events = []; type("algo", into: view); command(#selector(NSResponder.cancelOperation(_:)), view)
    try checks.check("esc dismisses without creating and clears", events == ["dismiss"] && view.text.isEmpty)

    events = []; type("/contrato", into: view)
    try checks.check("rows press like a click (VoiceOver)", view.rowViews[0].accessibilityPerformPress() && events == ["open:3", "dismiss"])

    // The panel's own dismissal wiring: a fresh panel keeps it.
    let (realPanel, realView) = makePanel(); var hidden = 0; realPanel.onHide = { hidden += 1 }
    type("x", into: realView); command(#selector(NSResponder.cancelOperation(_:)), realView)
    try checks.check("panel hide is a no-op while not shown (never ordered front in tests)", hidden == 0 && !realPanel.isVisible && realView.text.isEmpty)
    try checks.check("panel is floating, non-activating and joins full-screen spaces", realPanel.styleMask.contains(.nonactivatingPanel)
        && realPanel.isFloatingPanel && realPanel.level == .floating && realPanel.canBecomeKey && !realPanel.canBecomeMain
        && realPanel.collectionBehavior.contains(.fullScreenAuxiliary) && realPanel.collectionBehavior.contains(.canJoinAllSpaces) && !realPanel.hidesOnDeactivate)
    let compact = realView.preferredHeight
    type("/llamar", into: realView)
    try checks.check("panel height follows the content", abs(realPanel.frame.height - realView.preferredHeight) < 0.5
        && realView.preferredHeight > compact && compact < 160)

    // Accessibility and hit areas.
    try checks.check("field and rows have VoiceOver labels", !(realView.field.accessibilityLabel() ?? "").isEmpty
        && realView.rowViews.filter { !$0.isHidden }.allSatisfy { !($0.accessibilityLabel() ?? "").isEmpty && $0.accessibilityRole() == .button })
    try checks.check("row hit areas ≥ 28 px", realView.rowViews.filter { !$0.isHidden }.allSatisfy { $0.frame.height >= 28 && $0.frame.width >= 200 })
    type("x", into: realView)
    try checks.check("chips and «Guardar» are pop-up buttons and a button at the kit's height, read with their value",
        realView.projectChip.accessibilityRole() == .popUpButton && realView.priorityChip.accessibilityRole() == .popUpButton
        && realView.saveButton.accessibilityRole() == .button
        && [realView.projectChip, realView.priorityChip, realView.saveButton].allSatisfy { $0.frame.height >= EditorTokens.chipHeight }
        && realView.projectChip.accessibilityLabel() == "Proyecto, se guarda en Todoist"
        && realView.projectChip.accessibilityValue() as? String == "Sin proyecto"
        && realView.priorityChip.accessibilityValue() as? String == "Prioridad")
    try checks.check("chips are read as text", { type("leer cada día 8:00", into: realView); return realView.chipsView.accessibilityLabel() == "Detectado: Cada día, 08:00, 30 min por defecto" }())

    // Typing cost with a large task list.
    let many = (0..<3000).map { CaptureRow(id: "\($0)", title: "Tarea \($0) para llamar a Budgy", detail: "Todoist") }
    realView.rows = many
    let text = "/llamar a Ana mañana a las 17:30 30 min #budgy"
    let started = Date()
    for count in 1...text.count { type(String(text.prefix(count)), into: realView); realView.layoutSubtreeIfNeeded() }
    let perKey = Date().timeIntervalSince(started) / Double(text.count)
    try checks.check("3000 rows: \(String(format: "%.1f", perKey * 1000)) ms per keystroke, under 16 ms", perKey < 0.016)
    _ = hides
    try checks.check("tests never activate the app or show a window", !NSApp.isActive && !panel.isVisible && !realPanel.isVisible)
}
