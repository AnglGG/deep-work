import AppKit
@testable import DesktopComposition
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

    // «Apuntar trabajo…» over 9:00–10:00: the session took 9:00–9:30.
    planner.onLog(fixture.at(9), fixture.at(10), "Ideación de vídeos", .work)
    let noted = manual().sorted { $0.startedAt < $1.startedAt }
    let notedSpans = noted.map { (CalendarDates.parse($0.startedAt), $0.endedAt.flatMap { CalendarDates.parse($0) }) }
    try check("Noting work registers only the minutes no session worked", noted.count == 1
        && notedSpans[0].0 == fixture.at(9, 30) && notedSpans[0].1 == fixture.at(10)
        && noted.allSatisfy { $0.objective == "Ideación de vídeos" && $0.kind == "deep" })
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

    let probe = fixture
    // A stretch bounded mid-millisecond: the gap must still be written (its stamps keep whole milliseconds).
    _ = probe
    let fine = try OrganizerFixture(root.appendingPathComponent("fine"))
    try check("Fine fixture starts", try fine.start())
    fine.clock.now = fine.at(14, 30).timeIntervalSince1970 * 1000 + 0.4; fine.organizer.render()
    fine.organizer.screen.planner.onLog(fine.at(13, 10).addingTimeInterval(0.7654321), fine.at(14, 0).addingTimeInterval(33.3333333), "Guion", .work)
    func fineManual() -> [SessionRecord] { fine.runtime.sessions.records().filter { $0.source == "manual" } }
    try check("A gap bounded by real (sub-millisecond) times is noted", fineManual().count == 1)
    // Work that ended mid-second: the next gap starts after it, never a fraction inside it.
    _ = try fine.runtime.history.register(ManualWork(id: UUID().uuidString, start: CalendarDates.text(fine.at(12)),
        end: CalendarDates.text(fine.at(12, 20).addingTimeInterval(41.987)), kind: "deep", objective: "Antes", elapsedMs: 1_241_987))
    fine.organizer.render()
    fine.organizer.screen.planner.onLog(fine.at(12, 10), fine.at(12, 40), "Después", .work)
    let after = fineManual().first { $0.objective == "Después" }
    try check("A gap after work ending mid-second starts on the next whole second",
        after.flatMap { CalendarDates.parse($0.startedAt) } == fine.at(12, 20).addingTimeInterval(42)
            && after?.endedAt.flatMap { CalendarDates.parse($0) } == fine.at(12, 40))
}
