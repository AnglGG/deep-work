import AppKit
@testable import SoundUI
import SoundDomain

@MainActor func noiseRedesignChecks(_ root: URL, _ c: Checks) throws {
    let storage = MemorySettings(), player = Player()
    let sound = try SoundController(storage: storage, engine: player, audioControl: SessionControl())
    let view = SoundPanel(controller: sound)
    view.externallyHosted = true
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 520), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = view
    func key(_ button: NSButton, _ code: UInt16) {
        window.makeFirstResponder(button)
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        button.keyDown(with: event)
    }
    click(view, "sound-noise"); click(view, "sound-pink"); view.layoutSubtreeIfNeeded()
    try c.expect("Noise subtype is one checked row beneath one source selection", sound.snapshot.sound == .pink
        && view.noise.state == .on && (view.noise.accessibilityValue() as? NSNumber)?.intValue == 1
        && (view.choices[1].accessibilityValue() as? NSNumber)?.intValue == 1 && view.choices.prefix(3).filter { $0.state == .on }.count == 1
        && view.choices.prefix(3).allSatisfy { ($0 as! SoundButton).selectionRow && $0.frame.width == 320 })
    click(view, "sound-play")
    try c.expect("Noise play confirms engine and visible state", player.snapshot.playing && view.play.title == "Pausar"
        && view.current.stringValue == "Ruido rosa" && view.playbackState.stringValue == "Reproduciendo")
    click(view, "sound-play")
    try c.expect("Noise pause confirms engine and visible state", !player.snapshot.playing && view.play.title == "Reproducir")
    view.volume.doubleValue = 100; view.volumeChanged(); view.layoutSubtreeIfNeeded()
    let percentage = view.volumeValue.frame
    try c.expect("Full volume reaches owner and fixed tabular percentage", sound.snapshot.volume == 100 && view.volumeValue.stringValue == "100%"
        && view.volume.frame.width == 320 && !view.volume.frame.intersects(view.volumeValue.frame))
    view.volume.doubleValue = 9; view.volumeChanged(); view.layoutSubtreeIfNeeded()
    try c.expect("Percentage never shifts at digit boundaries", view.volumeValue.stringValue == "9%" && view.volumeValue.frame == percentage)
    let anchor = view.viewport.frame.maxY
    window.makeFirstResponder(view.keep); click(view, "sound-keep"); view.layoutSubtreeIfNeeded()
    try c.expect("Keep ON means pauseSound false with full accessible label", !sound.snapshot.pauseSound && view.keep.state == .on
        && (view.keep.accessibilityValue() as? NSNumber)?.intValue == 1 && view.keep.accessibilityLabel() == "Seguir sonando al pausar la sesión" && window.firstResponder === view.keep)
    click(view, "sound-keep")
    try c.expect("Keep OFF means pauseSound true", sound.snapshot.pauseSound && view.keep.state == .off && (view.keep.accessibilityValue() as? NSNumber)?.intValue == 0)
    key(view.choices[1], 119)
    try c.expect("Noise End focuses white", sound.snapshot.sound == .white && window.firstResponder === view.choices[2])
    key(view.choices[2], 115); key(view.choices[0], 125)
    try c.expect("Noise Home and arrows stay within visible subtype rows", sound.snapshot.sound == .pink && window.firstResponder === view.choices[1])
    key(view.noise, 124)
    try c.expect("Source arrow skips hidden subtype buttons", sound.snapshot.sound == .music && window.firstResponder === view.choices[3])
    key(view.choices[3], 119); view.layoutSubtreeIfNeeded()
    try c.expect("Source End selects Silence with source-only content", sound.snapshot.sound == .silent && window.firstResponder === view.choices[5]
        && view.play.isHidden && view.keep.isHidden && view.current.isHidden && view.content.frame.height == 54)
    key(view.choices[5], 115); view.layoutSubtreeIfNeeded()
    try c.expect("Source Home restores last noise without moving anchor", sound.snapshot.sound == .pink
        && window.firstResponder === view.noise && view.viewport.frame.maxY == anchor)
    try sound.setVolume(100)
    for (theme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        for dimensions in [NSSize(width: 420, height: 520), NSSize(width: 490, height: 590), NSSize(width: 560, height: 660)] {
            window.setContentSize(dimensions); view.frame.size = dimensions; view.appearance = NSAppearance(named: appearance)
            view.layoutSubtreeIfNeeded()
            let name = "b1-\(theme)-\(Int(dimensions.width))x\(Int(dimensions.height))"
            try soundLayoutChecks(view, c, name)
            try c.expect("Hosted panel reserves header and fixed pointer " + name, view.viewport.frame.minY >= (dimensions.height <= 560 ? 44 : 60)
                && view.pointer.frame.size == NSSize(width: 16, height: 8) && view.pointer.frame.minY == view.viewport.frame.maxY - 1)
            try capture(view, root.appendingPathComponent(name + "-noise-focus.png"))
            click(view, "sound-silent"); view.layoutSubtreeIfNeeded()
            try capture(view, root.appendingPathComponent(name + "-silence.png"))
            click(view, "sound-noise")
        }
    }
    try c.expect("Noise fixture remains hidden and silent", !window.isVisible && !NSApp.isActive)
}
