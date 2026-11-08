import AppKit
@testable import CaptureUI

func keyboardChecks(_ checks: Checks) throws {
    let (panel, view) = makePanel()
    var events: [String] = []
    view.onCreateTask = { events.append("task:\($0.title)|\($0.destination.id)|\($0.day ?? "-")|\($0.time ?? "-")") }
    view.onCreateRoutine = { events.append("routine:\($0.title)|\($0.startMinutes)") }
    view.onOpenResult = { events.append("open:\($0.id)") }
    view.onAsk = { events.append("ask:\($0)") }
    view.onCloseDay = { events.append("close") }
    var hides = 0; panel.onHide = { hides += 1 }
    view.onDismiss = { events.append("dismiss") }
    try checks.check("field is first responder in the hidden panel", view.field.currentEditor() != nil && !panel.isVisible)

    type("llamar mañana 17:30 #budgy", into: view)
    try checks.check("typing refreshes rows and chips", view.lines.count == 4 && view.selection == 0 && view.chipsView.chips == ["Mañana", "17:30", "#Budgy · Notion Budgy"])
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ creates the task with its values, then dismisses and clears", events == ["task:llamar|notion-budgy|2026-11-09|17:30", "dismiss"] && view.text.isEmpty)

    events = []; type("llamar", into: view)
    command(#selector(NSResponder.moveDown(_:)), view); command(#selector(NSResponder.moveDown(_:)), view)
    try checks.check("↓ moves the selection", view.selection == 2 && view.rowViews[2].selected && !view.rowViews[0].selected)
    command(#selector(NSResponder.moveUp(_:)), view)
    try checks.check("↑ moves back", view.selection == 1)
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ on a result opens it", events == ["open:2", "dismiss"])

    events = []; type("llamar", into: view)
    for _ in 0..<20 { command(#selector(NSResponder.moveDown(_:)), view) }
    try checks.check("↓ stops at the last row", view.selection == view.lines.count - 1)
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("last row asks the IA with the text", events == ["ask:llamar", "dismiss"])
    for _ in 0..<3 { command(#selector(NSResponder.moveUp(_:)), view) }
    try checks.check("↑ on the first row stays", view.selection == nil || view.selection == 0)

    events = []; type("meditar cada día", into: view)
    try checks.check("a problem row is skipped by the selection", view.selection == 1 && !view.lines[0].selectable)
    command(#selector(NSResponder.moveUp(_:)), view)
    try checks.check("↑ cannot land on the problem row", view.selection == 1 && events.isEmpty)

    type("gimnasio cada día 8:00", into: view); command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ creates the routine", events == ["routine:gimnasio|480", "dismiss"])

    events = []; view.closeDayAvailable = true
    try checks.check("empty field offers «Cerrar el día» selected", view.lines.first?.action == .closeDay && view.selection == 0)
    command(#selector(NSResponder.insertNewline(_:)), view)
    try checks.check("⏎ closes the day", events == ["close", "dismiss"])
    view.closeDayAvailable = false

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
    type("llamar", into: realView)
    try checks.check("panel height follows the content", abs(realPanel.frame.height - realView.preferredHeight) < 0.5 && realView.preferredHeight > 200)

    // Accessibility and hit areas.
    try checks.check("field and rows have VoiceOver labels", realView.field.accessibilityLabel() == "Apuntar o buscar"
        && realView.rowViews.filter { !$0.isHidden }.allSatisfy { !($0.accessibilityLabel() ?? "").isEmpty && $0.accessibilityRole() == .button })
    try checks.check("row hit areas ≥ 28 px", realView.rowViews.filter { !$0.isHidden }.allSatisfy { $0.frame.height >= 28 && $0.frame.width >= 200 })
    try checks.check("chips are read as text", { type("x mañana", into: realView); return realView.chipsView.accessibilityLabel() == "Detectado: Mañana" }())

    // Typing cost with a large task list.
    let many = (0..<3000).map { CaptureRow(id: "\($0)", title: "Tarea \($0) para llamar a Budgy", detail: "Todoist") }
    realView.rows = many
    let text = "llamar a Ana mañana a las 17:30 30 min #budgy"
    let started = Date()
    for count in 1...text.count { type(String(text.prefix(count)), into: realView); realView.layoutSubtreeIfNeeded() }
    let perKey = Date().timeIntervalSince(started) / Double(text.count)
    try checks.check("3000 rows: \(String(format: "%.1f", perKey * 1000)) ms per keystroke, under 16 ms", perKey < 0.016)
    _ = hides
    try checks.check("tests never activate the app or show a window", !NSApp.isActive && !panel.isVisible && !realPanel.isVisible)
}
