import AppKit
@testable import SoundUI
import SoundDomain

@MainActor func designChecks(_ root: URL, _ c: Checks) throws {
    let storage = MemorySettings(), player = Player()
    let sound = try SoundController(storage: storage, engine: player, audioControl: SessionControl())
    let view = SoundPanel(controller: sound)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 520), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    try sound.choose(.music)
    player.snapshot.trackID = "one"; player.snapshot.title = "Una pista"; sound.refresh()
    click(view, "sound-youtube"); view.layoutSubtreeIfNeeded()
    try c.expect("YouTube selection never mislabels previous local audio as YouTube playing",
        view.current.stringValue == "Una pista" && view.playbackState.stringValue.contains("Último audio") && !player.snapshot.playing)
    click(view, "youtube-add-toggle")
    view.editor.stringValue = "Borrador sin perder"
    view.refresh(); click(view, "youtube-add-toggle"); click(view, "youtube-add-toggle")
    try c.expect("Add disclosure and playback refresh retain draft", view.editor.stringValue == "Borrador sin perder")
    view.setExpanded(false); view.setExpanded(true); view.refresh()
    try c.expect("Closing the panel retains the unfinished add draft", view.editor.stringValue == "Borrador sin perder")
    click(view, "youtube-save")
    try c.expect("Unrecognized add retains draft and explains result", view.editor.stringValue == "Borrador sin perder" && !view.feedback.stringValue.isEmpty)
    view.editor.stringValue = "https://youtube.com/playlist?list=PLabcdefghij"
    click(view, "youtube-save"); sound.clearMessage(); view.refresh()
    try c.expect("Transport never sends YouTube commands to a local snapshot", !view.previous.isEnabled && !view.next.isEnabled && !view.shuffle.isEnabled
        && view.play.title == "Escuchar")
    let row = view.libraryRows.values.first!
    try c.expect("Untitled lists have human names and exact accessible link", row.select.title == "Lista guardada 1"
        && row.select.accessibilityHelp()?.contains("PLabcdefghij") == true)
    try sound.selectSource("list:PLabcdefghij")
    player.snapshot.title = "Lista confirmada"; player.snapshot.playing = true; sound.refresh()
    try c.expect("Confirmed engine title and playback status lead the panel", view.current.stringValue == "Lista confirmada"
        && view.playbackState.stringValue == "YouTube · Reproduciendo")
    player.snapshot.connected = false; player.snapshot.error = "Sin conexión"; sound.refresh()
    try c.expect("Disconnected playback keeps its real title and recovery", view.current.stringValue == "Lista confirmada"
        && view.playbackState.stringValue == "YouTube · Sin conexión" && !view.retry.isHidden)
    click(view, "youtube-connect")
    try c.expect("Retry uses real controller capability and clears the failure", player.snapshot.connected && player.snapshot.error.isEmpty)
    player.snapshot.loading = true; sound.refresh()
    view.editor.stringValue = "https://youtu.be/bbbbbbbbbbb"
    click(view, "youtube-cancel")
    try c.expect("Cancel connection preserves add draft", view.editor.stringValue == "https://youtu.be/bbbbbbbbbbb")
    player.snapshot.loading = false; player.snapshot.playing = false; sound.refresh()
    click(view, "youtube-add-toggle")
    click(view, "sound-pink"); let playing = player.snapshot.playing
    click(view, "sound-youtube"); click(view, "sound-noise")
    try c.expect("Noise group remembers subtype without implicit playback", sound.snapshot.sound == .pink && player.snapshot.playing == playing)
    view.appearance = NSAppearance(named: .darkAqua)
    try capture(view, root.appendingPathComponent("dark-compact-noise.png"))
    click(view, "sound-youtube"); view.layoutSubtreeIfNeeded()
    let origin = view.content.frame.origin, offset = view.scroll.contentView.bounds.origin
    window.makeFirstResponder(view.options); click(view, "sound-settings"); view.layoutSubtreeIfNeeded()
    try c.expect("Options preserve panel anchor, scroll and focus", view.content.frame.origin == origin
        && view.scroll.contentView.bounds.origin == offset && window.firstResponder === view.options)
    try soundLayoutChecks(view, c, "compact-options")
    try capture(view, root.appendingPathComponent("compact-options.png"))
    try c.expect("Source choices remain readable targets at compact width", [view.noise, view.choices[3], view.choices[4], view.choices[5]].allSatisfy {
        $0.frame.width >= 70 && $0.frame.height >= 28 && ($0.font?.pointSize ?? 0) >= 11
    })
    click(view, "youtube-add-toggle")
    try sound.add("https://youtu.be/bbbbbbbbbbb")
    player.snapshot.loading = true; player.snapshot.error = "Sin conexión. Reintenta."; sound.refresh()
    try sound.remove("list:PLabcdefghij"); view.refresh(); view.layoutSubtreeIfNeeded()
    try soundLayoutChecks(view, c, "compact-combined-recovery")
    try c.expect("Combined recovery actions have room and bounded panel scroll", !view.cancel.frame.intersects(view.undo.frame)
        && !view.cancel.frame.intersects(view.retry.frame) && view.bounds.contains(view.viewport.frame))
    try capture(view, root.appendingPathComponent("compact-combined-recovery.png"))
    try c.expect("Hidden fixture never activates", !window.isVisible && !NSApp.isActive)
}
