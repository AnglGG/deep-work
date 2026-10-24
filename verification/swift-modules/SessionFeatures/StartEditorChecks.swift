import AppKit
import Sessions
@testable import SessionUI

func startEditorChecks(_ checks: Checks) throws {
    let storage = Storage(), sessions = try makeSessions(storage:storage, clock:Clock())
    let screen = try SessionScreen(commands:sessions, reading:sessions, dark:false, chrome:.shellOwned)
    let window = NSWindow(contentRect:screen.frame, styleMask:.borderless, backing:.buffered, defer:false)
    window.isReleasedWhenClosed = false
    window.contentView = screen
    screen.layoutSubtreeIfNeeded()
    let shortcut = NSEvent.keyEvent(with:.keyDown, location:.zero, modifierFlags:.command, timestamp:0,
        windowNumber:window.windowNumber, context:nil, characters:"\r", charactersIgnoringModifiers:"\r", isARepeat:false, keyCode:36)!
    screen.dial.edit()
    screen.dial.editor.stringValue = "1441"
    try checks.expect("Local start shortcut reaches real button", screen.buttons["start"]!.performKeyEquivalent(with:shortcut))
    try checks.expect("Start shortcut rejects invalid editor", sessions.snapshot().active == nil && screen.durationMinutes == 45 && screen.dial.editor.isHidden && screen.message == "Escribe entre 1 y 1440 minutos")
    screen.dial.edit()
    screen.dial.editor.stringValue = "37"
    storage.fails = true
    screen.buttons["start"]!.performClick(nil)
    try checks.expect("Draft persistence failure prevents start", sessions.snapshot().active == nil && screen.durationMinutes == 45)
    storage.fails = false
    screen.dial.edit()
    screen.dial.editor.stringValue = "37"
    _ = screen.buttons["start"]!.performKeyEquivalent(with:shortcut)
    try checks.expect("Start shortcut confirms exact draft", sessions.snapshot().active?.targetMs == 2220000 && screen.dial.editor.isHidden)
}
