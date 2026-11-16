import AppKit
import DesktopComposition
import NativeApp
import AppShell
import Sessions
import CalendarDomain
@testable import CalendarUI
@testable import SessionUI

@MainActor func calendarExecutionChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock(), service = CalendarServiceFake(), pulse = Pulse()
    let now = Date(timeIntervalSince1970: clock.now/1000)
    let plan = CalendarEvent(eventID: "execution", calendarID: "work", title: "Plan original", start: CalendarDates.text(now.addingTimeInterval(-1800)), end: CalendarDates.text(now.addingTimeInterval(1800)))
    let next = CalendarEvent(eventID: "next", calendarID: "work", title: "Otra tarea", start: CalendarDates.text(now.addingTimeInterval(1800)), end: CalendarDates.text(now.addingTimeInterval(3600)))
    service.events = [plan, next]
    let state = root.appendingPathComponent("state")
    let runtime = try NativeRuntime(directory: state, clock: clock, service: service)
    try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
    let app = try DesktopApplication(runtime: runtime, clock: clock, engine: Engine(), factories: ShellAdapterFactories(pulse: { pulse }))
    let host = ShellWindowController(host: app.shell)
    try app.start(); app.refresh(); app.session.setObjective("Objetivo ajustado"); app.session.beginSession()
    try check("Dial enters shared late-start decision without starting", runtime.sessions.snapshot().active == nil && app.calendar.startChoice != nil && app.shell.destination == .calendar)
    app.calendar.startChoice!.fit.performClick(nil)
    let id = runtime.sessions.snapshot().active!.id
    try check("Chosen deadline preserves custom objective and original plan", runtime.sessions.snapshot().active?.deadline == clock.now+1800000 && runtime.sessions.snapshot().active?.objective == "Objetivo ajustado" && service.events.contains(plan))
    clock.now += 600000; try runtime.commands.pause()
    try check("Paused deadline keeps Shell timer alive", pulse.action != nil)
    clock.now += 1200000; pulse.action?()
    try check("Shell closes paused deadline and offers extension", runtime.sessions.snapshot().active == nil && !app.session.extensionView.isHidden && runtime.calendar.plans().first { $0.key == plan.planKey }?.outcome == "complete")
    clock.now += 120000; app.session.extensionView.five.performClick(nil)
    try check("Extension opens the same plan and session", runtime.sessions.snapshot().active?.id == id && runtime.sessions.snapshot().elapsedMs == 600000 && runtime.calendar.plans().first { $0.key == plan.planKey }?.isOpen == true)
    clock.now += 300000; pulse.action?()
    try check("The extension reaching its target goes on as overtime", runtime.sessions.snapshot().active?.overtimeFromMs == 900000)
    try runtime.commands.finish(); app.session.extensionView.done.performClick(nil)
    try check("Extended completion keeps one record and untouched plan", runtime.sessions.records().count == 1 && runtime.sessions.records()[0].elapsedMs == 900000 && service.events.contains(plan))
    app.shell.navigate(.calendar); app.calendar.toggleSummary(); app.shell.view.layoutSubtreeIfNeeded()
    for width in [420, 560] {
        app.shell.view.frame.size = NSSize(width: width, height: width == 420 ? 520 : 660)
        app.shell.view.layoutSubtreeIfNeeded(); app.calendar.layoutSubtreeIfNeeded()
        let music = find("♪ Música      ⌄", in: app.shell.view)!
        let musicFrame = music.convert(music.bounds, to: app.calendar)
        try check("Calendar toolbar clears Music at \(width)", !app.calendar.buttons["summary"]!.frame.intersects(musicFrame))
        try snapshot(app.shell.view, root.appendingPathComponent("composed-day-summary-\(width).png"))
    }
    app.shell.stop()
    let restored = try NativeRuntime(directory: state, clock: clock, service: service); restored.calendar.refresh()
    try check("Composed restart retains completed plan and extension", restored.sessions.records()[0].id == id && restored.sessions.records()[0].elapsedMs == 900000 && restored.calendar.plans().first { $0.key == plan.planKey }?.outcome == "complete")
    try check("Execution fixture stays hidden and inactive", !host.window.isVisible && !NSApp.isActive)
}

@MainActor func calendarContextStartChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock(), service = CalendarServiceFake()
    let now = Date(timeIntervalSince1970: clock.now/1000)
    let old = CalendarEvent(eventID: "older", calendarID: "work", title: "Preparar entrega", start: CalendarDates.text(now.addingTimeInterval(-1800)), end: CalendarDates.text(now))
    let next = CalendarEvent(eventID: "notes", calendarID: "work", title: "Revisar notas", start: CalendarDates.text(now.addingTimeInterval(3600)), end: CalendarDates.text(now.addingTimeInterval(5400)))
    service.events = [old, next]
    let state = root.appendingPathComponent("state")
    let runtime = try NativeRuntime(directory: state, clock: clock, service: service)
    try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
    let app = try DesktopApplication(runtime: runtime, clock: clock, engine: Engine(), factories: ShellAdapterFactories(pulse: { Pulse() }))
    let host = ShellWindowController(host: app.shell)
    try app.start(); app.shell.navigate(.calendar)
    for dark in [false, true] { for width in [420, 560] {
        app.shell.chooseAppearance(dark ? .dark : .light)
        app.shell.view.frame.size = NSSize(width: width, height: width == 420 ? 520 : 660)
        app.shell.view.layoutSubtreeIfNeeded(); app.calendar.layoutSubtreeIfNeeded()
        let node = app.calendar.timeline.nodes.first { $0.event.eventID == old.eventID }!
        app.calendar.scroll.contentView.scroll(to: NSPoint(x: 0, y: node.frame.minY-180))
        let offset = app.calendar.scroll.contentView.bounds.origin
        node.performClick(nil); app.calendar.layoutSubtreeIfNeeded()
        try check("Composed context preserves viewport at \(width), dark=\(dark)", app.calendar.contextPanel.presented && app.calendar.scroll.contentView.bounds.origin == offset)
        try check("Context close follows live appearance changes", app.calendar.contextPanel.close.style.dark == dark)
        try snapshot(app.shell.view, root.appendingPathComponent("context-\(dark ? "dark" : "light")-\(width).png"))
    }}
    let expectedLink = try JSONDecoder().decode(CalendarValue.self, from: JSONEncoder().encode(old))
    app.calendar.contextPanel.start.performClick(nil)
    try check("Context action starts the displayed past plan through real composition", runtime.sessions.snapshot().active?.objective == old.title && runtime.sessions.snapshot().active?.calendarSync?.values["plannedEvent"] == expectedLink && app.shell.destination == .session && service.events.contains(old) && service.events.contains(next))
    clock.now += 60000; try runtime.commands.pause(); app.shell.stop()
    let restored = try NativeRuntime(directory: state, clock: clock, service: service)
    try check("Context-started session restores with the same plan and measured time", restored.sessions.snapshot().active?.calendarSync?.values["plannedEvent"] == expectedLink && restored.sessions.snapshot().elapsedMs == 60000)
    try check("Context integration never activates or reveals a window", !host.window.isVisible && !NSApp.isActive)
}
