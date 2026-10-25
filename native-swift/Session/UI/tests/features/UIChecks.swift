import AppKit
import Sessions
@testable import SessionUI

func featureUI(_ root: URL, _ checks: Checks) throws {
    for dark in [false, true] {
        for size in [NSSize(width:560, height:660), NSSize(width:420, height:520)] {
            let clock = Clock(), storage = Storage()
            let sessions = try makeSessions(storage: storage, clock: clock)
            let screen = try SessionScreen(commands: sessions, reading: sessions, dark: dark, chrome: .shellOwned)
            let window = NSWindow(contentRect: NSRect(origin:.zero, size:size), styleMask:.borderless, backing:.buffered, defer:false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = screen
            screen.frame.size = size
            screen.layoutSubtreeIfNeeded()
            let name = "\(dark ? "dark" : "light")-\(Int(size.width))"
            screen.configure(minutes:37, kind:"shallow")
            try capture(screen, root.appendingPathComponent(name + "-ready.png"))
            try checks.expect("Metal draw completed", screen.dial.renderingError == nil)
            try dialInputChecks(screen, root, name, checks)
            try gestures(screen, checks)
            try videoPressChecks(screen, root, name, checks)
            try selectionMotionChecks(screen, storage, checks)
            try selectionTimelineChecks(screen, root, name, checks)
            screen.buttons["stopwatch"]!.performClick(nil)
            try checks.expect("Stopwatch idle starts at zero and locks dial", screen.dial.clockText == "0:00" && !screen.dial.acceptsFirstResponder && screen.buttons["edit"]!.isHidden)
            try capture(screen, root.appendingPathComponent(name + "-stopwatch.png"))
            screen.setObjective("Primer recorrido")
            screen.buttons["start"]!.performClick(nil)
            clock.now += 3661000
            screen.pulse()
            try checks.expect("Stopwatch uses active mode and hour dots", screen.dial.clockText == "1:01:01" && screen.dial.hours == 1)
            try capture(screen, root.appendingPathComponent(name + "-hours.png"))
            screen.buttons["pause"]!.performClick(nil)
            try capture(screen, root.appendingPathComponent(name + "-paused.png"))
            screen.buttons["finish"]!.performClick(nil)
            let music = NSRect(x:size.width / 2 - 56, y:size.height - (size.height <= 580 ? 67 : 73), width:112, height:34)
            for key in ["undo", "note"] {
                let button = screen.buttons[key]!
                try checks.expect("Completion footer preserves start and Music \(key)",
                    button.frame.minY == size.height - 32 && button.frame.height == 28
                    && !button.frame.intersects(screen.buttons["start"]!.frame) && !button.frame.intersects(music))
                let hitPoint = screen.convert(NSPoint(x:button.frame.midX, y:button.frame.midY), to:screen.superview)
                try checks.expect("Completion hit testing \(key)", screen.hitTest(hitPoint) === button)
                try checks.expect("Completion keyboard focus \(key)", window.makeFirstResponder(button) && window.firstResponder === button)
            }
            try capture(screen, root.appendingPathComponent(name + "-saved.png"))
            screen.buttons["note"]!.performClick(nil)
            screen.note.stringValue = String(repeating:"a", count:501)
            screen.note.controlTextDidChange(Notification(name:NSTextField.textDidChangeNotification))
            try checks.expect("Note hides start and keeps 500 character limit", screen.buttons["start"]!.isHidden && screen.note.stringValue.count == 500)
            screen.note.stringValue = "Nota B2"
            try checks.expect("Note overlay leaves Music visible and available",
                !screen.note.frame.intersects(music) && ["save-note", "cancel-note"].allSatisfy { !screen.buttons[$0]!.frame.intersects(music) })
            try capture(screen, root.appendingPathComponent(name + "-note.png"))
            screen.buttons["cancel-note"]!.performClick(nil)
            try checks.expect("Cancel note discards text", screen.note.isHidden && sessions.records().first?.result == "")
            screen.buttons["note"]!.performClick(nil)
            screen.note.stringValue = "Nota B2"
            storage.fails = true
            screen.buttons["save-note"]!.performClick(nil)
            try checks.expect("Failed note stays editable", !screen.note.isHidden && sessions.records().first?.result == "")
            try capture(screen, root.appendingPathComponent(name + "-note-error.png"))
            storage.fails = false
            screen.buttons["save-note"]!.performClick(nil)
            screen.buttons["undo"]!.performClick(nil)
            screen.buttons["pause"]!.performClick(nil)
            try checks.expect("Undo resumes with note and separate segment", sessions.snapshot().active?.result == "Nota B2" && sessions.snapshot().active?.segments?.count == 2)
            try checks.expect("Host never visible or active", !window.isVisible && !NSApp.isActive)
        }
    }
}
