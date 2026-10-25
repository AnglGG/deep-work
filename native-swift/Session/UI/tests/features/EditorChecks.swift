import AppKit
@testable import SessionUI

func editorRegressions(_ screen: SessionScreen, _ checks: Checks) throws {
    let dial = screen.dial
    try checks.expect("Invalid Enter reports message and restores dial focus",
        screen.message == "Escribe entre 1 y 1440 minutos" && screen.window?.firstResponder === dial)
    try checks.expect("Duration error expires after 3500ms", (3.0...3.5).contains(screen.durationErrorTimer!.fireDate.timeIntervalSinceNow))
    screen.durationErrorTimer?.fire()
    try checks.expect("Duration notice clears", screen.message.isEmpty)
    dial.edit()
    dial.editor.stringValue = "123"
    _ = dial.control(dial.editor, textView:NSTextView(), doCommandBy:#selector(NSResponder.cancelOperation(_:)))
    try checks.expect("Escape discards draft and returns focus", dial.editor.isHidden && screen.durationMinutes == 1440 && screen.window?.firstResponder === dial)
    dial.edit()
    dial.editor.stringValue = "123"
    _ = dial.control(dial.editor, textView:NSTextView(), doCommandBy:#selector(NSResponder.insertNewline(_:)))
    try checks.expect("Valid Enter commits and closes", screen.durationMinutes == 123 && dial.editor.isHidden)
    dial.edit()
    dial.editor.stringValue = "81"
    screen.window?.makeFirstResponder(screen.objective)
    try checks.expect("Valid blur commits without stealing focus", screen.durationMinutes == 81 && dial.editor.isHidden && screen.window?.firstResponder !== dial)
    dial.edit()
    dial.editor.stringValue = "0"
    screen.window?.makeFirstResponder(screen.objective)
    try checks.expect("Invalid blur retains previous value and reports error", screen.durationMinutes == 81 && dial.editor.isHidden && screen.message == "Escribe entre 1 y 1440 minutos" && screen.window?.firstResponder !== dial)
}
