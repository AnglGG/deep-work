import AppKit
import struct MotionSystem.MotionPolicy
import enum MotionSystem.Motion
import enum MotionSystem.Theme
@testable import CaptureUI

func keyboardChecks(_ checks: Checks) throws {
    let (panel, view) = makePanel()
    var events: [String] = [], made: [CaptureTask] = []
    view.onCreateTask = { made.append($0); events.append("task:\($0.title)|\($0.destination.id)|\($0.project?.name ?? "-")|\($0.priority.map(String.init) ?? "-")") }
    view.onCreateBlock = { events.append("block:\($0.title)|\($0.day) \($0.time)|\($0.durationMinutes)") }
    view.onCreateBirthday = { events.append("birthday:\($0.title)|\($0.day)") }
    view.onOpenResult = { events.append("open:\($0.id)") }
    var hides = 0; panel.onHide = { hides += 1 }
    view.onDismiss = { events.append("dismiss") }
    try checks.check("field is first responder in the hidden panel", view.field.currentEditor() != nil && !panel.isVisible)

    try checks.check("empty: the chips show, «Sin proyecto», no priority, nothing to save", !view.projectChip.isHidden && view.projectChip.title == "Sin proyecto"
        && view.priorityChip.title == "Prioridad" && !view.saveButton.isEnabled && view.lines.isEmpty)
    // One field: what is understood lights up, and ⏎ sends it where the line says.
    func lit() -> [String] {
        let storage = (view.field.currentEditor() as! NSTextView).textStorage!; var found: [String] = []
        storage.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if let color = value as? NSColor, color != view.style.foreground { found.append((storage.string as NSString).substring(with: range)) }
        }
        return found
    }
    type("llamar mañana #bazar", into: view)
    try checks.check("a day and a typed # light up in place, and the # sets the project chip", lit() == ["mañana", "#bazar"] && view.text == "llamar mañana #bazar"
        && view.projectChip.title == "Bazar" && view.outcomeView.outcome.place == "A la lista, para mañana" && view.saveButton.isEnabled)
    try checks.check("«Guardar» is white, not one more blue", view.saveButton.bezelColor == Theme.text && view.saveButton.tintProminence == .primary)
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ saves the task with its day, dismisses and clears", events == ["task:llamar|notion-bazar|Bazar|-", "dismiss"] && view.text.isEmpty && made.last?.day == "2026-11-09")
    try checks.check("a typed # is not remembered", view.projectChip.title == "Sin proyecto")
    events = []; type("llamar a Ana mañana a las 5 30 min", into: view)
    try checks.check("with an hour it is a block, which has no project nor priority", lit() == ["mañana", "a las 5", "30 min"] && !view.projectChip.isEnabled && !view.priorityChip.isEnabled)
    command(#selector(NSResponder.insertNewline(_:)), view)
    type("Cumpleaños de Luis el 14 de marzo", into: view); command(#selector(NSResponder.insertNewline(_:)), view)
    type("mañana", into: view); command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ creates the block, then the birthday; a day alone creates nothing", events == ["block:llamar a Ana|2026-11-09 17:00|30", "dismiss",
        "birthday:Cumpleaños de Luis|2027-03-14", "dismiss"] && view.text == "mañana")
    let editor = view.field.currentEditor() as! NSTextView
    type("comprar", into: view); editor.insertText(" pan", replacementRange: editor.selectedRange())
    try checks.check("lighting up never moves the cursor", editor.selectedRange() == NSRange(location: 11, length: 0) && lit().isEmpty)

    // The project menu: logos, where each is saved, the pick stays for the next task.
    events = []; type("comprar pan", into: view)
    let projectItems = view.projectItems(), projectMenu = EditorChip.menu(projectItems)
    try checks.check("the project chip is the kit's chip with a menu", view.projectChip.items != nil && view.priorityChip.items != nil)
    try checks.check("the menu lists «Sin proyecto» and the projects with where they are saved",
        projectItems.map(\.title) == ["Sin proyecto", "Bazar", "Tienda"] && projectItems.map(\.detail) == ["Todoist", "Notion Bazar", "Todoist"]
        && projectMenu.items[0].state == .on && projectMenu.items[1].image != nil && projectMenu.items[1].badge?.stringValue == "Notion Bazar")
    projectItems[2].action()
    try checks.check("picking a project shows it in the chip and keeps the title", view.projectChip.title == "Tienda" && view.text == "comprar pan")
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ saves in the picked project", events == ["task:comprar pan|todoist|Tienda|-", "dismiss"])
    try checks.check("the project stays for the next task", view.projectChip.title == "Tienda" && view.chosenProject?.name == "Tienda")
    command(#selector(NSResponder.insertTab(_:)), view)
    try checks.check("⇥ moves to the next project, wrapping to «Sin proyecto»", view.chosenProject == nil)
    command(#selector(NSResponder.insertTab(_:)), view)
    try checks.check("⇥ again: the first project", view.chosenProject?.name == "Bazar")
    command(#selector(NSResponder.insertBacktab(_:)), view)
    try checks.check("⇧⇥ goes back", view.chosenProject == nil)
    view.chosenProject = fixtureContext.projects[1]
    type("algo #bazar", into: view)
    try checks.check("a typed # wins over the pick", view.projectChip.title == "Bazar")
    view.projectItems()[2].action()
    try checks.check("picking from the menu replaces the typed #", view.text == "algo" && view.chosenProject?.name == "Tienda")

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
    try checks.check("«Guardar» saves with the priority", events == ["task:llamar al banco|todoist|Tienda|1", "dismiss"])
    try checks.check("the priority is per task", view.chosenPriority == nil && view.priorityChip.title == "Prioridad")
    events = []; _ = view.saveButton.accessibilityPerformPress()
    try checks.check("«Guardar» with no title does nothing", events.isEmpty && !view.saveButton.isEnabled)
    try checks.check("…and is grey as any other, not white", view.saveButton.bezelColor == nil)
    view.chosenProject = nil

    // The page in front: it arrives after the field, moves nothing, and goes unless it is taken off.
    let page = CaptureLink(url: "https://github.com/a", title: "Mi repositorio · un título bastante largo de una página")
    func press(_ key: String) -> Bool {
        view.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                                                         characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 37)!)
    }
    view.chosenProject = nil; type("leer esto", into: view)
    let cursor = (view.field.currentEditor() as! NSTextView).selectedRange(), height = view.preferredHeight
    view.link = page
    try checks.check("the page shows as a chip without moving the field, the cursor or the card", !view.linkChip.isHidden && view.preferredHeight == height
        && (view.field.currentEditor() as! NSTextView).selectedRange() == cursor && view.linkChip.frame.maxX <= view.saveButton.frame.minX && view.linkChip.frame.minX >= view.priorityChip.frame.maxX)
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ sends it with the task, and the next one starts without it", made.last?.title == "leer esto" && made.last?.link == page && view.link == nil && view.linkChip.isHidden)
    type("leer esto", into: view); view.link = page
    let off = press("l"); command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⌘L takes it off", off && made.last?.title == "leer esto" && made.last?.link == nil && !press("l"))
    type("leer esto", into: view); view.link = page
    _ = view.linkChip.accessibilityPerformPress()
    try checks.check("so does the ✕, and the field keeps the keyboard", view.link == nil && view.field.currentEditor() != nil && view.text == "leer esto")
    view.link = page; type("Cumpleaños de Luis el 14 de marzo", into: view)
    try checks.check("a birthday shows none: it has nowhere to keep it", view.linkChip.isHidden)
    type("", into: view); view.link = nil

    // «#» typed: suggestions first; ⏎, ⇥ or a click completes the tag and keeps the panel open.
    events = []; type("revisar logo #", into: view)
    try checks.check("a bare # lists every project and hides the chips", view.lines.map(\.title) == ["Bazar", "Tienda"] && view.selection == 0
        && view.projectChip.isHidden)
    type("revisar logo #tie", into: view)
    command(#selector(NSResponder.insertTab(_:)), view)
    try checks.check("⇥ completes the tag and leaves the panel open", view.text == "revisar logo #Tienda " && events.isEmpty && view.projectChip.title == "Tienda")
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("then ⏎ saves the task in that project", events == ["task:revisar logo|todoist|Tienda|-", "dismiss"])

    // Search is rows.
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

    type("/zzz", into: view)
    command(#selector(NSResponder.moveUp(_:)), view); command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("«Sin resultados» is not selectable: ↑ and ⏎ do nothing", view.selection == nil && view.lines.count == 1 && events == ["open:2", "dismiss"])

    events = []; type("algo", into: view); command(#selector(NSResponder.cancelOperation(_:)), view)
    try checks.check("esc dismisses without creating and clears", events == ["dismiss"] && view.text.isEmpty)

    events = []; type("/contrato", into: view)
    try checks.check("rows press like a click (VoiceOver)", view.rowViews[0].accessibilityPerformPress() && events == ["open:3", "dismiss"])

    // ⌘F searches what is written, and the calendar is asked once per opening, only then.
    var asked = 0
    view.onBlocks = { asked += 1; return [CaptureRow(id: "b", title: "Contrato con Ana", hours: DateInterval(start: fixtureContext.now, duration: 3600))] }
    type("contrato", into: view)
    try checks.check("writing a task asks nothing of the calendar", asked == 0)
    try checks.check("⌘F searches it, with the cursor at the end", press("f") && view.text == "/contrato" && view.lines.map(\.title) == ["Revisar contrato", "Contrato con Ana"]
        && (view.field.currentEditor() as! NSTextView).selectedRange() == NSRange(location: 9, length: 0))
    type("/cont", into: view); type("/", into: view)
    try checks.check("typing on asks nothing again; «/» alone says what is searched", asked == 1 && view.lines.isEmpty && view.footer.text.hasPrefix("Busca en tus tareas, bloques y citas"))
    events = []; type("/con ana", into: view); command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ on a block opens it", events == ["open:b", "dismiss"])

    // The panel's own dismissal wiring: a fresh panel keeps it.
    let (realPanel, realView) = makePanel(); var hidden = 0; realPanel.onHide = { hidden += 1 }
    type("x", into: realView); command(#selector(NSResponder.cancelOperation(_:)), realView)
    try checks.check("panel hide is a no-op while not shown (never ordered front in tests)", hidden == 0 && !realPanel.isVisible && realView.text.isEmpty)
    try checks.check("panel is floating, non-activating and joins full-screen spaces", realPanel.styleMask.contains(.nonactivatingPanel)
        && realPanel.isFloatingPanel && realPanel.level == .floating && realPanel.canBecomeKey && !realPanel.canBecomeMain
        && realPanel.collectionBehavior.contains(.fullScreenAuxiliary) && realPanel.collectionBehavior.contains(.canJoinAllSpaces) && !realPanel.hidesOnDeactivate)
    let motion = MotionPolicy()
    MotionSystem.Motion.policy = MotionPolicy(reduceMotion: { true }, visible: { _ in false }); let still = realPanel.entrance
    MotionSystem.Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in false }); let moving = realPanel.entrance
    MotionSystem.Motion.policy = motion
    try checks.check("with «Reducir movimiento» the panel is simply there", still == .none && moving == .alertPanel)
    let compact = realView.preferredHeight
    type("/llamar", into: realView)
    try checks.check("panel height follows the content", abs(realPanel.frame.height - realView.preferredHeight) < 0.5
        && realView.preferredHeight != compact)

    // A long title goes on below: its first words and the caret are both in sight, at every length.
    let (longPanel, long) = makePanel(), writer = long.field.currentEditor() as! NSTextView
    let title = "Preparar con el equipo de diseño la presentación de resultados del trimestre para la reunión de socios mañana a las 10"
    func inSight(_ range: NSRange) -> Bool {
        writer.layoutManager!.ensureLayout(for: writer.textContainer!)
        let glyphs = writer.layoutManager!.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let words = writer.layoutManager!.boundingRect(forGlyphRange: glyphs, in: writer.textContainer!)
        return long.field.bounds.insetBy(dx: -1, dy: -1).contains(long.field.convert(words, from: writer))
    }
    type("", into: long)
    let single = long.preferredHeight; var hiddenAt: [Int] = [], heights: Set<CGFloat> = []
    for (offset, letter) in title.enumerated() {
        writer.insertText(String(letter), replacementRange: writer.selectedRange()); longPanel.layoutIfNeeded()
        heights.insert(long.preferredHeight)
        if !inSight(NSRange(location: 0, length: 1)) || !inSight(NSRange(location: offset, length: 1)) { hiddenAt.append(offset) }
    }
    try checks.check("a title of \(long.titleLines) lines keeps its first and last letters in sight while typed; not at \(hiddenAt)", long.titleLines == 3 && hiddenAt.isEmpty)
    try checks.check("the card grows a line at a time and the panel with it: \(heights.sorted())", heights.count == 3 && heights.min() == single && longPanel.frame.height == long.preferredHeight)
    writer.setSelectedRange(NSRange(location: 0, length: 0)); command(#selector(NSResponder.moveDown(_:)), long)
    try checks.check("↓ goes to the title's next line", writer.selectedRange().location > 0)
    type("", into: long); longPanel.layoutIfNeeded()
    try checks.check("emptied, it is one line again", long.preferredHeight == single)
    type("Llamar a Marta\n  mañana a las 10\n", into: long)
    try checks.check("several pasted lines are one title: «\(long.text)»", long.text == "Llamar a Marta mañana a las 10 ")
    type("Llamar a mañana", into: long); writer.insertText("Marta\n", replacementRange: NSRange(location: 9, length: 0))
    try checks.check("a whole line pasted before a word does not join it: «\(long.text)»", long.text == "Llamar a Marta mañana")
    type("Llamar", into: long); writer.insertText(" a Ana\r\n  y a Luis", replacementRange: NSRange(location: 6, length: 0))
    try checks.check("nor after one: «\(long.text)»", long.text == "Llamar a Ana y a Luis")
    type("Llamar a Marta", into: long); writer.setSelectedRange(NSRange(location: 9, length: 5))
    command(#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), long); command(#selector(NSResponder.insertLineBreak(_:)), long)
    try checks.check("⌥↵ and ⌃↵ leave what is selected: «\(long.text)»", long.text == "Llamar a Marta")

    // Accessibility and hit areas.
    try checks.check("field and rows have VoiceOver labels", !(realView.field.accessibilityLabel() ?? "").isEmpty
        && realView.rowViews.filter { !$0.isHidden }.allSatisfy { !($0.accessibilityLabel() ?? "").isEmpty && $0.accessibilityRole() == .button })
    try checks.check("row hit areas ≥ 28 px", realView.rowViews.filter { !$0.isHidden }.allSatisfy { $0.frame.height >= 28 && $0.frame.width >= 200 })
    type("x", into: realView)
    try checks.check("chips and «Guardar» are menu buttons and a button at the kit's height, read with their value",
        realView.projectChip.pullsDown && realView.priorityChip.pullsDown
        && realView.saveButton.keyEquivalent == "\r"
        && [realView.projectChip, realView.priorityChip, realView.saveButton].allSatisfy { $0.frame.height >= EditorTokens.chipHeight }
        && realView.projectChip.accessibilityLabel() == "Proyecto, se guarda en Todoist"
        && realView.projectChip.accessibilityValue() as? String == "Sin proyecto"
        && realView.priorityChip.accessibilityValue() as? String == "Prioridad")
    try checks.check("where it goes is read by VoiceOver", realView.outcomeView.accessibilityLabel() == "A la lista, Todoist")

    // A click somewhere else is not «no»: what is written waits.
    let (draftPanel, draftView) = makePanel(); var drafts: [CaptureDraft?] = []; draftView.onDraft = { drafts.append($0) }
    draftView.link = CaptureLink(url: "https://example.com/a", title: "Una página"); type("Llamar a Ana", into: draftView); draftView.chosenPriority = 1
    let written = CaptureDraft(text: "Llamar a Ana", priority: 1, url: "https://example.com/a", linkTitle: "Una página")
    draftView.leave(); try checks.check("left without saving, all of it is still there", draftView.text == "Llamar a Ana" && draftView.draft == written && drafts.last == written)
    draftView.goOn(); (draftView.field.currentEditor() as! NSTextView).insertText(" mañana", replacementRange: NSRange(location: NSNotFound, length: 0))
    try checks.check("and typing goes on with it instead of replacing it", draftView.text == "Llamar a Ana mañana")
    draftView.searchApart(); draftView.search(); type("/contrato", into: draftView); let found = draftView.lines.contains(where: \.selectable); draftView.leave()
    try checks.check("a search in between does not take it away", found && draftView.text == "Llamar a Ana mañana" && draftView.chosenPriority == 1 && draftView.link?.title == "Una página")
    // As the window does when it opens a result: it takes the keyboard before the panel has finished.
    draftView.searchApart(); draftView.search(); type("/contrato", into: draftView); var opened = 0; draftView.onOpenResult = { _ in opened += 1; draftView.leave() }; command(#selector(NSResponder.insertNewline(_:)), draftView)
    try checks.check("nor does opening what was found", opened == 1 && draftView.text == "Llamar a Ana mañana" && drafts.last == draftView.draft)
    draftView.search(); let sought = draftView.text; draftView.leave()
    try checks.check("⌘F over what is written looks for it and gives it back", sought == "/Llamar a Ana mañana" && draftView.text == "Llamar a Ana mañana" && draftView.chosenPriority == 1 && drafts.last == draftView.draft)
    draftView.search(); type("", into: draftView); try checks.check("…also when the search is rubbed out", draftView.text == "Llamar a Ana mañana")
    draftView.search(); type("Otra cosa", into: draftView); draftView.leave(); try checks.check("…and what is written instead stands", draftView.text == "Otra cosa")
    type("", into: draftView); try checks.check("emptied by hand, the next one starts clean", draftView.link == nil && draftView.chosenPriority == nil && drafts.last == .some(nil))
    type("Llamar a Ana mañana", into: draftView)
    var savedDrafts = 0, why: String? = "Un momento"; draftView.onCreateTask = { _ in savedDrafts += 1 }; draftView.unready = { _ in why }
    command(#selector(NSResponder.insertNewline(_:)), draftView)
    try checks.check("with nowhere to save it, it says so and keeps it", savedDrafts == 0 && draftView.footer.text == "Un momento" && draftView.text == "Llamar a Ana mañana")
    why = nil; command(#selector(NSResponder.insertNewline(_:)), draftView)
    try checks.check("saved, there is nothing left", savedDrafts == 1 && draftView.text.isEmpty && draftView.draft == nil && drafts.last == .some(nil))
    type("Otra", into: draftView); command(#selector(NSResponder.cancelOperation(_:)), draftView)
    try checks.check("esc does take it away", draftView.text.isEmpty && drafts.last == .some(nil) && !draftPanel.isVisible)

    // Typing cost with a large task list.
    let many = (0..<3000).map { CaptureRow(id: "\($0)", title: "Tarea \($0) para llamar a Bazar", detail: "Todoist") }
    realView.rows = many
    let text = "llamar a Ana mañana a las 17:30 30 min #bazar"
    let started = Date()
    for count in 1...text.count { type(String(text.prefix(count)), into: realView); realView.layoutSubtreeIfNeeded() }
    let perKey = Date().timeIntervalSince(started) / Double(text.count)
    try checks.check("3000 rows: \(String(format: "%.1f", perKey * 1000)) ms per keystroke, under 16 ms", inTime(perKey, under: 0.016))
    _ = hides
    try checks.check("tests never activate the app or show a window", !NSApp.isActive && !panel.isVisible && !realPanel.isVisible)
}
