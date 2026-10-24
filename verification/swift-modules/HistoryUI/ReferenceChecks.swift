import AppKit
import Sessions
import Progress
import HistoryUI

func referenceChecks(_ root: URL, _ checks: Checks) throws {
    let references = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("reference")
    for dark in [false, true] {
        for width in [560, 420] {
            let name = "\(dark ? "dark" : "light")-\(width)"
            let directory = root.appendingPathComponent("reference-" + name)
            let store = try FixtureStore(directory)
            try store.save(SessionsArchive(configuration: SessionConfiguration(), active: nil, records: referenceRecords()))
            let clock = Clock(); clock.now = 1792878609000
            let sessions = try makeSessions(storage: store, clock: clock)
            var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
            let progress = ProgressController(reading: sessions, storage: Settings(directory), calendar: calendar,
                now: { Date(timeIntervalSince1970: clock.now / 1000) })
            let commands = try makeSessionHistory(reading: sessions)
            let screen = HistoryScreen(reading: sessions, commands: commands, progress: progress, dark: dark, transparent: true)
            let height = width == 560 ? 660 : 520, top = width == 560 ? 52 : 36, bottom = width == 560 ? 88 : 80
            let host = ReferenceHost(frame: NSRect(x: 0, y: 0, width: width, height: height)); host.dark = dark
            let window = NSWindow(contentRect: host.bounds, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = host; host.addSubview(screen)
            screen.frame = NSRect(x: 0, y: top, width: width, height: height - top - bottom)
            host.layoutSubtreeIfNeeded()
            try checks.expect(name + " reference total matches legacy fixture", try progress.snapshot().totalMs == 19020000 && progress.snapshot().objectives.count == 9)
            for state in ["history", "history-hover", "history-objectives"] {
                if state == "history-hover" {
                    let event = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 1, trackingNumber: 0, userData: nil)!
                    find(screen, "chart-day-6")?.mouseEntered(with: event)
                }
                if state == "history-objectives", let scroll = screen.subviews.first as? NSScrollView,
                   let heading = scroll.documentView?.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.stringValue == "Por objetivo" }) {
                    window.makeFirstResponder(find(screen, "period-week"))
                    try checks.expect(name + " reference objective state includes actual keyboard focus", window.firstResponder === find(screen, "period-week"))
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: heading.frame.minY - 7))
                }
                let png = root.appendingPathComponent(name + "-reference-" + state + ".png")
                try snapshot(host, png)
                try compareReference(png, references.appendingPathComponent(name + "-" + state + ".png"),
                    CGRect(x: 64, y: top * 2, width: (width - 64) * 2, height: (height - top - bottom) * 2),
                    root.appendingPathComponent(name + "-" + state + "-comparison.json"))
            }
        }
    }
}
