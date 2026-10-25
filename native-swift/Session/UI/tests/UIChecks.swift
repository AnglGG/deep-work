import AppKit
import Sessions
import Infrastructure
@testable import SessionUI

func uiChecks(_ root: URL, _ checks: Checks) throws {
    for dark in [false, true] {
        for size in [NSSize(width: 560, height: 660), NSSize(width: 420, height: 520)] {
            let name = "\(dark ? "dark" : "light")-\(Int(size.width))"
            let clock = FixtureClock()
            let sessions = try makeSessions(storage: try fixtureStore(root.appendingPathComponent(name)), clock: clock)
            let screen = try SessionScreen(commands: sessions, reading: sessions, dark: dark)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = screen
            screen.frame.size = size
            screen.layoutSubtreeIfNeeded()
            screen.buttons["shallow"]!.performClick(nil)
            screen.configure(minutes: 37)
            try snapshot(screen, root.appendingPathComponent(name + "-ready.png"))
            if CommandLine.arguments.count > 2 {
                try visualComparison(root.appendingPathComponent(name + "-ready.png"),
                    reference: URL(fileURLWithPath: CommandLine.arguments[2]).appendingPathComponent(name + "-ready.png"),
                    output: root.appendingPathComponent(name + "-comparison.json"))
            }
            try checks.expect(name + " dial geometry matches reference", screen.dial.frame == NSRect(x: size.width == 560 ? 130 : 88, y: size.width == 560 ? 162 : 111, width: size.width == 560 ? 300 : 244, height: size.width == 560 ? 300 : 244))
            let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .shift, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 126)!
            screen.dial.keyDown(with: key)
            try checks.expect(name + " native keyboard changes duration precisely", sessions.snapshot().configuration.minutes == 38)
            try dialGesture(screen, checks, name)
            screen.configure(minutes: 37)
            screen.setObjective("Primer recorrido")
            screen.buttons["start"]!.performClick(nil)
            clock.advance(12)
            screen.refresh()
            try snapshot(screen, root.appendingPathComponent(name + "-running.png"))
            window.makeFirstResponder(screen.buttons["pause"]!)
            try checks.expect(name + " custom action owns focus without AppKit text mask", screen.buttons["pause"]!.focusRingType == .none)
            screen.buttons["pause"]!.performClick(nil)
            try checks.expect(name + " actual controls pause the session", sessions.snapshot().active?.phase == "paused" && sessions.snapshot().elapsedMs == 12000)
            try snapshot(screen, root.appendingPathComponent(name + "-paused.png"))
            screen.buttons["finish"]!.performClick(nil)
            try checks.expect(name + " actual controls finish and persist", sessions.snapshot().active == nil && sessions.records().count == 1 && screen.message == "Guardado")
            try snapshot(screen, root.appendingPathComponent(name + "-saved.png"))
            screen.buttons["note"]!.performClick(nil)
            screen.note.stringValue = "Resultado fixture"
            screen.buttons["save-note"]!.performClick(nil)
            try checks.expect(name + " native note control saves by ID", sessions.records().first?.result == "Resultado fixture")
            screen.buttons["undo"]!.performClick(nil)
            try checks.expect(name + " native undo control restores paused session", sessions.records().isEmpty && sessions.snapshot().active?.phase == "paused")
            try checks.expect(name + " window stays hidden without activation", !window.isVisible && !NSApp.isActive)
        }
    }
}
func snapshot(_ view: NSView, _ url: URL) throws {
    view.layoutSubtreeIfNeeded()
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
        pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = view.bounds.size
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}
