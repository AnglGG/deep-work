import AppKit
import SoundDomain
@testable import SoundUI

@MainActor func test_shouldRefreshVisibleFields_whenPresentationChanges(_ c: Checks) throws {
    let player = Player()
    let sound = try SoundController(storage: MemorySettings(), engine: player, audioControl: SessionControl())
    try sound.choose(.youtube)
    let view = SoundPanel(controller: sound)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 660),
        styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    view.layoutSubtreeIfNeeded()
    var titleWrites = 0
    let observation = view.current.observe(\.stringValue) { _, _ in titleWrites += 1 }
    defer { observation.invalidate() }
    for second in 1...60 { player.snapshot.currentTime = Double(second); sound.refresh() }
    try c.expect("Playback time alone never rewrites the unchanged sound panel", titleWrites == 0)
    player.snapshot.sourceURL = sound.snapshot.youtubeURL; player.snapshot.connected = true
    player.snapshot.title = "Nueva pista"; player.snapshot.playing = true; sound.refresh()
    try c.expect("Track and transport changes still update immediately", titleWrites > 0 && view.current.stringValue == "Nueva pista" && view.play.title == "Pausar")
    view.toggleAdding()
    try c.expect("Local editor changes survive presentation reuse", !view.editor.isHidden)
    sound.report(SoundFailure.unavailable("Error de prueba"))
    try c.expect("Errors invalidate presentation even with identical playback", view.feedback.stringValue.contains("Error de prueba"))
    try sound.setVolume(42)
    try c.expect("Volume changes invalidate presentation", view.volume.doubleValue == 42)
}
