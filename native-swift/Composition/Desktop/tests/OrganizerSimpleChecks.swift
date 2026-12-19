import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
@testable import TasksUI
@testable import PlannerUI
@testable import AppShell

/// The simplified organizer (bandeja por prioridad + día con bloques + notch), end to end through the fakes: a task
/// waiting in a later block leaves the bandeja and comes back when the block ends undone; the running block's tasks
/// are «En curso»; the notch lists the block's checklist and what comes next; «+15 min» and the five-minute notice;
/// a block planned while Google asks to sign in again. Fixture clock: Saturday 14:00.
@MainActor func organizerSimpleChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try plannedChecks(root.appendingPathComponent("planned"), check)
    try runningChecks(root.appendingPathComponent("running"), check)
    try offlineChecks(root.appendingPathComponent("offline"), check)
}

@MainActor private func listed(_ organizer: DesktopOrganizer) -> [String] {
    organizer.screen.column.listing.sections.flatMap(\.items).map(\.id)
}

/// A task dropped in a block that has not started leaves the bandeja; once the block ends with the task undone it is back.
@MainActor private func plannedChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Simple: the planned-block fixture starts", try fixture.start())
    let organizer = fixture.organizer, planner = organizer.screen.planner
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }
    setClock(fixture.at(14))
    organizer.createBlock(title: "Llamadas", start: fixture.at(16), end: fixture.at(17), taskID: nil)
    guard let block = fixture.service.events.first(where: { $0.title == "Llamadas" })?.eventID else { try check("Simple: the later block is created", false); return }
    let call = fixture.taskID("t3")
    organizer.render()
    try check("Simple: before the drop the task is in the bandeja", listed(organizer).contains(call) && !organizer.screen.column.context.planned.contains(call))
    planner.onDropTaskInBlock(call, block)
    organizer.render()
    try check("Simple: dropped in a later block, the task leaves the bandeja (it is in the calendar)",
        organizer.state.blockTasks[block]?.map(\.taskID) == [call] && organizer.screen.column.context.planned.contains(call)
            && !listed(organizer).contains(call))
    try snapshot(fixture.app.shell.view, root.appendingPathComponent("planned-block.png"))
    setClock(fixture.at(16, 30)); organizer.render()
    try check("Simple: while its block runs its hours the task stays out", !listed(organizer).contains(call))
    setClock(fixture.at(17, 1)); organizer.render()
    try check("Simple: once the block has ended with the task undone, it is back in the bandeja",
        !organizer.screen.column.context.planned.contains(call) && listed(organizer).contains(call))
    organizer.stop()
}

/// A block started now with two tasks: «En curso», the notch's checklist and «Después», the five-minute notice and «+15 min».
@MainActor private func runningChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Simple: the running-block fixture starts", try fixture.start())
    let organizer = fixture.organizer, planner = organizer.screen.planner, shell = fixture.app.shell!
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }
    let practice = fixture.taskID("t1"), call = fixture.taskID("t3")
    let surface = SystemNotchSurface(preferences: NotchPreferencesStub(), screen: { nil }, present: { _ in },
                                     watchesScreenCapture: false) { _ in }
    let notch = OrganizerNotch(notch: surface, organizer: organizer, now: { Date(timeIntervalSince1970: fixture.clock.now / 1000) })
    defer { notch.stop(); organizer.endWarning?.cancel(); organizer.stop() }

    // Dropped on the hour now: a one-hour block from this minute, started at once; a second task joins it.
    setClock(fixture.at(14))
    planner.onDropTask(practice, fixture.at(14, 15))
    guard let block = organizer.runningBlock, organizer.openSession != nil else { try check("Simple: a block runs", false); return }
    try check("Simple: dropping on the hour now starts a one-hour block at once",
        CalendarDates.parse(block.start) == fixture.at(14) && CalendarDates.parse(block.end) == fixture.at(15) && organizer.activeTask == practice)
    planner.onDropTaskInBlock(call, block.eventID)
    let next = fixture.event("Escribir memoria", fixture.at(16), fixture.at(17))
    fixture.service.events.append(next)
    setClock(fixture.at(14, 10)); organizer.render()
    let sections = organizer.screen.column.listing.sections
    try check("Simple: the running block's tasks lead the bandeja under «En curso», once each (\(sections.map { $0.title ?? "" }))",
        sections.first?.title == "En curso" && sections.first?.items.map(\.id) == [practice, call]
            && listed(organizer).filter { $0 == practice || $0 == call }.count == 2)
    try fixture.render(NSSize(width: 1280, height: 820), to: root.appendingPathComponent("en-curso.png"))

    // The notch: the block's checklist and «Después».
    let feed = surface.view.feed
    try check("Simple: the notch lists the running block's checklist (\(feed.blockTasks.map(\.title)))",
        feed.blockTasks.map(\.id) == [practice, call] && feed.moreBlockTasks == 0 && feed.activeTaskID == call)
    try check("Simple: the notch says what comes next today (\(feed.nextBlock ?? "nil"))", feed.nextBlock == "16:00 · Escribir memoria")
    try check("Simple: the notch offers «+15 min»", surface.events.extend != nil)

    // Five minutes before the end: «Quedan 5 min» with «+15 min» in the notch.
    guard let open = organizer.openSession else { try check("Simple: the session is open", false); return }
    let target = open.targetMs, left = organizer.secondsLeft(open)
    setClock(fixture.at(14, 10).addingTimeInterval(left - DesktopOrganizer.warningSeconds - 1))
    organizer.scheduleEndWarning()
    let warned = spin(timeout: 4) { shell.notchNotice?.text == DesktopOrganizer.warningText }
    try check("Simple: five minutes before the block's end the notch says «Quedan 5 min» with «+15 min» (\(shell.notchNotice?.text ?? "nil"))",
        warned && shell.notchNotice?.fold == "+15 min")
    fixture.service.writeDelay = 0.01   // Google's writes answer later, as `updateInBackground` expects.
    shell.notchNotice?.onFold()
    try check("Simple: «+15 min» on the notice adds a quarter of an hour to the session and hides the notice",
        organizer.openSession?.targetMs == target + 15 * 60_000 && shell.notchNotice == nil)
    try check("Simple: …and the block ends 15 minutes later in Google",
        spin { fixture.service.events.first { $0.eventID == block.eventID }.flatMap { CalendarDates.parse($0.end) } == fixture.at(15, 15) })
    try check("Simple: …and the session's planned event also moves to 15:15",
        organizer.openSession.flatMap(PlannedEvents.event).flatMap { CalendarDates.parse($0.end) } == fixture.at(15, 15))
    organizer.render()
    surface.events.extend?()
    try check("Simple: the notch's «+15 min» extends it again", organizer.openSession?.targetMs == target + 30 * 60_000
        && spin { fixture.service.events.first { $0.eventID == block.eventID }.flatMap { CalendarDates.parse($0.end) } == fixture.at(15, 30) })
    fixture.service.writeDelay = 0

    // Resizing the running block on the calendar (wider and narrower) updates the session & notch right away.
    setClock(fixture.at(14, 55))
    organizer.render()
    organizer.changeBlock(block.eventID, start: fixture.at(14), end: fixture.at(16))
    try check("Simple: widening the running block in the calendar updates the notch timer immediately (clock=\(shell.presentation.clock))",
        organizer.openSession.map { Int(organizer.secondsLeft($0).rounded()) } == 65 * 60
            && shell.presentation.clock == "65:00")
    organizer.changeBlock(block.eventID, start: fixture.at(14), end: fixture.at(15, 15))
    try check("Simple: narrowing the running block in the calendar shrinks the notch timer immediately (clock=\(shell.presentation.clock))",
        organizer.openSession.map { Int(organizer.secondsLeft($0).rounded()) } == 20 * 60
            && shell.presentation.clock == "20:00")
    // External edit from Google Calendar (resized & renamed) also updates the open session and notch on render.
    if let index = fixture.service.events.firstIndex(where: { $0.eventID == block.eventID }) {
        fixture.service.events[index].end = CalendarDates.text(fixture.at(15, 40))
        fixture.service.events[index].url = ""
        fixture.service.events[index].title = "Editado en Google"
    }
    organizer.render()
    try check("Simple: an external resize/rename synced from Google updates the notch timer and title (obj=\(shell.presentation.objective), clock=\(shell.presentation.clock))",
        organizer.openSession?.objective == "Editado en Google"
            && organizer.openSession.map { Int(organizer.secondsLeft($0).rounded()) } == 45 * 60
            && shell.presentation.objective == "Editado en Google"
            && shell.presentation.clock == "45:00")

    // Overtime notice («Tiempo cumplido») resets on «+15 min» and clears immediately when the block pauses or finishes.
    if let open = organizer.openSession {
        let rem = organizer.secondsLeft(open)
        setClock(Date(timeIntervalSince1970: fixture.clock.now / 1000).addingTimeInterval(rem + 5))
        try? organizer.runtime.sessions.tick()
        organizer.sessionChanged()
        try check("Simple: reaching overtime shows «Tiempo cumplido»", shell.notchNotice?.text == DesktopOrganizer.doneText)
        organizer.extendRunningBlock()
        try check("Simple: «+15 min» from overtime clears the notice and allows it to show again later",
            shell.notchNotice == nil && organizer.endNoticeShown == nil)
        let rem2 = organizer.secondsLeft(organizer.openSession!)
        setClock(Date(timeIntervalSince1970: fixture.clock.now / 1000).addingTimeInterval(rem2 + 5))
        try? organizer.runtime.sessions.tick()
        organizer.sessionChanged()
        try check("Simple: overtime after «+15 min» shows «Tiempo cumplido» again", shell.notchNotice?.text == DesktopOrganizer.doneText)
        try? organizer.runtime.commands.pause()
        organizer.sessionChanged()
        try check("Simple: pausing clears the stale overtime notice from the notch", shell.notchNotice == nil)
    }
}

/// Google asks to sign in again: the last copy stays on screen and a new block can still be planned and is shown.
@MainActor private func offlineChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Simple: the offline fixture starts", try fixture.start())
    let organizer = fixture.organizer, planner = organizer.screen.planner, service = fixture.service
    defer { organizer.stop() }
    fixture.clock.now = fixture.at(14).timeIntervalSince1970 * 1000
    service.signsIn = true; service.createsShown = true
    service.events = [fixture.event("Comida", fixture.at(14), fixture.at(15), guests: true, foreign: true)]
    organizer.render()
    // Real revoked-token state: Google's store removes the token so permission drops to .unknown.
    service.permission = .unknown
    organizer.render()
    try check("Simple: Google asking to sign in leaves the last copy stale and planning allowed",
        organizer.reading.stale && organizer.calendarQuery.status == "signin" && organizer.canPlan)
    let demo = fixture.taskID("t4")
    planner.onDropTask(demo, fixture.at(17))
    func shown() -> Bool { planner.state.items.contains { $0.kind == .block && $0.taskID == demo && $0.start == fixture.at(17) && $0.end == fixture.at(18) } }
    try check("Simple: a block dropped while Google is out is shown at once (one hour), without opening Ajustes or Reconectar",
        shown() && !organizer.screen.reconnectOpen && organizer.googleCache.contains { OrganizerPlan.taskID(url: $0.url) == demo })
    organizer.render()
    try check("Simple: it stays visible on the next render", shown())
    try fixture.render(NSSize(width: 1280, height: 820), to: root.appendingPathComponent("offline-block.png"))
    // Undoing an offline-created block removes it from googleCache and the screen too.
    try organizer.liveUndo?.action()
    try check("Simple: undoing an offline block removes it from screen and cache",
        !shown() && !organizer.googleCache.contains { OrganizerPlan.taskID(url: $0.url) == demo })
}
