import AppKit
import QuartzCore
import Sessions
import CalendarDomain
@testable import CalendarUI

func contextPanelChecks(_ root: URL, _ checks: Checks) throws {
    for dark in [false, true] { for width in [420, 560, 740] {
        let storage = MemorySettings(), service = Service(), clock = Clock()
        let sessions = try makeSessions(storage: MemorySessions(), clock: clock)
        let old = event("Preparar entrega", offset: -1800, minutes: 30)
        var notes = event("Revisar notas", offset: 1800, minutes: 30); notes.eventID = "notes"
        service.events = [old, notes]
        let calendar = try controller(storage, service, sessions, clock); calendar.refresh()
        var started: [String] = []
        let screen = CalendarScreen(controller: calendar, size: NSSize(width: width, height: width == 420 ? 520 : 660), dark: dark,
            presentationNow: { Date(timeIntervalSince1970: clock.now/1000) }, onStart: { choice in started.append(choice.plannedEvent.eventID) })
        let window = NSWindow(contentRect: screen.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = screen; window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        screen.layoutSubtreeIfNeeded()
        let node = screen.timeline.nodes.first { $0.event.eventID == notes.eventID }!
        screen.scroll.contentView.scroll(to: NSPoint(x: 0, y: node.frame.minY-160))
        let scroll = screen.scroll.contentView.bounds.origin, rect = node.convert(node.bounds, to: screen)
        screen.selectEvent(notes); screen.layoutSubtreeIfNeeded()
        let panel = screen.contextPanel, name = "context-\(dark ? "dark" : "light")-\(width)"
        try checks.check(name+" selecting preserves viewport and event geometry", screen.scroll.contentView.bounds.origin == scroll && node.convert(node.bounds, to: screen) == rect)
        try checks.check(name+" single named action is in the selected panel", panel.presented && screen.buttons["start-plan"] === panel.start && panel.start.isDescendant(of: panel) && panel.start.title == "Empezar «Revisar notas»")
        try checks.check(name+" popup clears Shell navigation and calendar footer", screen.bounds.contains(panel.frame) && panel.frame.minY >= screen.titleY && panel.frame.maxY <= screen.scroll.frame.maxY)
        try snapshot(screen, root.appendingPathComponent(name+"-notes.png"))
        try checks.check(name+" short popup leaves selected block visible", !panel.frame.intersects(rect))
        let obsoleteStart = panel.start.handler
        screen.selectEvent(old); obsoleteStart()
        try checks.check(name+" obsolete action cannot start another selection", started.isEmpty && panel.start.title == "Empezar «Preparar entrega»")
        panel.start.performClick(nil)
        try checks.check(name+" named action starts precisely the older occurrence", started == [old.eventID] && service.events == [old, notes] && service.writes == 0)
        screen.selectEvent(notes); panel.edit.performClick(nil); screen.layoutSubtreeIfNeeded()
        try checks.check(name+" editor reuses selection without moving calendar", screen.editor?.event == notes && !panel.presented && screen.scroll.contentView.bounds.origin == scroll)
        screen.editor!.title.stringValue = "Borrador conservado"; screen.refresh()
        try checks.check(name+" refresh keeps the native editor draft", screen.editor?.title.stringValue == "Borrador conservado")
        screen.closeEditor(); screen.layoutSubtreeIfNeeded()
        try checks.check(name+" closing editor restores source focus and viewport", window.firstResponder === screen.editorNode() && screen.scroll.contentView.bounds.origin == scroll && panel.presented)
        panel.close.performClick(nil)
        try checks.check(name+" closing detail clears action and keeps source focus", !panel.presented && screen.selected == nil && window.firstResponder === node && screen.scroll.contentView.bounds.origin == scroll)
        screen.selectEvent(notes); screen.timeline.mouseDown(with: localMouse(.leftMouseDown, point: NSPoint(x: screen.scroll.frame.minX+4, y: screen.scroll.frame.maxY-8), screen: screen, window: window))
        try checks.check(name+" outside click dismisses without creating an event", !panel.presented && screen.editor == nil && service.writes == 0)
        screen.selectEvent(notes); screen.cancelOperation(nil)
        try checks.check(name+" Escape returns to selected event", !panel.presented && window.firstResponder === node)
        notes.title = String(repeating: "Revisar notas y decisiones del equipo ", count: 4); service.events = [old, notes]; screen.refresh(); screen.selectEvent(notes)
        screen.layoutSubtreeIfNeeded()
        try checks.check(name+" long action retains full accessible name", panel.start.accessibilityLabel() == "Empezar «\(notes.title)»" && panel.start.frame.maxX <= panel.body.bounds.width)
        try snapshot(screen, root.appendingPathComponent(name+"-long.png"))
        service.events = [old]; screen.refresh()
        try checks.check(name+" vanished source removes contextual action", !panel.presented)
        try checks.check(name+" no fixture steals desktop focus", !window.isVisible && !NSApp.isActive)
    }}
    try contextMotionChecks(checks)
}

private func localMouse(_ type: NSEvent.EventType, point: NSPoint, screen: CalendarScreen, window: NSWindow) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: screen.convert(point, to: nil), modifierFlags: [], timestamp: 1,
        windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
}

private func contextMotionChecks(_ checks: Checks) throws {
    let view = CalendarPopover(frame: .zero)
    view.animationVisible = { true }; view.reduceMotion = { false }
    let target = NSRect(x: 50, y: 80, width: 280, height: 180), anchor = NSRect(x: 80, y: 280, width: 100, height: 40)
    view.present(at: target, from: anchor)
    let opening = view.layer!.animation(forKey: "calendar-popover") as! CAAnimationGroup
    try checks.check("Context entrance is 220ms with anchored position and opacity", opening.duration == 0.22 && opening.animations?.count == 2 && view.frame == target)
    view.dismiss()
    try checks.check("Dismissal immediately disables hit testing", !view.presented && view.hitTest(NSPoint(x: 80, y: 100)) == nil)
    let closing = view.layer!.animation(forKey: "calendar-popover") as! CAAnimationGroup
    try checks.check("Closing responds in 100ms without waiting for cleanup", closing.duration == 0.10 && view.layer!.opacity == 0)
    view.layer!.removeAnimation(forKey: "calendar-popover")
    try checks.check("Expired exit animation cannot flash while cleanup is delayed", !view.isHidden && !view.presented && view.layer!.opacity == 0)
    view.present(at: target.offsetBy(dx: 20, dy: 0), from: anchor, changed: true)
    RunLoop.current.run(until: Date().addingTimeInterval(0.16))
    try checks.check("A previous close cannot hide a reopened panel", view.presented && !view.isHidden && view.layer!.opacity == 1)
    view.reduceMotion = { true }; view.present(at: target, from: anchor, changed: true)
    let reduced = view.layer!.animation(forKey: "calendar-popover") as! CAAnimationGroup
    try checks.check("Reduce Motion keeps only an 80ms fade", reduced.duration == 0.08 && reduced.animations?.count == 1 && (reduced.animations?.first as? CABasicAnimation)?.keyPath == "opacity")
    view.dismiss(animated: false)
    try checks.check("Immediate dismissal removes all pending animation", view.isHidden && view.layer?.animation(forKey: "calendar-popover") == nil)
}
