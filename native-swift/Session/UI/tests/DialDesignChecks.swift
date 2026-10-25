import AppKit
import Sessions
@testable import SessionUI

func dialDesignChecks(_ root: URL, _ checks: Checks) throws {
    for width in [420, 490, 560] { for dark in [false, true] {
        for mode in ["timer", "stopwatch"] { for kind in ["deep", "shallow"] {
            let name = "\(dark ? "dark" : "light")-\(width)-\(mode)-\(kind)"
            let clock = FixtureClock()
            let sessions = try makeSessions(storage: try fixtureStore(root.appendingPathComponent(name)), clock: clock)
            let screen = try SessionScreen(commands: sessions, reading: sessions, dark: dark)
            let size = NSSize(width: width, height: width == 420 ? 520 : width == 490 ? 590 : 660)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.contentView = screen
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            screen.dial.reduceMotion = dark
            screen.configure(minutes: 1440, mode: mode, kind: kind)
            screen.layoutSubtreeIfNeeded()
            try snapshot(screen, root.appendingPathComponent(name + "-design-ready.png"))
            screen.buttons["start"]!.performClick(nil)
            clock.advance(mode == "timer" ? 12 : 43199); screen.pulse()
            for phase in ["running", "paused", "resumed"] {
                if phase != "running" { screen.buttons["pause"]!.performClick(nil) }
                screen.layoutSubtreeIfNeeded()
                let dial = screen.dial
                for (index, line) in dial.contextLines.enumerated() {
                    let textWidth = (line as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: index == 0 ? .regular : .medium)]).width
                    try checks.expect(name + phase + " full context fits inset glass chord", textWidth <= dial.contextRect(line: index).width
                        && dial.contextRect(line: index).maxY < dial.bounds.height * 0.79)
                }
                try checks.expect(name + phase + " active clock and context reflect real phase", dial.paused == (phase == "paused")
                    && dial.kind == (kind == "deep" ? "profundo" : "superficial"))
                window.makeFirstResponder(screen.buttons["pause"]!)
                try checks.expect(name + phase + " action suppresses independent native focus mask", screen.buttons["pause"]!.focusRingType == .none)
                try snapshot(screen, root.appendingPathComponent(name + "-design-" + phase + ".png"))
            }
            if mode == "stopwatch" {
                clock.advance(1); screen.pulse()
                try checks.expect(name + " 12h safety limit persists exact time", sessions.snapshot().active == nil
                    && sessions.records().first?.elapsedMs == 43200000)
            }
            try checks.expect(name + " fixture stays hidden and inactive", !window.isVisible && !NSApp.isActive)
        }}
    }}
}
