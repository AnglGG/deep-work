import AppKit
@testable import SoundUI
import SoundDomain

@MainActor func playbackIdentityChecks(_ root: URL, _ c: Checks) throws {
    let storage = MemorySettings(), player = Player()
    let sound = try SoundController(storage: storage, engine: player, audioControl: SessionControl())
    try sound.choose(.youtube)
    try sound.add("https://youtube.com/playlist?list=PLoldsource01 https://youtube.com/playlist?list=PLnewsource02")
    try sound.selectSource("list:PLoldsource01")
    let selectedURL = sound.snapshot.youtubeURL
    let activeURL = sound.snapshot.library[1].url
    player.snapshot.sourceURL = activeURL; player.snapshot.title = "Audio confirmado diferente"
    player.snapshot.loading = true; player.snapshot.playing = false
    sound.refresh()
    let view = SoundPanel(controller: sound)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 520), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    view.appearance = NSAppearance(named: .darkAqua); view.layoutSubtreeIfNeeded()
    try c.expect("Engine identity stays separate from different desired URL", view.current.stringValue == "Audio confirmado diferente"
        && view.playbackState.stringValue == "Otra lista en pausa · «Reproducir» cambia a la elegida"
        && view.libraryRows["list:PLoldsource01"]!.active && !view.libraryRows["list:PLnewsource02"]!.active)
    try c.expect("Transport and shuffle require the matching engine capability", !view.previous.isEnabled && !view.next.isEnabled && !view.shuffle.isEnabled)
    try c.expect("Main playback names the selection it will load", view.play.title == "Reproducir"
        && view.play.accessibilityLabel() == "Reproducir selección de YouTube")
    try capture(view, root.appendingPathComponent("dark-compact-distinct-playback.png"))
    view.play.performClick(nil)
    try c.expect("Listen invokes the real owner to connect desired URL", player.sourceURL == selectedURL)
    try c.expect("Playback identity fixture remains hidden", !window.isVisible && !NSApp.isActive)
}
