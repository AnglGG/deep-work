import AppKit
import Sessions
import Progress
import HistoryUI

func uiChecks(_ root: URL, _ checks: Checks) throws {
    for dark in [false, true] {
        for size in [NSSize(width: 560, height: 660), NSSize(width: 420, height: 520)] {
            let name = "\(dark ? "dark" : "light")-\(Int(size.width))"
            let directory = root.appendingPathComponent(name)
            let store = try FixtureStore(directory), clock = Clock(), settings = Settings(directory)
            let sessions = try makeSessions(storage: store, clock: clock)
            let history = try makeSessionHistory(reading: sessions)
            let progress = ProgressController(reading: sessions, storage: settings, exporter: store, now: { Date(timeIntervalSince1970: clock.now / 1000) })
            let screen = HistoryScreen(reading: sessions, commands: history, progress: progress, dark: dark,
                exportDestination: DirectoryProgressExport(directory: directory))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = screen; screen.frame.size = size; screen.layoutSubtreeIfNeeded()
            try snapshot(screen, root.appendingPathComponent(name + "-empty.png"))
            try seed(sessions, clock: clock)
            screen.refresh(); screen.layoutSubtreeIfNeeded()
            try snapshot(screen, root.appendingPathComponent(name + "-history.png"))
            let id = sessions.records()[0].id
            try click(screen, "edit-" + id)
            (find(screen, "editor-note") as! NSTextField).stringValue = "Descartar"
            try click(screen, "editor-cancel")
            try checks.expect(name + " cancel keeps confirmed record", (sessions.records()[0].result ?? "").isEmpty)
            try click(screen, "edit-" + id)
            (find(screen, "editor-note") as! NSTextField).stringValue = "Nota guardada"
            (find(screen, "editor-objective") as! NSTextField).stringValue = "Revisar entrega"
            store.fails = true
            try click(screen, "editor-save")
            try checks.expect(name + " failed save keeps editor and confirmed data", find(screen, "editor-save") != nil && (sessions.records()[0].result ?? "").isEmpty)
            try snapshot(screen, root.appendingPathComponent(name + "-save-failed.png"))
            store.fails = false
            try click(screen, "editor-save")
            try checks.expect(name + " save handler commits note and objective", sessions.records()[0].result == "Nota guardada" && sessions.records()[0].objective == "Revisar entrega")
            try click(screen, "details-" + id)
            if let row = find(screen, "delete-" + id)?.superview,
               let note = row.subviews.first(where: { $0.identifier?.rawValue == "note" }) { note.scrollToVisible(note.bounds) }
            try snapshot(screen, root.appendingPathComponent(name + "-details.png"))
            let total = try progress.snapshot().totalMs
            store.fails = true
            try click(screen, "delete-" + id)
            try checks.expect(name + " failed delete leaves records and totals", try progress.snapshot().totalMs == total && sessions.records().count == 2)
            try snapshot(screen, root.appendingPathComponent(name + "-delete-failed.png"))
            store.fails = false
            try click(screen, "delete-" + id)
            try checks.expect(name + " delete button reduces totals", try progress.snapshot().totalMs == total - 600000 && sessions.records().count == 1)
            try snapshot(screen, root.appendingPathComponent(name + "-deleted.png"))
            store.fails = true
            try click(screen, "history-undo")
            try checks.expect(name + " failed undo retains retry and confirmed deletion", sessions.records().count == 1 && find(screen, "history-undo") != nil)
            try snapshot(screen, root.appendingPathComponent(name + "-undo-failed.png"))
            store.fails = false
            try click(screen, "history-undo")
            try checks.expect(name + " undo button restores session and totals", try progress.snapshot().totalMs == total && sessions.records().count == 2)
            try click(screen, "history-options")
            try click(screen, "goal-up")
            try checks.expect(name + " objective grouping removed without losing titles", find(screen, "period-today") == nil && !hasText(screen, "Por objetivo"))
            try click(screen, "history-export")
            try checks.expect(name + " real goal period export controls", try progress.snapshot().goalMinutes == 210 && FileManager.default.fileExists(atPath: directory.appendingPathComponent("deep-work.json").path))
            try snapshot(screen, root.appendingPathComponent(name + "-options.png"))
            try click(screen, "chart-day-6")
            try snapshot(screen, root.appendingPathComponent(name + "-day.png"))
            try click(screen, "edit-" + id)
            let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)!
            screen.keyDown(with: escape)
            try checks.expect(name + " local Escape cancels editor", find(screen, "editor-save") == nil)
            try checks.expect(name + " app remains inactive and window hidden", !NSApp.isActive && !window.isVisible)
        }
    }
}
