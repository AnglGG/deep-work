import AppKit
import SoundUI
import SoundDomain

@MainActor func find(_ view: NSView, _ id: String) -> NSView? {
    if view.identifier?.rawValue == id { return view }
    for child in view.subviews { if let found = find(child, id) { return found } }
    return nil
}
@MainActor func click(_ view: NSView, _ id: String) { (find(view, id) as! NSButton).performClick(nil) }
@MainActor func uiChecks(_ root: URL, _ c: Checks) throws {
    let storage = MemorySettings(), player = Player(), session = SessionControl()
    var fixtureTime = 0.0
    let sound = try SoundController(storage: storage, engine: player, audioControl: session, now: { fixtureTime })
    sound.setSession(id: "paused-fixture", running: false, review: false)
    let view = SoundPanel(controller: sound, paste: { "https://youtu.be/aaaaaaaaaaa\nhttps://youtube.com/playlist?list=PLabcdefghij" },
        importFiles: { $0([root.appendingPathComponent("fixture.wav")]) })
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 660), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    click(view, "sound-youtube"); click(view, "youtube-add-toggle"); view.layoutSubtreeIfNeeded()
    let editor = find(view, "youtube-url") as! NSTextField
    window.makeFirstResponder(editor)
    let paste = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9)!
    try c.expect("Local command-V is consumed", editor.performKeyEquivalent(with: paste))
    let sourceText = window.fieldEditor(true, for: editor) as! NSTextView
    let newline = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
    sourceText.keyDown(with: newline)
    try c.expect("Source Enter submits multiline paste", editor.stringValue.isEmpty && sound.snapshot.library.count == 2)
    click(view, "youtube-save")
    try c.expect("Paste/add handler writes native library", sound.snapshot.library.count == 2 && editor.stringValue.isEmpty)
    let firstID = sound.snapshot.library[0].id
    let row = find(view, firstID)!
    view.layoutSubtreeIfNeeded()
    let subtitle = row.subviews.compactMap { $0 as? NSTextField }.first { $0.identifier?.rawValue == "youtube-row-status" }!
    let point = subtitle.convert(NSPoint(x: 20, y: subtitle.bounds.midY), to: nil)
    let hit = view.hitTest(view.superview!.convert(point, from: nil))
    let down = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 1,
        windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    hit?.mouseDown(with: down)
    try c.expect("Library subtitle selects full row and retains pause", sound.snapshot.youtubeURL == sound.snapshot.library[0].url && !player.snapshot.playing)
    click(view, "sound-play")
    try c.expect("In-panel playback button operates the real sound controller", player.snapshot.playing)
    click(view, "sound-play")
    let rowButtons = row.subviews.compactMap { $0 as? NSButton }
    rowButtons.first(where: { $0.title == "Más" })!.performClick(nil)
    rowButtons.first(where: { $0.title == "Renombrar" })!.performClick(nil)
    let rename = row.subviews.compactMap { $0 as? NSTextField }.first(where: { $0.isEditable })!
    rename.stringValue = "Mi canción"
    let text = window.fieldEditor(true, for: rename) as! NSTextView
    let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
    text.keyDown(with: enter)
    try c.expect("Local Enter commits rename through field-editor delegate", sound.snapshot.library[0].title == "Mi canción")
    try c.expect("Rendering retains row identity after rename", find(view, firstID) === row)
    rowButtons.first(where: { $0.title == "Más" })!.performClick(nil)
    rowButtons.first(where: { $0.title == "Renombrar" })!.performClick(nil)
    let other = find(view, sound.snapshot.library[1].id)!
    try c.expect("One editor disables other row actions", !other.subviews.compactMap { $0 as? NSButton }.first!.isEnabled)
    rename.stringValue = " "
    rowButtons.first(where: { $0.title == "Guardar" })!.performClick(nil)
    try c.expect("Invalid save preserves item and editor", !rename.isHidden && sound.snapshot.library[0].title == "Mi canción")
    rename.stringValue = "Desde botón"
    rowButtons.first(where: { $0.title == "Guardar" })!.performClick(nil)
    try c.expect("Save button commits native rename", sound.snapshot.library[0].title == "Desde botón")
    rowButtons.first(where: { $0.title == "Más" })!.performClick(nil)
    rowButtons.first(where: { $0.title == "Renombrar" })!.performClick(nil)
    rename.stringValue = "Descartado"
    rowButtons.first(where: { $0.title == "Cancelar" })!.performClick(nil)
    try c.expect("Cancel button discards edit and restores actions", rename.isHidden && sound.snapshot.library[0].title == "Desde botón")
    let delete = rowButtons.first(where: { $0.title == "Eliminar" })!
    window.makeFirstResponder(delete); delete.performClick(nil)
    try c.expect("Delete returns focus to library action", window.firstResponder === find(view, "youtube-add-toggle"))
    try c.expect("Real row delete handler", sound.snapshot.library.count == 1)
    click(view, "sound-undo")
    try c.expect("Real undo button restores item", sound.snapshot.library.count == 2)
    click(view, "sound-music"); click(view, "sound-toggle")
    try c.expect("Native playback button changes engine state", player.snapshot.playing)
    click(view, "sound-toggle")
    click(view, "music-import")
    try c.expect("Import button uses injected file capability", sound.snapshot.trackID == "two")
    try c.expect("Native pause requests owner audioPaused", session.paused && !player.snapshot.playing)
    try visualChecks(root, view, sound, player, c, expireUndo: { fixtureTime += 9 })
    try c.expect("Window stays hidden and application inactive", !window.isVisible && !NSApp.isActive)
}
