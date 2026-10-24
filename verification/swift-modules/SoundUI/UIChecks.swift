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
    let view = SoundPanel(controller: sound, paste: { "https://youtu.be/aaaaaaaaaaa https://youtube.com/playlist?list=PLabcdefghij" },
        importFiles: { $0([root.appendingPathComponent("fixture.wav")]) })
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 660), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    click(view, "sound-youtube"); view.layoutSubtreeIfNeeded()
    let editor = find(view, "youtube-url") as! NSTextField
    window.makeFirstResponder(editor)
    let paste = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: "v", charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9)!
    try c.expect("Local command-V is consumed", editor.performKeyEquivalent(with: paste))
    click(view, "youtube-save")
    try c.expect("Paste/add handler writes native library", sound.snapshot.library.count == 2 && editor.stringValue.isEmpty)
    let firstID = sound.snapshot.library[0].id
    let row = find(view, firstID)!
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
    rowButtons.first(where: { $0.title == "Eliminar" })!.performClick(nil)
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
