import AppKit
import CalendarDomain
@testable import DesktopComposition
import NativeApp
import Sessions
@testable import AppShell
@testable import CalendarUI

/// Ajustes › Calendarios through the composed app: access is asked only on a press, and what is saved survives a restart
/// without touching the session in progress.
@MainActor func calendarSettingsChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock(), service = CalendarServiceFake()
    service.permission = .unknown
    let runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
    let app = try composedApp(root, runtime, clock)
    try runtime.commands.start(objective: "Conservar sesión")
    let active = runtime.sessions.snapshot().active
    func open() -> CalendarChooser {
        app.shell.showCalendarSettings()
        let panel = app.shell.calendarPopover!.contentViewController!.view as! OrganizerSettingsPanel
        return panel.calendars as! CalendarChooser
    }
    let chooser = open()
    try check("Opening Ajustes asks for no permission", service.requests == 0 && runtime.sessions.snapshot().active == active)
    chooser.buttons[1].performClick(nil)
    try check("The permission is asked on Ángel's press", service.requests == 1)
    chooser.enabled.state = .on; chooser.destination.selectItem(at: 0)
    chooser.visible.forEach { $0.state = .off }; chooser.visible.last?.state = .on
    chooser.buttons[0].performClick(nil)
    let saved = runtime.calendar.settings
    try check("«Guardar» keeps the destination apart from the visible calendars", saved.enabled && saved.destination == "work" && saved.visibleIDs == ["readonly"])
    app.shell.calendarPopover?.close()
    let reopened = open()
    try check("Ajustes reopens with what was saved", reopened.enabled.state == .on && reopened.visible.last?.state == .on)
    app.shell.calendarPopover?.close()
    let restarted = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: CalendarServiceFake())
    try check("The calendar settings survive a restart with the session untouched", restarted.calendar.settings.visibleIDs == ["readonly"]
        && restarted.calendar.settings.destination == "work" && restarted.sessions.snapshot().active?.id == active?.id)
    try check("The app menu opens Ajustes with ⌘,", app.shell.makeMenu().items[0].submenu!.items.contains { $0.title == "Ajustes…" && $0.keyEquivalent == "," })
    try conflictTabChecks(root.appendingPathComponent("conflicts"), check)
}

/// Ajustes › Por resolver: only there when there is something, and each button does what it says to that one.
@MainActor private func conflictTabChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock(), service = CalendarServiceFake()
    let runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
    try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
    let app = try composedApp(root, runtime, clock)
    func open() -> OrganizerSettingsPanel {
        app.shell.showCalendarSettings()
        let panel = app.shell.calendarPopover!.contentViewController!.view as! OrganizerSettingsPanel
        app.shell.calendarPopover?.close(); panel.layoutSubtreeIfNeeded(); return panel
    }
    for title in ["Primera", "Segunda"] {
        try runtime.commands.start(objective: title); clock.now += 600_000; try runtime.commands.finish(); clock.now += 600_000
    }
    runtime.settleNow()
    let quiet = open()
    try check("With nothing to resolve Ajustes has its three tabs", service.events.count == 2 && quiet.conflicts == nil && quiet.picker.segmentCount == 3)
    // Google's were made longer, and here their notes changed.
    func end(_ title: String) -> String { service.events.first { $0.title.contains(title) }?.end ?? "" }
    let mine = end("Primera")
    for index in service.events.indices { service.events[index].end = CalendarDates.text(CalendarDates.parse(service.events[index].end)!.addingTimeInterval(1800)) }
    for record in runtime.sessions.records() { _ = try runtime.history.edit(id: record.id, patch: HistoryPatch(objective: nil, note: "Nota de ejemplo", kind: record.kind), expected: record) }
    runtime.settleNow()
    let changed = service.events, theirs = end("Segunda"), panel = open(), view = panel.conflicts
    panel.show(.conflicts); panel.layoutSubtreeIfNeeded(); view?.layoutSubtreeIfNeeded()
    try check("«Por resolver» says how many there are", panel.picker.segmentCount == 4 && panel.picker.label(forSegment: 3) == "Por resolver · 2" && view?.isHidden == false)
    let rows = view?.rows ?? [], titles = Set(rows.map { $0.title.stringValue }), names = rows.map { $0.buttons.map { $0.title } }
    try check("…and what each one is", titles == ["Primera", "Segunda"] && rows.allSatisfy { $0.why.stringValue.hasPrefix("Ahora en Google es ") }
        && names == [["Dejar el de Google", "Poner lo de Deep Work"], ["Dejar el de Google", "Poner lo de Deep Work"]])
    for row in rows {
        row.layoutSubtreeIfNeeded()
        let outside = row.subviews.filter { !row.bounds.contains($0.frame) }
        try check("Its rows and buttons fit", row.frame.height > 0 && outside.isEmpty && row.title.frame.maxX < row.buttons[0].frame.minX)
    }
    let backdrop = NSView(frame: panel.bounds); backdrop.appearance = NSAppearance(named: .darkAqua); backdrop.addSubview(panel)
    try snapshot(backdrop, root.appendingPathComponent("conflicts.png"))
    try check("Looking changes nothing", service.events == changed)
    func press(_ title: String, _ button: Int) { view?.rows.first { $0.title.stringValue == title }?.buttons[button].performClick(nil); runtime.settleNow() }
    press("Primera", 1)
    try check("«Poner lo de Deep Work» changes that one and leaves the other for him", CalendarDates.same(end("Primera"), mine) && end("Segunda") == theirs
        && view?.conflicts.map(\.title) == ["Segunda"] && panel.picker.label(forSegment: 3) == "Por resolver · 1")
    press("Segunda", 0)
    try check("«Dejar el de Google» leaves it, and nothing is left", end("Segunda") == theirs && service.events.count == 2 && view?.rows.isEmpty == true
        && panel.picker.label(forSegment: 3) == "Por resolver" && view?.status.stringValue == "«Segunda» se queda como está en Google." && open().conflicts == nil)
}
