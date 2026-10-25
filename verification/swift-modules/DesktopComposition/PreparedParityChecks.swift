import AppKit
import NativeApp
import Sessions
import AppShell
import DesktopComposition
import CalendarDomain
@testable import SessionUI
@testable import CalendarUI

@MainActor func preparedParity(_ app: DesktopApplication, _ runtime: NativeRuntime, _ service: CalendarServiceFake,
    _ window: ShellWindowController, _ clock: Clock, _ root: URL, _ name: String,
    _ check: (String, Bool) throws -> Void) throws {
        let iso = ISO8601DateFormatter(), start = Date(timeIntervalSince1970: clock.now/1000)
        let first = CalendarEvent(eventID: "parity-plan", calendarID: "work", title: "Preparar la presentación del proyecto con un título largo",
            start: iso.string(from: start), end: iso.string(from: start.addingTimeInterval(5400)))
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        service.events = [first, CalendarEvent(eventID: "tomorrow", calendarID: "work", title: "Revisión del proyecto con el equipo",
            start: iso.string(from: tomorrow), end: iso.string(from: tomorrow.addingTimeInterval(1800)))]
        try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
        service.onChange(.storeChanged)
        app.shell.navigate(.calendar)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-calendar.png"))
        app.shell.navigate(.session)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-prepared.png"))
        try check(name + " prepared objective remains inside the visible viewport", app.session.convert(app.session.objective.bounds, from: app.session.objective).minY >= app.session.contextScroll.frame.minY)
        let context = descendants(app.shell.view).compactMap { $0 as? CalendarPreparationView }.first!
        try check(name + " preparation is inline with one primary start", !context.isHidden && find("Empezar bloque    ⌘ ↵", in: app.session) != nil && context.controls[0].isHidden)
        try check(name + " disclosure follows primary action in same flow", app.session.contextFooter!.frame.minY >= app.session.buttons["start"]!.frame.maxY + 4)
        let visible = app.session.contextScroll.documentVisibleRect
        try check(name + " prepared primary and disclosure are visible without scrolling", visible.contains(app.session.buttons["start"]!.frame) && visible.contains(NSRect(x: app.session.contextFooter!.frame.minX, y: app.session.contextFooter!.frame.minY, width: app.session.contextFooter!.frame.width, height: 28)))
        try check(name + " recent saved confirmation retains its text with actions", app.session.completionID == nil || app.session.message == "Guardado")
        let preparedDial = app.session.convert(app.session.dial.bounds, from: app.session.dial)
        try check(name + " context ends before the dial", context.frame.maxY <= app.session.dial.frame.minY)
        app.session.selectMode("stopwatch")
        try check(name + " plan arrival preserves selected stopwatch presentation", app.session.dial.stopwatch && runtime.sessions.snapshot().configuration.mode == "stopwatch")
        app.session.selectMode("timer")
        app.session.selectDuration(minutes: 55)
        try check(name + " custom duration retains plan link and preview", app.session.dial.clockText == "55:00" && runtime.calendar.preparedEvent?.eventID == first.eventID)
        app.session.dial.reduceMotion = true
        app.session.dial.mouseDown(with: ringEvent(.leftMouseDown, 350, app.session.dial))
        app.session.dial.mouseDragged(with: ringEvent(.leftMouseDragged, 10, app.session.dial))
        app.session.dial.mouseUp(with: ringEvent(.leftMouseUp, 10, app.session.dial))
        try check(name + " prepared ring gesture crosses zero in hosted scroll coordinates", runtime.sessions.snapshot().configuration.minutes == 65 && runtime.calendar.preparedEvent?.eventID == first.eventID)
        app.session.selectDuration(minutes: 55)
        app.shell.perform(.agenda)
        app.shell.view.layoutSubtreeIfNeeded()
        let agenda = descendants(app.shell.view).compactMap { $0 as? CalendarAgendaView }.first!
        try check(name + " one agenda disclosure retains actual session", agenda.isExpanded && !app.session.isHidden && descendants(app.shell.view).filter { $0 is CalendarAgendaView }.count == 1)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-agenda.png"))
        try check(name + " agenda row controls fit their actual width", agenda.rows.allSatisfy { $0.kind.frame.maxX < $0.start.frame.minX && $0.start.frame.maxX <= $0.bounds.width })
        let focusedRow = agenda.rows[0]
        window.window.makeFirstResponder(focusedRow.kind)
        service.onChange(.storeChanged)
        try check(name + " agenda refresh retains row and keyboard focus", agenda.rows.first === focusedRow && window.window.firstResponder === focusedRow.kind)
        agenda.cancelOperation(nil)
        try check(name + " agenda Escape returns local focus", !agenda.isExpanded && window.window.firstResponder === agenda.disclosure)
        find("Empezar bloque    ⌘ ↵", in: app.session)!.performClick(nil)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-prepared-running.png"))
        try check(name + " prepared start uses real linked duration without moving dial", runtime.sessions.snapshot().active?.targetMs == 3300000 && runtime.sessions.snapshot().active?.calendarSync != nil && app.session.convert(app.session.dial.bounds, from: app.session.dial) == preparedDial)
        try check(name + " prepared start restores local primary focus", window.window.firstResponder === find("Pausar", in: app.session))
        app.shell.perform(.agenda)
        try check(name + " agenda during active session disables starts with explanation", agenda.rows.allSatisfy { !$0.start.isEnabled && !$0.kind.isEnabled })
        agenda.cancelOperation(nil)
        clock.now += 1000; try runtime.commands.tick(); app.calendar.render()
        try check(name + " active elapsed time does not offer automatic plan review", app.calendar.reviewPlan == nil)
        app.shell.perform(.finish)
        try check(name + " finishing offers the linked plan for optional review", app.calendar.reviewPlan?.event.planKey == first.planKey)
        app.session.selectDuration(minutes: 0)
        try check(name + " invalid configuration after finish reports failure", !app.session.message.isEmpty && app.session.message != "Guardado")
        app.session.selectDuration(minutes: 40)
        try check(name + " configuration after finish preserves saved confirmation and actions", app.session.message == "Guardado" && app.session.completionID != nil && app.session.buttons["undo"]?.isHidden == false && app.session.buttons["note"]?.isHidden == false)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-prepared-saved.png"))
}
