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
        try check(name + " session has no duplicated Agenda or reserved footer", app.session.contextFooter == nil && descendants(app.session).allSatisfy { !($0 is CalendarAgendaView) })
        try check(name + " prepared primary remains inside host", app.session.bounds.contains(app.session.primaryActionFrame))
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
        try check(name + " calendar shortcut retains route to chosen block", app.shell.destination == .calendar)
        app.shell.navigate(.session)
        find("Empezar bloque    ⌘ ↵", in: app.session)!.performClick(nil)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-prepared-running.png"))
        try check(name + " prepared start uses real linked duration", runtime.sessions.snapshot().active?.targetMs == 3300000 && runtime.sessions.snapshot().active?.calendarSync != nil)
        let activeDial = app.session.convert(app.session.dial.bounds, from: app.session.dial)
        try check(name + " active prepared layout keeps dial and actions visible", activeDial.width == preparedDial.width
            && app.session.bounds.contains(activeDial) && app.session.bounds.contains(app.session.primaryActionFrame)
            && app.session.buttons["pause"]!.frame.minY >= app.session.dial.frame.maxY)
        try check(name + " long active objective remains available in full", app.session.objective.toolTip == runtime.sessions.snapshot().active?.objective)
        try check(name + " prepared start restores local primary focus", window.window.firstResponder === find("Pausar", in: app.session))
        app.shell.navigate(.calendar)
        app.calendar.openEditor(first)
        app.calendar.editor!.startBlock()
        try check(name + " active session blocks a second calendar start", runtime.sessions.snapshot().active != nil && !app.calendar.editor!.message.isEmpty)
        app.calendar.closeEditor(); app.shell.navigate(.session)
        clock.now += 1000; try runtime.commands.tick(); app.calendar.render()
        try check(name + " active elapsed time does not expose review band", app.calendar.buttons["complete"]!.isHidden)
        app.shell.perform(.finish)
        try check(name + " finishing offers the linked plan for optional review", app.calendar.reviewPlan?.event.planKey == first.planKey)
        app.session.selectDuration(minutes: 0)
        try check(name + " invalid configuration after finish reports failure", !app.session.message.isEmpty && app.session.message != "Guardado")
        app.session.selectDuration(minutes: 40)
        try check(name + " configuration after finish preserves saved confirmation and actions", app.session.message == "Guardado" && app.session.completionID != nil && app.session.buttons["undo"]?.isHidden == false && app.session.buttons["note"]?.isHidden == false)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-prepared-saved.png"))
}
