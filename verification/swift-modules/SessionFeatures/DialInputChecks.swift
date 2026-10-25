import AppKit
@testable import SessionUI

func dialInputChecks(_ screen: SessionScreen, _ root: URL, _ name: String, _ checks: Checks) throws {
    screen.buttons["edit"]!.performClick(nil)
    let dial = screen.dial
    guard let editor = dial.editor.currentEditor() as? NSTextView else {
        throw NSError(domain: "Minutes use native text input", code: 1)
    }
    editor.insertText("37", replacementRange: editor.selectedRange())
    editor.setSelectedRange(NSRange(location: 0, length: 1))
    try checks.expect("Minutes editor removes native blue box and duplicate selection", dial.editor.focusRingType == .none
        && editor is DialTextEditor)
    try capture(screen, root.appendingPathComponent(name + "-minutes-selection.png"))
    editor.insertText("4", replacementRange: editor.selectedRange())
    let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: screen.window!.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
        isARepeat: false, keyCode: 36)!
    editor.keyDown(with: enter)
    try checks.expect("Native minutes replacement and Return persist exact duration", screen.durationMinutes == 47 && dial.editor.isHidden)
    screen.configure(minutes: 37)
    screen.window?.makeFirstResponder(screen.objective)
    guard let objectiveEditor = screen.objective.currentEditor() as? NSTextView else {
        throw NSError(domain: "Objective retains native keyboard entry after minutes", code: 1)
    }
    objectiveEditor.insertText("Objetivo de prueba con texto largo para comprobar selección", replacementRange: objectiveEditor.selectedRange())
    objectiveEditor.setSelectedRange(NSRange(location: 0, length: 8))
    try checks.expect("Minutes selection styling does not hide objective selection", (objectiveEditor.selectedTextAttributes[.backgroundColor] as? NSColor) != .clear)
    try capture(screen, root.appendingPathComponent(name + "-objective-selection.png"))
    screen.window?.makeFirstResponder(nil)
}
