import AppKit
import Sessions
import SessionUI
import Infrastructure
@testable import AppShell

func visualChecks(_ root: URL, _ checks: Checks) throws {
    for dark in [false, true] {
        for size in [NSSize(width: 560, height: 660), NSSize(width: 420, height: 520)] {
            let name = "\(dark ? "dark" : "light")-\(Int(size.width))"
            let directory = root.appendingPathComponent(name); try seed(directory, appearance: dark ? "dark" : "light")
            let clock = Clock(), owner = try makeSessions(storage: CompatibleSessionStore(directory: directory), clock: Clock())
            try owner.configure(SessionConfiguration(minutes: 37, kind: "shallow"))
            let screen = try SessionScreen(commands: owner, reading: owner, dark: dark, chrome: .shellOwned)
            let reference = try SessionScreen(commands: owner, reading: owner, dark: dark)
            let host = try ShellHost(commands: owner, reading: owner, clock: clock,
                appearance: makeShellAppearanceStorage(directory: directory),
                slots: ShellSlots(session: ShellContent(view: screen, refresh: { screen.refresh() }),
                    history: ShellContent(view: NSView()), calendar: ShellContent(view: NSView()), sound: ShellContent(view: NSView())),
                factories: ShellAdapterFactories(pulse: { Pulse() }))
            let window = ShellWindowController(host: host, size: size)
            let refWindow = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            refWindow.isReleasedWhenClosed = false; refWindow.appearance = host.view.appearance
            // Same backing colour space as the main window, so only the nesting differs between the two.
            refWindow.colorSpace = window.window.colorSpace
            refWindow.contentView = reference; reference.frame.size = size
            host.view.frame.size = size
            try rasterDiagnostics(reference, host.view, root, name, checks)
            // Compare identical AppKit nesting. A root view and a child view follow
            // different raster paths even with identical opaque drawing (see report).
            let referenceHost = NSView(frame: reference.bounds)
            refWindow.contentView = referenceHost; referenceHost.addSubview(reference)
            reference.frame = referenceHost.bounds
            try snapshot(referenceHost, root.appendingPathComponent(name + "-reference.png"))
            try snapshot(host.view, root.appendingPathComponent(name + "-ready.png"))
            try centerCheck(root, name, size, checks)
            let start = screen.subviews.compactMap { $0 as? NSButton }.first { $0.title.hasPrefix("Empezar") }!
            start.performClick(nil); host.refresh()
            try checks.expect(name + " hosted SessionScreen button starts actual session", owner.snapshot().active != nil)
            try snapshot(host.view, root.appendingPathComponent(name + "-running.png"))
            host.perform(.pause)
            try snapshot(host.view, root.appendingPathComponent(name + "-paused.png"))
            host.view.buttons[1].performClick(nil)
            try snapshot(host.view, root.appendingPathComponent(name + "-history-slot.png"))
            try checks.expect(name + " mini clock visible over injected History", !host.view.mini.isHidden)
            host.navigate(.session); host.perform(.finish)
            try snapshot(host.view, root.appendingPathComponent(name + "-finished.png"))
            try checks.expect(name + " fixture stays hidden and inactive", !window.window.isVisible && !refWindow.isVisible && !NSApp.isActive)
        }
    }
}
func centerCheck(_ root: URL, _ name: String, _ size: NSSize, _ checks: Checks) throws {
    let lhs = NSBitmapImageRep(data: try Data(contentsOf: root.appendingPathComponent(name + "-reference.png")))!
    let rhs = NSBitmapImageRep(data: try Data(contentsOf: root.appendingPathComponent(name + "-ready.png")))!
    let header = size.height <= 580 ? 36 : 52, footer = size.height <= 580 ? 80 : 88
    var differences = 0, chromeDifferences = 0
    for y in stride(from: 0, to: lhs.pixelsHigh, by: 2) {
        for x in stride(from: 0, to: lhs.pixelsWide, by: 2) {
            if lhs.colorAt(x: x, y: y) != rhs.colorAt(x: x, y: y) {
                if y >= header * 2 && y < Int(size.height - CGFloat(footer)) * 2 { differences += 1 }
                else { chromeDifferences += 1 }
            }
        }
    }
    try checks.expect(name + " shell preserves all sampled center pixels and chrome bands", differences == 0)
    let report: [String: Any] = ["centerSampleDifferences": differences, "chromeSampleDifferences": chromeDifferences,
        "headerPoints": header, "footerPoints": footer, "legacyVisualParity": false,
        "reference": name + "-reference.png", "actual": name + "-ready.png"]
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted]).write(to: root.appendingPathComponent(name + "-geometry.json"))
}
