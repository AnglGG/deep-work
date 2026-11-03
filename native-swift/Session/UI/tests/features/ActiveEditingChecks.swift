import AppKit
import Sessions
@testable import SessionUI

func activeEditingChecks(_ root: URL, _ checks: Checks) throws {
    let clock = Clock(), storage = Storage()
    let sessions = try makeSessions(storage: storage, clock: clock)
    let screen = try SessionScreen(commands: sessions, reading: sessions, dark: false, chrome: .shellOwned)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
                          styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = screen; screen.frame.size = window.contentView!.bounds.size
    try sessions.start(objective: "Estudiar"); screen.refresh()
    let original = sessions.snapshot().active!
    clock.now += 60000
    screen.buttons["edit-active"]!.performClick(nil)
    screen.activeEditor.objective.stringValue = "Organización y gestión"
    screen.activeEditor.note.stringValue = "Actividades del día"
    screen.activeEditor.kind.selectedSegment = 1
    screen.refresh()
    try checks.expect("Pulse preserves edit draft", screen.activeEditor.objective.stringValue == "Organización y gestión")
    try capture(screen, root.appendingPathComponent("active-editor-compact.png"))
    screen.setAppearance(dark: true)
    try capture(screen, root.appendingPathComponent("active-editor-dark-compact.png"))
    screen.setAppearance(dark: false)
    storage.fails = true; screen.activeEditor.save.performClick(nil)
    try checks.expect("Failure preserves draft and active record", !screen.activeEditor.isHidden && sessions.snapshot().active == original)
    storage.fails = false; screen.activeEditor.save.performClick(nil)
    let updated = sessions.snapshot().active!
    try checks.expect("Edit changes objective, classification and note", updated.objective == "Organización y gestión" && updated.kind == "shallow" && updated.reviewDraft == "Actividades del día")
    try checks.expect("Edit preserves identity, clock and phase", updated.id == original.id && updated.startedAt == original.startedAt && updated.phase == "running" && sessions.snapshot().elapsedMs == 60000)
    screen.buttons["edit-active"]!.performClick(nil)
    screen.activeEditor.objective.stringValue = "Descartado"; screen.activeEditor.cancel.performClick(nil)
    try checks.expect("Cancel does not change the session", sessions.snapshot().active?.objective == "Organización y gestión")
    try sessions.pause(); screen.refresh(); screen.buttons["edit-active"]!.performClick(nil)
    screen.activeEditor.note.stringValue = "Nota en pausa"; screen.activeEditor.save.performClick(nil)
    try checks.expect("Editing a paused session preserves its phase", sessions.snapshot().active?.phase == "paused")
    try sessions.finish()
    try checks.expect("Finish retains edited note and classification", sessions.records().first?.result == "Nota en pausa" && sessions.records().first?.kind == "shallow")
    try sessions.start(objective: "Otra sesión"); screen.refresh(); screen.buttons["edit-active"]!.performClick(nil)
    screen.activeEditor.note.stringValue = "Borrador todavía no guardado"
    try sessions.finish(); screen.refresh()
    try checks.expect("Completion keeps the unsaved draft available to copy", !screen.activeEditor.isHidden && !screen.activeEditor.save.isEnabled && screen.activeEditor.note.stringValue == "Borrador todavía no guardado")
    screen.activeEditor.cancel.performClick(nil)
    try checks.expect("Editor stays in hidden fixture", !window.isVisible && !NSApp.isActive)
}
