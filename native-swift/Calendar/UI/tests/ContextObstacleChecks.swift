import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

func contextObstacleChecks(_ root: URL, _ checks: Checks) throws {
    for dark in [true, false] { for width in [560, 420, 740] {
        let storage = MemorySettings(), service = Service(), clock = Clock()
        let sessions = try makeSessions(storage: MemorySessions(), clock: clock)
        let original = event("Otra actividad")
        var selected = event("Blockchain", offset: 5400, minutes: 105); selected.eventID = "selected"
        service.events = [original, selected]
        let calendar = try controller(storage, service, sessions, clock); calendar.refresh()
        let screen = CalendarScreen(controller: calendar, size: NSSize(width: width, height: width == 420 ? 520 : 660), dark: dark,
            presentationNow: { Date(timeIntervalSince1970: clock.now/1000) })
        let window = NSWindow(contentRect: screen.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = screen; window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        for state in ["conflict", "warning", "undo"] {
            if state == "conflict" {
                service.events[0].title = "Cambio externo"
                do { _ = try calendar.edit(original, title: "Borrador", start: original.start, end: original.end) } catch {}
            } else {
                calendar.dismissConflict(); screen.feedback = state == "warning" ? "No se pudo actualizar el calendario. Actualiza para reintentar." : ""
                if state == "undo" { _ = try calendar.edit(selected, title: selected.title, start: selected.start, end: selected.end) }
            }
            screen.render(); screen.layoutSubtreeIfNeeded()
            let node = screen.timeline.nodes.first { $0.event.eventID == selected.eventID }!
            screen.scroll.contentView.scroll(to: NSPoint(x: 0, y: node.frame.minY-110))
            let offset = screen.scroll.contentView.bounds.origin
            screen.selectEvent(selected); screen.layoutSubtreeIfNeeded()
            let panel = screen.contextPanel, name = "obstacle-\(dark ? "dark" : "light")-\(width)-\(state)"
            try snapshot(screen, root.appendingPathComponent(name+".png"))
            try checks.check(name+" keeps notices and their actions uncovered", panel.presented && panel.frame.minY >= screen.scroll.frame.minY+8 && panel.frame.maxY <= screen.scroll.frame.maxY-8)
            try checks.check(name+" selection never shifts the viewport", screen.scroll.contentView.bounds.origin == offset)
            if state != "warning" {
                let action = screen.buttons[state == "conflict" ? "keep" : "undo"]!, local = NSPoint(x: action.frame.midX, y: action.frame.midY)
                let hit = screen.hitTest(screen.convert(local, to: screen.superview))
                try checks.check(name+" recovery remains directly clickable", hit === action)
            }
            try checks.check(name+" native and custom focus never stack", [panel.close, panel.start!, panel.edit!].allSatisfy { $0.focusRingType == .none })
            try checks.check(name+" declared focus cycle reaches the named action", panel.close.nextKeyView === panel.start && window.makeFirstResponder(panel.close.nextKeyView) && window.firstResponder === panel.start)
            try snapshot(screen, root.appendingPathComponent(name+"-start-focus.png"))
            window.makeFirstResponder(panel.start.nextKeyView); window.makeFirstResponder(panel.edit.nextKeyView)
            try checks.check(name+" focus cycles back to Close", window.firstResponder === panel.close)
            screen.cancelOperation(nil)
            try checks.check(name+" Escape restores the event and viewport", !panel.presented && window.firstResponder === node && screen.scroll.contentView.bounds.origin == offset)
        }
        try checks.check("Obstacle fixture stays hidden and inactive", !window.isVisible && !NSApp.isActive)
    }}
}
