import AppKit
import TasksDomain
@testable import TasksUI

private func click(_ view: NSView, count: Int = 1) {
    let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: view.window?.windowNumber ?? 0,
                                       context: nil, eventNumber: 0, clickCount: count, pressure: 1)!
        type == .leftMouseDown ? view.mouseDown(with: event) : view.mouseUp(with: event)
    }
}

/// TareaPopover: a click on a task shows its card beside the column with the whole title and its details.
func detailChecks(_ root: URL, _ checks: Checks) throws {
    let screen = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 900))
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 320, height: 900), today: today, calendar: calendar)
    screen.addSubview(column)
    var items = dayItems()
    let long = "Revisar público de los anuncios de la campaña de noviembre antes de lanzarla"
    items[items.firstIndex { $0.id == "essay" }!].title = long
    items[items.firstIndex { $0.id == "essay" }!].deadline = "2026-11-13"
    items[items.firstIndex { $0.id == "essay" }!].url = "https://app.todoist.com/app/task/o-essay"
    items[items.firstIndex { $0.id == "essay" }!].notes = """
    ## Objetivo
    Revisar **segmentación** y *textos* con [la guía](https://example.com/guia) _antes_ de lanzar.

    - Edad 18–34 en Madrid y Barcelona
    - [x] Excluir clientes actuales
    - Comparar con la campaña de octubre y anotar qué anuncios rindieron peor, con su coste por clic y la tasa de conversión
    - Revisar presupuesto diario
    - Confirmar con diseño las piezas finales
    """
    var askedNotes: [String] = []; column.onLoadNotes = { askedNotes.append($0) }
    column.update(items: items, today: today, states: dayStates)
    let recorder = Recorder(); recorder.attach(column)
    var opened: [String] = []; column.onOpen = { opened.append($0) }
    let window = host(screen)
    let essay = column.rows["essay"]!

    click(essay)
    let card = column.detail
    try checks.check("A click on a task opens its card beside the column", column.detailID == "essay" && card?.superview === screen
                     && card.map { $0.frame.minX >= column.frame.maxX } == true)
    try checks.check("The card shows the whole title, when, deadline, priority and subtasks",
                     card?.titleLines.joined(separator: " ") == long && card?.whenText == "Hoy · 9:30 · 1 h 30"
                     && card?.deadlineText == "Vence viernes 13 nov" && card?.detailsText == "Prioridad 1"
                     && card?.childBoxes.count == 3 && card?.rows().contains { $0.row == .subtasks } == true)
    let lines = card?.noteLines ?? []
    try checks.check("The description shows as plain text under the details, cut at 8 lines with «…»",
                     lines.count == 8 && lines.first == "Objetivo" && lines[1].hasPrefix("Revisar segmentación y textos con la guía")
                     && !lines.joined().contains("*") && !lines.joined().contains("_") && !lines.joined().contains("](") && lines.contains("• Edad 18–34 en Madrid y Barcelona")
                     && lines.contains("☑ Excluir clientes actuales") && lines.last?.hasSuffix("…") == true
                     && card.map { card in let order = card.rows().map(\.row)
                         return order.firstIndex(of: .details)! + 1 == order.firstIndex(of: .notes) && order.firstIndex(of: .notes)! + 1 == order.firstIndex(of: .subtasks) } == true)
    try checks.check("A synced description is not asked for again", askedNotes.isEmpty)
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    try checks.check("The focused row takes the height its wrapped meta needs (subtasks stay under it)",
                     essay.frame.height == essay.preferredHeight && essay.childBoxes.allSatisfy { essay.bounds.contains($0.frame) })
    column.showHover("essay")
    try snapshot(screen, root.appendingPathComponent("tasks-detail-light.png"))
    try startControlChecks(screen, column, card, dark: false, checks)
    window.appearance = NSAppearance(named: .darkAqua)
    try snapshot(screen, root.appendingPathComponent("tasks-detail-dark.png"))
    try startControlChecks(screen, column, card, dark: true, checks)
    window.appearance = NSAppearance(named: .aqua)
    column.showHover(nil)

    card?.open?.performClick(nil)
    try checks.check("«Abrir en Todoist ↗» opens the task in its origin", opened == ["essay"] && card?.open?.title == "Abrir en Todoist ↗")
    card?.childBoxes.last?.performClick(nil)
    try checks.check("A subtask's checkbox in the card completes it", recorder.completed == ["draft"])
    card?.start?.performClick(nil)
    try checks.check("«Empezar» starts with the estimate and closes the card", recorder.starts.map(\.0) == ["essay"] && column.detail == nil)

    click(essay)
    column.update(items: items, today: today, states: dayStates)
    try checks.check("A refresh keeps the card open on the same task", column.detailID == "essay" && column.detail?.superview === screen)
    click(essay)
    try checks.check("A second click on the same task closes it", column.detail == nil && screen.subviews.count == 1)

    click(essay); window.makeFirstResponder(essay)
    key(essay, 53, "\u{1b}")
    try checks.check("Esc on the row closes the card", column.detail == nil)

    click(essay); click(column.rows["gestor"]!)
    try checks.check("A click on another task shows that one instead", column.detailID == "gestor" && screen.subviews.count == 2)
    let gestor = column.rows["gestor"]!.item
    try checks.check("A task without a synced description asks for it once and shows no description row meanwhile",
                     askedNotes == ["gestor"] && column.detail?.rows().contains { $0.row == .notes } == false)
    let shortHeight = column.detail?.frame.height ?? 0
    column.setNotes("Pedir la factura de octubre", for: "gestor", version: "stale")
    try checks.check("A description read for an older version is ignored", column.detail?.notes == nil)
    column.setNotes("Pedir la factura de octubre", for: "gestor", version: gestor.version)
    try checks.check("The read description fills the open card, which grows to hold it",
                     column.detail?.noteLines == ["Pedir la factura de octubre"] && (column.detail?.frame.height ?? 0) > shortHeight)
    click(column.rows["gestor"]!); click(column.rows["gestor"]!)
    try checks.check("Reopening the card keeps the read description without asking again",
                     askedNotes == ["gestor"] && column.detail?.noteLines == ["Pedir la factura de octubre"])
    column.detail?.edit.performClick(nil)
    try checks.check("The pencil closes the card and edits the row", column.detail == nil && column.rows["gestor"]!.editor != nil)
    column.rows["gestor"]!.cancelEditing()
    recorder.edits.removeAll()
    click(column.rows["gestor"]!)
    try checks.check("The card's bin sits beside the pencil", column.detail.map { !$0.delete.isHidden && $0.delete.frame.maxX < $0.edit.frame.minX } == true)
    column.detail?.delete.performClick(nil)
    try checks.check("The card's bin closes it and deletes the task", column.detail == nil
                     && recorder.edits.count == 1 && recorder.edits[0].0 == "gestor" && recorder.edits[0].1 == [.delete])
    recorder.edits.removeAll()

    click(essay, count: 2)
    try checks.check("A double click edits without leaving a card", column.detail == nil && essay.editor != nil)
    essay.cancelEditing()

    click(essay)
    column.update(items: items.filter { $0.id != "essay" }, today: today, states: dayStates)
    try checks.check("A task that leaves the list closes its card", column.detail == nil && column.detailID == nil)
    try checks.check("Detail fixture stays hidden", !window.isVisible && !NSApp.isActive)
}

/// The card's «Empezar» and a row's ▶, read from the render: the planner's quiet treatment (an accent tint with the
/// accent ▶), never a white disc or a black/white filled pill, and the glyph ≥ 4.5:1 on its own fill.
private func startControlChecks(_ screen: NSView, _ column: TaskColumnView, _ card: TaskDetailCard?, dark: Bool, _ checks: Checks) throws {
    let look = dark ? "dark" : "light"
    column.showHover("essay"); screen.layoutSubtreeIfNeeded()
    guard let start = card?.start, let play = column.rows["essay"]?.playButton, !play.isHidden else {
        try checks.check("\(look): the card's «Empezar» and the hovered row's ▶ are shown", false); return
    }
    let rep = screen.bitmapImageRepForCachingDisplay(in: screen.bounds)!
    screen.cacheDisplay(in: screen.bounds, to: rep)
    // colorAt labels the components as generic calibrated RGB, even on a Display P3 bitmap.
    // Convert the bitmap with its embedded profile, then read the resulting sRGB components.
    let srgb = rep.converting(to: .sRGB, renderingIntent: .default)!
    let scale = CGFloat(srgb.pixelsWide) / screen.bounds.width
    func pixel(_ view: NSView, _ point: NSPoint) -> NSColor {
        let p = view.convert(point, to: screen)
        let sample = srgb.colorAt(x: Int(p.x * scale), y: Int((screen.isFlipped ? p.y : screen.bounds.height - p.y) * scale))!
        return NSColor(srgbRed: sample.redComponent, green: sample.greenComponent, blue: sample.blueComponent, alpha: sample.alphaComponent)
    }
    let style = TaskStyle()
    var expected = NSColor.clear, white = NSColor.clear, foreground = NSColor.clear
    (dark ? NSAppearance(named: .darkAqua)! : NSAppearance(named: .aqua)!).performAsCurrentDrawingAppearance {
        expected = style.startFill.usingColorSpace(.sRGB)!; white = Theme.white.usingColorSpace(.sRGB)!; foreground = style.foreground.usingColorSpace(.sRGB)!
    }
    func distance(_ a: NSColor, _ b: NSColor) -> CGFloat {
        max(abs(a.redComponent - b.redComponent), abs(a.greenComponent - b.greenComponent), abs(a.blueComponent - b.blueComponent))
    }
    // Fill: inside the shape, clear of the glyph and the word (the pill's right padding, the disc's left side).
    let fills = [("«Empezar»", pixel(start, NSPoint(x: start.bounds.maxX - 6, y: start.bounds.midY)),
                  pixel(start, NSPoint(x: 12 + 5, y: start.bounds.midY))),
                 ("▶", pixel(play, NSPoint(x: play.bounds.minX + 5, y: play.bounds.midY)),
                  pixel(play, NSPoint(x: play.bounds.midX, y: play.bounds.midY)))]
    for (name, fill, glyph) in fills {
        let bright = max(fill.redComponent, fill.greenComponent, fill.blueComponent)
        try checks.check("\(look): \(name) is filled with the quiet accent tint (\(fill)), not white nor the text colour",
            distance(fill, expected) <= 0.05 && distance(fill, white) > 0.03 && distance(fill, foreground) > 0.3 && (!dark || bright < 0.35))
        try checks.check("\(look): \(name)'s accent glyph reads ≥ 4.5:1 on its fill (\(String(format: "%.2f", TaskStyle.contrast(glyph, fill))):1)",
            TaskStyle.contrast(glyph, fill) >= 4.5 && glyph.blueComponent > glyph.redComponent)
    }
}
