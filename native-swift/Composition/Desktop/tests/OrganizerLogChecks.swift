import AppKit
@testable import DesktopComposition
import ActivityDomain
import NativeApp
import Sessions
import CalendarDomain
@testable import PlannerUI
@testable import AppShell

/// Noting past time from the planner: work only over minutes no session covered, lost time as a Tomato event.
@MainActor func organizerLogChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Log fixture starts", try fixture.start())
    let organizer = fixture.organizer, planner = organizer.screen.planner, shell = fixture.app.shell!
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }
    // A session worked 9:00–9:30, paused, and was finished at 9:50.
    setClock(fixture.at(9))
    try fixture.runtime.commands.configure(SessionConfiguration(minutes: 60, mode: "timer", kind: "deep"))
    try fixture.runtime.commands.start(objective: "Informe")
    setClock(fixture.at(9, 30)); try fixture.runtime.commands.pause()
    setClock(fixture.at(9, 50)); try fixture.runtime.commands.finish()
    if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }
    setClock(fixture.at(11)); organizer.render()
    func manual() -> [SessionRecord] { fixture.runtime.sessions.records().filter { $0.source == "manual" } }

    // «Apuntar trabajo…» over 9:00–10:00: only 9:30–10:00 is free.
    planner.onLog(fixture.at(9), fixture.at(10), "Ideación de vídeos", .work)
    let noted = manual().first
    let notedStart = noted.flatMap { CalendarDates.parse($0.startedAt) }, notedEnd = noted?.endedAt.flatMap { CalendarDates.parse($0) }
    try check("Noting work registers only the minutes no session worked", manual().count == 1 && notedStart == fixture.at(9, 30)
        && notedEnd == fixture.at(10) && noted?.objective == "Ideación de vídeos" && noted?.kind == "deep")
    try check("The noted work shows in the planner",
        planner.state.items.contains { $0.kind == .session && $0.title == "Ideación de vídeos" && $0.start == fixture.at(9, 30) })
    shell.undoNotice()
    try check("Undo removes the noted work", manual().isEmpty)
    planner.onLog(fixture.at(9), fixture.at(9, 30), "Otra cosa", .work)
    try check("A stretch a session already covers notes nothing", manual().isEmpty)

    // «Pérdida de tiempo · TikTok»: a Tomato event marked for counting, never a work block.
    planner.onLog(fixture.at(10, 15), fixture.at(10, 40), "TikTok", .waste)
    let lost = fixture.service.events.first { $0.title == "Pérdida de tiempo · TikTok" }
    let lostStart = lost.flatMap { CalendarDates.parse($0.start) }, lostEnd = lost.flatMap { CalendarDates.parse($0.end) }
    try check("Lost time is a Tomato Google event marked deepwork-waste", lost?.colorID == "11" && lost?.notes == "deepwork-waste:TikTok"
        && lostStart == fixture.at(10, 15) && lostEnd == fixture.at(10, 40))
    try check("The planner shows it as an event in its colour, not a block",
        planner.state.items.contains { $0.kind == .event && $0.title == "Pérdida de tiempo · TikTok" && $0.color != nil })
    shell.undoNotice()
    try check("Undo removes the lost-time event", !fixture.service.events.contains { $0.title.hasPrefix("Pérdida de tiempo") })

    // Each distraction app keeps its own hours on the strip (TikTok 10:00–10:10, Instagram 10:20–10:30, one stretch).
    let probe = fixture
    let used = try OrganizerFixture(root.appendingPathComponent("spans"), usage: [
        UsageInterval(device: .iphone, bundleID: "com.zhiliaoapp.musically", appName: "TikTok", start: probe.at(10), end: probe.at(10, 10)),
        UsageInterval(device: .iphone, bundleID: "com.burbn.instagram", appName: "Instagram", start: probe.at(10, 20), end: probe.at(10, 30))])
    try check("Spans fixture starts", try used.start())
    let strip = OrganizerPlan.activity(used.organizer.read(DateInterval(start: used.today, duration: 86400)),
        range: DateInterval(start: used.today, duration: 86400), calendar: used.organizer.calendar)
    let apps: [PlannerApp] = strip.flatMap { $0.apps }
    try check("Each distraction app of a stretch carries its own hours",
        apps.first { $0.name == "TikTok" }?.spans == [DateInterval(start: used.at(10), end: used.at(10, 10))]
        && apps.first { $0.name == "Instagram" }?.spans == [DateInterval(start: used.at(10, 20), end: used.at(10, 30))])
}
