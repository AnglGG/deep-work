import AppKit
import Sessions
import Infrastructure
@testable import SessionUI

func hostChecks(_ root: URL, _ checks: Checks) throws {
    let sessions = try makeSessions(storage: try fixtureStore(root.appendingPathComponent("host")), clock: FixtureClock())
    let reference = try SessionScreen(commands: sessions, reading: sessions, dark: false)
    let hosted = try SessionScreen(commands: sessions, reading: sessions, dark: false, chrome: .shellOwned)
    var images: [NSBitmapImageRep] = []
    for (name, screen) in [("reference", reference), ("shell", hosted)] {
        let window = NSWindow(contentRect: screen.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = screen
        let output = root.appendingPathComponent("host-" + name + ".png")
        try snapshot(screen, output)
        images.append(NSBitmapImageRep(data: try Data(contentsOf: output))!)
        try checks.expect("Host screen stays hidden", !window.isVisible && !NSApp.isActive)
    }
    var headerDifferences = 0, footerDifferences = 0, centerDifferences = 0
    for y in stride(from: 0, to: images[0].pixelsHigh, by: 2) {
        for x in stride(from: 0, to: images[0].pixelsWide, by: 2) {
            if images[0].colorAt(x: x, y: y) != images[1].colorAt(x: x, y: y) {
                if y < 100 { headerDifferences += 1 }
                else if y > 1160 { footerDifferences += 1 }
                else { centerDifferences += 1 }
            }
        }
    }
    try checks.expect("Shell owns header and music chrome without duplicating B1", headerDifferences > 0 && footerDifferences > 0)
    try checks.expect("Hosting preserves session layout and center pixels", reference.dial.frame == hosted.dial.frame && centerDifferences == 0)
    hosted.buttons["start"]!.performClick(nil)
    try checks.expect("Hosted screen still dispatches session controls", sessions.snapshot().active != nil)
}
