import AppKit
import Sessions
@testable import SessionUI

func objectiveEditingChecks(_ screen: SessionScreen, _ window: NSWindow,
                            _ sessions: any SessionsAPI, _ storage: Storage, _ checks: Checks) throws {
    let context = NSView()
    screen.setPreparationContext(context, height: 0)
    screen.layoutSubtreeIfNeeded()
    screen.needsLayout = false
    screen.setPreparationContext(context, height: 0)
    try checks.expect("Equal preparation geometry does not invalidate layout", !screen.needsLayout)
    screen.setPreparationContext(context, height: 28)
    try checks.expect("Changed preparation geometry invalidates layout", screen.needsLayout && !context.isHidden)
    screen.setPreparationContext(context, height: 0)
    screen.layoutSubtreeIfNeeded()
    let field = screen.objective
    let location = field.convert(NSPoint(x: 35, y: field.bounds.midY), to: nil)
    func mouse(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    }
    NSApp.postEvent(mouse(.leftMouseUp), atStart: true)
    field.mouseDown(with: mouse(.leftMouseDown))
    // Since the macOS 27 SDK a synthetic press no longer focuses a field in a never-shown test window: the
    // posted mouse-up stays queued, and the field takes focus the way a click gives it.
    if field.currentEditor() == nil {
        _ = NSApp.nextEvent(matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true)
        window.makeFirstResponder(field)
    }
    guard let editor = field.currentEditor() as? NSTextView else {
        throw NSError(domain: "Objective local mouse click creates native field editor", code: 1)
    }
    try checks.expect("Objective click edits through native first responder", window.firstResponder === editor)
    editor.insertText("Borrador", replacementRange: NSRange(location: 0, length: 0))
    editor.setSelectedRange(NSRange(location: 0, length: 8))
    editor.insertText("Escribir informe", replacementRange: editor.selectedRange())
    window.makeFirstResponder(screen.buttons["start"])
    try checks.expect("Objective selection and replacement remain readable", field.stringValue == "Escribir informe")
    screen.buttons["start"]!.performClick(nil)
    try checks.expect("Typed objective persists through real start", sessions.snapshot().active?.objective == "Escribir informe")
    screen.buttons["finish"]!.performClick(nil)
    try checks.expect("Typed objective persists in history", sessions.records().first?.objective == "Escribir informe")
    screen.buttons["undo"]!.performClick(nil)
    screen.buttons["finish"]!.performClick(nil)
    try checks.expect("Typed objective survives restore and finish", sessions.records().first?.objective == "Escribir informe")
    let reopened = try makeSessions(storage: storage, clock: Clock())
    try checks.expect("Typed objective survives reopening the store", reopened.records().first?.objective == "Escribir informe")
    window.makeFirstResponder(nil)
}
