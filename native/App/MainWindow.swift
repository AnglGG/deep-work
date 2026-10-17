import AppKit

final class MainWindow: NSWindow {
    init(content: NSView, configuredAppearance: NSAppearance?, frameAutosaveName: String) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        title = "Deep Work"
        appearance = configuredAppearance
        minSize = NSSize(width: 420, height: 520)
        contentView = content
        isReleasedWhenClosed = false
        backgroundColor = NSColor(name: nil) {
            $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(calibratedWhite: 0.067, alpha: 1) : NSColor(calibratedWhite: 0.98, alpha: 1)
        }
        setFrameAutosaveName(frameAutosaveName)
        center()
    }
}
