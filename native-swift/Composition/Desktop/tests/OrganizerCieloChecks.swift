import AppKit
@testable import AppShell
@testable import DesktopComposition
import CalendarDomain
import Sessions
import TasksDomain
@testable import TasksUI
@testable import PlannerUI

/// «Cielo» with the real calendar, sessions and tasks behind it: pushes written block by block with one «Deshacer», a
/// refusal in the middle, what leaves the day, «Lo hice», the question of a free gap, «+15 min», overtime and a clash.
@MainActor func organizerCieloChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try pushedDay(root.appendingPathComponent("push"), root, check)
    try leavesTheDay(root.appendingPathComponent("overflow"), check)
    try claimed(root.appendingPathComponent("claim"), check)
    try movedLater(root.appendingPathComponent("later"), root, check)
    try picked(root.appendingPathComponent("pick"), root, check)
    try runningGrows(root.appendingPathComponent("running"), check)
    try pastMidnight(root.appendingPathComponent("midnight"), check)
    try guestsStay(root.appendingPathComponent("guests"), check)
    try guestsAsked(root.appendingPathComponent("asked"), check)
    try joined(root.appendingPathComponent("join"), root, check)
}

@MainActor private struct Day {
    let fixture: OrganizerFixture
    var organizer: DesktopOrganizer { fixture.organizer }
    var planner: PlannerView { organizer.screen.planner }
    var shell: ShellHost { fixture.app.shell }
    init(_ root: URL, hour: Int, _ minute: Int = 0) throws {
        fixture = try OrganizerFixture(root)
        fixture.clock.now = fixture.at(hour, minute).timeIntervalSince1970 * 1000
        _ = try fixture.start()
        organizer.mode = .day; organizer.anchor = fixture.today
        fixture.window.window.setContentSize(NSSize(width: 1440, height: 900))
    }
    func at(_ hour: Double) -> Date { fixture.at(Int(hour), Int((hour - hour.rounded(.down)) * 60 + 0.5)) }
    func setClock(_ hour: Double) { fixture.clock.now = at(hour).timeIntervalSince1970 * 1000 }
    @discardableResult func add(_ title: String, _ from: Double, _ to: Double, task: String? = nil, foreign: Bool = false) -> String {
        let event = fixture.event(title, at(from), at(to), url: task.map(OrganizerPlan.blockURL) ?? "", foreign: foreign)
        fixture.service.events.append(event); return event.eventID
    }
    /// Google's own hours of an event.
    func hours(_ id: String) -> [Double]? {
        fixture.service.events.first { $0.eventID == id }.map { [$0.start, $0.end].compactMap(CalendarDates.parse).map { $0.timeIntervalSince(fixture.today) / 3600 } }
    }
    func shown(_ id: String) -> PlannerItem? { planner.state.items.first { $0.id == id } }
    var notice: String { shell.view.notice.stringValue }
    func drag(_ id: String, by hours: Double) {
        fixture.window.window.layoutIfNeeded()
        let grid = planner.grid, frame = grid.itemViews[id]!.frame, from = NSPoint(x: frame.minX + 220, y: frame.minY + 10)
        func mouse(_ type: NSEvent.EventType, _ y: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: grid.convert(NSPoint(x: from.x, y: y), to: nil), modifierFlags: [], timestamp: 0, windowNumber: grid.window!.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let to = from.y + CGFloat(hours) * grid.geometry.hourHeight
        grid.mouseDown(with: mouse(.leftMouseDown, from.y)); grid.mouseDragged(with: mouse(.leftMouseDragged, to)); grid.mouseUp(with: mouse(.leftMouseUp, to))
    }
}

@MainActor private func pushedDay(_ state: URL, _ folder: URL, _ check: (String, Bool) throws -> Void) throws {
    let day = try Day(state, hour: 11), service = day.fixture.service
    let a = day.add("Práctica", 15.5, 17), b = day.add("Llamar al gestor", 17.5, 18), c = day.add("Correos", 18, 18.75), meeting = day.add("Reunión", 19, 20, foreign: true)
    day.organizer.render()
    // Google answers later, as it does.
    service.writeDelay = 0.05
    day.drag(a, by: 1)
    try check("push: every block it moved shows its new hours at once, marked as on their way", day.shown(a)?.start == day.at(16.5) && day.shown(b)?.start == day.at(18)
        && day.shown(c)?.start == day.at(20) && [a, b, c].allSatisfy { day.shown($0)?.writeStatus == .pending } && day.shown(meeting)?.start == day.at(19))
    try check("push: once Google has them all, one notice that says who made room", spin { day.notice == "Bloque movido. «Llamar al gestor» pasa a las 18:00 y se mueve otro más." }
        && day.hours(a) == [16.5, 18] && day.hours(b) == [18, 18.5] && day.hours(c) == [20, 20.75])
    try day.shell.undoAction?()
    try check("push: one «Deshacer» takes all of it back", spin { day.hours(a) == [15.5, 17] && day.hours(b) == [17.5, 18] && day.hours(c) == [18, 18.75] })
    // Google refuses one of the three.
    spin(timeout: 0.3) { false }
    service.rejectedMoves = ["Llamar al gestor"]
    day.organizer.render(); day.drag(a, by: 1)
    try check("partial failure: the notice names the block that did not move", spin { day.notice.hasPrefix("Google no movió «Llamar al gestor»") })
    try check("partial failure: the calendar shows what Google has, the refused one marked with its retry", day.shown(b)?.start == day.at(17.5) && day.shown(b)?.writeStatus == .failed
        && day.shown(a)?.start == day.at(16.5) && day.organizer.retryMoves[b] != nil && day.hours(b) == [17.5, 18])
    try fixtureShot(day, folder.appendingPathComponent("fallo-parcial.png"))
    service.rejectedMoves = []
    try day.shell.undoAction?()
    try check("partial failure: «Deshacer» brings back the ones that did move", spin { day.hours(a) == [15.5, 17] && day.hours(c) == [18, 18.75] && day.hours(b) == [17.5, 18] })
    // A meeting arrives from Google over the first block.
    spin(timeout: 0.3) { false }
    day.add("Reunión nueva", 16, 16.5, foreign: true); day.organizer.render()
    try check("clash: marked, and nothing moves on its own", day.shown(a)?.clash == true && day.hours(a) == [15.5, 17] && day.shown(b)?.clash == false)
    day.planner.onReadjust(a)
    try check("clash: «Reajustar» jumps the meeting and pushes the day", spin { day.notice.hasPrefix("Día reajustado. «Llamar al gestor» pasa a las 18:00") } && day.hours(a) == [16.5, 18] && day.hours(b) == [18, 18.5] && day.shown(a)?.clash == false)
    try day.shell.undoAction?()
    try check("clash: its one «Deshacer» puts the day back", spin { day.hours(a) == [15.5, 17] && day.hours(b) == [17.5, 18] })
}
@MainActor private func fixtureShot(_ day: Day, _ url: URL) throws {
    day.organizer.screen.drawsWindowButtons = true; day.shell.view.layoutSubtreeIfNeeded(); try snapshot(day.shell.view, url)
}

@MainActor private func leavesTheDay(_ state: URL, _ check: (String, Bool) throws -> Void) throws {
    let day = try Day(state, hour: 18), source = day.fixture.source, service = day.fixture.service, was = source.items["t4"]?.due?.date
    let task = day.fixture.taskID("t4")
    let long = day.add("Memoria", 19, 21.5), late = day.add("Preparar demo", 21.5, 23, task: task)
    day.organizer.render()
    try check("overflow: the block's task waits in it", day.organizer.columnContext(now: day.at(18)).planned.contains(task))
    day.drag(long, by: 2)
    let deleted = service.events.count
    try check("overflow: the block that no longer fits stays in the calendar at its hour, and the notice says so (\(day.notice))",
        spin { day.hours(long) == [21, 23.5] && day.notice.contains("«Preparar demo» no cabe y se queda a las 21:30.") } && day.hours(late) == [21.5, 23] && service.events.count == deleted)
    try check("overflow: with its task still in it, on the day it had", source.items["t4"]?.due?.date == was && day.organizer.columnContext(now: day.at(18)).planned.contains(task))
    try day.shell.undoAction?()
    try check("overflow: «Deshacer» puts the one that moved back", spin { day.hours(long) == [19, 21.5] } && day.hours(late) == [21.5, 23])
}

@MainActor private func claimed(_ state: URL, _ check: (String, Bool) throws -> Void) throws {
    let day = try Day(state, hour: 14), sessions = day.fixture.runtime.sessions
    let id = day.add("Repasar Obra de teatro", 8, 9.25), before = day.fixture.service.events.count, records = sessions.records().count
    day.organizer.render()
    try check("claim: a past block is not worked time by itself", day.shown(id)?.session == nil)
    day.planner.onDidIt(id)
    let record = sessions.records().first
    try check("claim: «Lo hice» registers its planned hours by hand, tied to the block", sessions.records().count == records + 1 && record?.source == "manual" && record?.elapsedMs == 75 * 60000
        && day.shown(id)?.realMinutes == 75 && day.shown(id)?.manual == true && day.shown(id)?.start == day.at(8))
    try check("claim: Google keeps one event for it, never a second one", day.fixture.service.events.count == before && day.fixture.service.events.filter { $0.title.contains("Repasar Obra de teatro") }.count == 1)
    try day.shell.undoAction?(); day.organizer.render()
    try check("claim: «Deshacer» leaves it unmeasured again, as planned in Google", sessions.records().count == records && day.shown(id)?.session == nil && day.shown(id)?.start == day.at(8)
        && day.fixture.service.events.contains { $0.eventID == id && $0.title == "Repasar Obra de teatro" && !$0.isSegment })
    // Part of its hours were already measured in another session: only the rest is claimed.
    let other = day.add("Otra cosa", 10, 11), event = day.fixture.service.events.first { $0.eventID == other }!
    try day.fixture.finishedSession(from: event, day.at(10), day.at(10.5))
    let over = day.add("Encima", 10, 11.5); day.organizer.render(); day.planner.onDidIt(over)
    try check("claim: never counts twice the time of another session", day.shown(over)?.realMinutes == 60)
}

/// A block nobody did goes to the free time its button says (`mover-*.png`).
@MainActor private func movedLater(_ state: URL, _ folder: URL, _ check: (String, Bool) throws -> Void) throws {
    let day = try Day(state, hour: 16, 20), service = day.fixture.service, task = day.fixture.taskID("t4")
    let study = day.add("Repasar Obra de teatro", 8, 9.25), thesis = day.add("Trabajo de Arte", 9.5, 12.5, task: task), mail = day.add("Correos", 13, 13.5)
    let lunch = day.add("Comer", 14, 15, foreign: true); day.add("Daily de Tienda", 16.25, 16.9, foreign: true)
    let next = day.add("Práctica 4 de Danza", 17.5, 19); day.add("Cena", 21, 23, foreign: true)
    // The fixture's next day changes the clocks: its 10:00 is 35 hours after today's midnight.
    func on(_ days: Int, _ hour: Double) -> Date { Calendar.current.date(byAdding: .day, value: days, to: day.at(hour))! }
    func add(_ title: String, days: Int, _ from: Double, _ to: Double, foreign: Bool = false) -> String {
        let event = day.fixture.event(title, on(days, from), on(days, to), foreign: foreign); service.events.append(event); return event.eventID
    }
    _ = add("Clase", days: 1, 9, 10, foreign: true)
    let old = add("Presentación", days: -1, 10, 11)
    day.organizer.render()
    try fixtureShot(day, folder.appendingPathComponent("mover-1-dia.png"))
    func box(_ id: String) -> PlannerItemView { day.planner.grid.itemViews[id]! }
    func tap(_ id: String) { box(id).move!.performClick(nil) }
    try check("later: each says the first free time where it fits whole, or tomorrow", box(mail).move?.title == "Mover a 17:00" && box(study).move?.title == "Mover a 19:00" && day.shown(study)?.moveTo == day.at(19)
        && box(thesis).move?.title == "Mover a mañana" && box(thesis).move?.toolTip == "Mover a mañana a las 10:00" && box(mail).move?.isHidden == false)
    try check("later: not on meetings nor on what is still to come, and nothing moves alone", day.shown(lunch)?.moveTo == nil && day.shown(next)?.moveTo == nil && day.hours(mail) == [13, 13.5])
    service.writeDelay = 0.05
    tap(mail)
    try check("later: one click and it is there, pushing nobody", day.shown(mail)?.start == day.at(17) && spin { day.notice == "Movido a hoy a las 17:00." } && day.hours(mail) == [17, 17.5] && day.hours(next) == [17.5, 19])
    try fixtureShot(day, folder.appendingPathComponent("mover-2-movido.png"))
    try day.shell.undoAction?()
    try check("later: one «Deshacer» takes it back, with its button", spin { day.hours(mail) == [13, 13.5] } && box(mail).move?.title == "Mover a 17:00")
    // Taken between what the button said and the click.
    spin(timeout: 0.3) { false }
    let taken = day.add("Reunión nueva", 17, 17.25, foreign: true)
    tap(mail)
    try check("later: its hour taken meanwhile, it stays and the button says the new one", day.hours(mail) == [13, 13.5] && day.notice == "Ese hueco ya no está libre. El siguiente: hoy a las 19:00." && box(mail).move?.title == "Mover a 19:00")
    try fixtureShot(day, folder.appendingPathComponent("mover-3-ocupado.png"))
    service.events.removeAll { $0.eventID == taken }; day.organizer.render()
    // Tomorrow, with its task.
    let source = day.fixture.source, today = OrganizerFixture.day(day.fixture.today), tomorrow = OrganizerFixture.day(day.fixture.today, 1)
    // An origin that does not answer is tried again at once.
    day.organizer.tasks.replace(TaskSyncEngine(store: day.organizer.tasks.store, sources: day.organizer.services.sources, now: day.organizer.now, calendar: day.organizer.calendar, sleep: { _ in }))
    source.items["t4"]?.due = TaskDue(date: today); Task { await day.organizer.refresh() }
    try check("later: (its task is due today)", spin { day.organizer.tasks.item(id: task)?.due?.date == today })
    tap(thesis)
    try check("later: to tomorrow, its task's day with it", spin { day.notice == "Bloque y tarea movidos a mañana a las 10:00." && source.items["t4"]?.due?.date == tomorrow } && service.events.contains { $0.eventID == thesis && CalendarDates.parse($0.start) == on(1, 10) && CalendarDates.parse($0.end) == on(1, 13) } && day.planner.grid.itemViews[thesis] == nil)
    try fixtureShot(day, folder.appendingPathComponent("mover-4-manana.png"))
    // The notice says only what has happened: not the task while its origin does not answer, nor one Todoist repeats, which it would refuse.
    try day.shell.undoAction?(); spin(timeout: 0.3) { false }
    func unit() -> TaskWriteUnit? { day.organizer.tasks.units.last }
    var tried = source.writes.count
    source.offline = ["t4"]; tap(thesis)
    let said = spin { day.notice == "Movido a mañana a las 10:00." && source.writes.count > tried }; spin(timeout: 0.3) { false }
    try check("later: with Todoist not answering, the notice names only the block", said && unit()?.status.isPending == true && day.notice == "Movido a mañana a las 10:00." && source.items["t4"]?.due?.date == today)
    day.shell.undoNotice(); source.offline = []
    try check("later: taken back before it answered, the task is left on today", spin { unit()?.status == .undone && day.hours(thesis) == [9.5, 12.5] } && source.items["t4"]?.due?.date == today)
    // Dragged to another day it is the same: the task is named once it is there, over its own notice only, and a refusal says nothing about it.
    func drag() { day.planner.onChangeBlock(thesis, on(1, 10), on(1, 13)) }
    source.delay = 0.3; drag()
    let first = spin { day.notice == "Bloque movido." } && source.items["t4"]?.due?.date == today
    try check("later: dragged, the notice names the task once its origin has it", first && spin { day.notice == "Bloque y tarea movidos." } && source.items["t4"]?.due?.date == tomorrow)
    day.shell.undoNotice(); _ = spin { day.hours(thesis) == [9.5, 12.5] && source.items["t4"]?.due?.date == today }
    for (name, move, notice) in [("dragged", drag, "Bloque movido."), ("moved", { tap(thesis) }, "Movido a mañana a las 10:00.")] as [(String, () -> Void, String)] {
        spin(timeout: 0.3) { false }; move()
        let own = spin { day.notice == notice }; day.shell.notify("Otra cosa")
        try check("later: \(name), a late answer does not cover what was said after", own && spin { source.items["t4"]?.due?.date == tomorrow && unit()?.status == .applied } && !spin(timeout: 0.3) { day.notice != "Otra cosa" })
        day.shell.undoLast(); _ = spin { day.hours(thesis) == [9.5, 12.5] && source.items["t4"]?.due?.date == today }
    }
    source.delay = 0; spin(timeout: 0.3) { false }
    source.rejected = ["t4"]; tried = source.writes.count
    let steps = day.shell.undoSteps.count; drag()
    let refused = spin { day.notice == "Bloque movido." && source.writes.count > tried && unit()?.status.isPending == false }; spin(timeout: 0.2) { false }
    let quiet = day.notice == "Bloque movido."; day.shell.undoNotice()
    try check("later: a date its origin refuses is not promised, and «Deshacer» does not say it failed", refused && quiet && spin { day.hours(thesis) == [9.5, 12.5] }
        && !spin(timeout: 0.4) { day.notice.hasPrefix("No se") } && day.shell.undoSteps.count == steps && source.items["t4"]?.due?.date == today)
    source.rejected = []
    source.items["t4"]?.repeats = "every day"; Task { await day.organizer.refresh() }
    try check("later: (it repeats)", spin { day.organizer.tasks.item(id: task)?.repeats != nil && day.organizer.tasks.item(id: task)?.due?.date == today } && spin { day.hours(thesis) == [9.5, 12.5] })
    let sent = source.writes.count
    tap(thesis); spin(timeout: 0.3) { false }
    try check("later: a task Todoist repeats is neither asked to move nor promised", day.notice == "Movido a mañana a las 10:00." && source.writes.count == sent)
    day.shell.undoNotice(); _ = spin { day.hours(thesis) == [9.5, 12.5] }; spin(timeout: 0.3) { false }
    drag(); let alone = spin { day.notice == "Bloque movido." }; spin(timeout: 0.3) { false }
    try check("later: nor when it is dragged", alone && day.notice == "Bloque movido." && source.writes.count == sent)
    try day.shell.undoAction?(); source.items["t4"]?.repeats = nil; Task { await day.organizer.refresh() }
    try check("later: (and no more)", spin { day.organizer.tasks.item(id: task)?.repeats == nil && day.hours(thesis) == [9.5, 12.5] })
    tap(thesis); spin { source.items["t4"]?.due?.date == tomorrow && day.notice.hasPrefix("Bloque y tarea") }
    try day.shell.undoAction?()
    try check("later: «Deshacer» brings both back", spin { day.hours(thesis) == [9.5, 12.5] && source.items["t4"]?.due?.date == today })
    // A series would ask how much of it moves; time worked stays where it was.
    let index = service.events.firstIndex { $0.eventID == thesis }!, plain = service.events[index]
    service.events[index].recurrent = true; service.events[index].seriesID = "serie"; day.organizer.render()
    try check("later: not on a series", day.shown(thesis)?.missed(at: day.at(16.4)) == true && day.shown(thesis)?.moveTo == nil && box(thesis).move?.isHidden != false)
    // Guests or a call: Google would write to them. Not a word leaves without Ángel seeing it before.
    service.events[index] = plain; service.events[index].hasOtherAttendees = true; day.organizer.render()
    try check("later: not with guests, whose mail Google sends; «Lo hice» stays", day.shown(thesis)?.missed(at: day.at(16.4)) == true && day.shown(thesis)?.moveTo == nil && box(thesis).didIt?.isHidden == false)
    day.planner.onMoveLater(thesis, on(1, 10))
    try check("later: nor asked for from an older screen", service.events.first { $0.eventID == thesis }?.start == plain.start && day.notice == "Ahora no se puede mover.")
    service.events[index] = plain; service.events[index].meetURL = "https://meet.google.com/abc"; day.organizer.render()
    try check("later: nor with a call", day.shown(thesis)?.moveTo == nil)
    service.events[index] = plain; day.organizer.render()
    var still = day.shown(thesis)!; still.guests = true
    try check("later: alone it is offered again, and never while the day says it stays put, whatever the reason", day.shown(thesis)?.moveTo == on(1, 10) && day.organizer.later(day.shown(thesis)!) == on(1, 10) && day.organizer.later(still) == nil)
    // All of it done: there is nothing to move. A calendar still on its way: what looks free may not be.
    source.items["t4"]?.completed = true; Task { await day.organizer.refresh() }
    try check("later: not with its tasks all done", spin { day.organizer.tasks.item(id: task)?.completed == true } && { day.organizer.render(); return day.shown(thesis)?.moveTo == nil && box(thesis).didIt?.isHidden == false }())
    source.items["t4"]?.completed = false; Task { await day.organizer.refresh() }
    try check("later: (reopened)", spin { day.organizer.tasks.item(id: task)?.completed == false })
    service.loading = true; day.organizer.render()
    try check("later: not while the calendar loads", day.shown(mail) != nil && day.shown(mail)?.moveTo == nil)
    service.loading = false; day.organizer.render()
    try check("later: once it is whole, yes", day.shown(mail)?.moveTo == day.at(17))
    // A session without a block takes its time too.
    try day.fixture.runtime.commands.start(objective: "Suelta"); day.organizer.render()
    let until = day.organizer.openSession.map { day.at(16.0 + 20.0 / 60).addingTimeInterval($0.targetMs / 1000) }!
    try check("later: after the session under way, also without a block", day.shown(mail)?.moveTo.map { $0 >= until } == true)
    try day.fixture.runtime.commands.finish()
    day.organizer.render(); day.planner.onDidIt(study)
    try check("later: not on worked time", day.shown(study)?.session != nil && day.shown(study)?.moveTo == nil)
    try day.shell.undoAction?()
    day.planner.select(.week); try fixtureShot(day, folder.appendingPathComponent("mover-semana.png")); day.planner.select(.day)
    day.planner.step(-1)
    try check("later: a past day offers today", box(old).move?.title == "Mover a hoy 19:00")
    try fixtureShot(day, folder.appendingPathComponent("mover-5-ayer.png"))
    tap(old)
    try check("later: and takes it there", spin { day.notice == "Movido a hoy a las 19:00." } && day.hours(old) == [19, 20] && day.planner.grid.itemViews[old] == nil)
    try day.shell.undoAction?()
    try check("later: and back", spin { day.hours(old) == [-14, -13] })
    // Its task was due yesterday at 9: today at 9 is over, and it goes with its block all the same, as any date already past.
    spin(timeout: 0.3) { false }
    let past = TaskDue(date: OrganizerFixture.day(day.fixture.today, -1), time: "09:00")
    service.events[service.events.firstIndex { $0.eventID == old }!].url = OrganizerPlan.blockURL(taskID: task)
    source.items["t4"]?.due = past; Task { await day.organizer.refresh() }
    try check("later: (its task was due yesterday at 9)", spin { day.organizer.tasks.item(id: task)?.due == past } && { day.organizer.render(); return box(old).move?.title == "Mover a hoy 19:00" }())
    let order = day.shell.undoSteps.count, new = TaskDue(date: OrganizerFixture.day(day.fixture.today), time: "09:00")
    tap(old)
    try check("later: an hour already past on the new day goes too", spin { day.notice == "Bloque y tarea movidos a hoy a las 19:00." } && source.items["t4"]?.due == new)
    day.shell.undoNotice()
    try check("later: and «Deshacer» brings both back without a complaint", spin { day.hours(old) == [-14, -13] && source.items["t4"]?.due == past } && !spin(timeout: 0.4) { day.notice.hasPrefix("No se") } && day.shell.undoSteps.count == order)
}

/// The whole flow with the pointer and the keyboard, one picture per step (`hueco-*.png`).
@MainActor private func picked(_ state: URL, _ folder: URL, _ check: (String, Bool) throws -> Void) throws {
    let day = try Day(state, hour: 12), organizer = day.organizer, planner = day.planner, grid = planner.grid, column = organizer.screen.column
    day.add("Comer", 14, 15, foreign: true); day.add("Tarde", 16.5, 24 - 0.25)
    organizer.render(); day.fixture.window.window.layoutIfNeeded()
    func mouse(_ type: NSEvent.EventType, _ view: NSView, _ point: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: view.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    func click(_ view: NSView, _ point: NSPoint) { view.mouseDown(with: mouse(.leftMouseDown, view, point)); view.mouseUp(with: mouse(.leftMouseUp, view, point)) }
    func row(_ id: String) -> TaskRowView? {
        func find(_ view: NSView) -> TaskRowView? { (view as? TaskRowView).flatMap { $0.item.id == id ? $0 : nil } ?? view.subviews.lazy.compactMap(find).first }
        return find(column)
    }
    func choose(_ id: String) { day.fixture.window.window.layoutIfNeeded(); if let row = row(id) { click(row, NSPoint(x: 80, y: row.bounds.midY)) } }
    func shot(_ step: String) throws { try fixtureShot(day, folder.appendingPathComponent("hueco-" + step + ".png")) }
    func planned(_ id: String) -> [Double]? { day.fixture.service.events.first { OrganizerPlan.taskID(url: $0.url) == id }.flatMap { day.hours($0.eventID) } }
    let one = day.fixture.taskID("t5"), two = day.fixture.taskID("t2"), three = day.fixture.taskID("t3")
    let free = NSPoint(x: grid.geometry.columnX(0) + 300, y: grid.geometry.y(hour: 13))
    grid.hover(at: free)
    try check("pick: free time says how long it is under the pointer", grid.hoveredGap == DateInterval(start: day.at(12), end: day.at(14)))
    try shot("1-raton")
    click(grid, free)
    try check("pick: pressed at 13:00, composition opens at 13:00 (not gap start 12:00) without writing anything",
        organizer.composing?.start == day.at(13) && organizer.composing?.end == day.at(14) && column.filling == day.at(13) && row(one) != nil)
    try shot("2-pregunta")
    let eventsBefore = day.fixture.service.events.count
    choose(one); choose(two)
    try check("pick: clicking tasks only checks them and writes nothing to Google until «Poner»",
        organizer.composing?.tasks == [one, two] && day.fixture.service.events.count == eventsBefore && organizer.openSession == nil && grid.hoveredGap == nil)
    try shot("3-marcadas")
    // Clicking another gap moves the draft while keeping the checked tasks; «Poner» creates ONE block with all of them and ends composition.
    let afternoon = NSPoint(x: grid.geometry.columnX(0) + 300, y: grid.geometry.y(hour: 15))
    click(grid, afternoon)
    try check("pick: clicking another gap moves the draft and keeps its tasks",
        organizer.composing?.start == day.at(15) && organizer.composing?.tasks == [one, two])
    organizer.setComposeDuration(minutes: 90)
    try check("pick: setting 90 min grows the draft to 16:30", organizer.composing?.end == day.at(16.5))
    try shot("4-hueco-largo")
    column.composeCommit.performClick(nil)
    let created = day.fixture.service.events.first { $0.start == CalendarDates.text(day.at(15)) && $0.end == CalendarDates.text(day.at(16.5)) }
    try check("pick: «Poner» creates one block with all checked tasks, keeps them in the list, and closes composition",
        created != nil && created.flatMap { organizer.state.blockTasks[$0.eventID]?.map(\.taskID) } == [one, two]
        && organizer.composing == nil && column.filling == nil && row(one) != nil && row(two) != nil)
    try day.shell.undoAction?()
    try check("pick: one «Deshacer» removes the whole multi-task block", !day.fixture.service.events.contains { $0.eventID == created?.eventID })
    // Esc with 2+ checked tasks offers «Bloque descartado.» [Recuperar]; Esc with 0 tasks closes quietly.
    organizer.startPicking(DateInterval(start: day.at(15), end: day.at(16.5)))
    choose(one); choose(three)
    let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: day.fixture.window.window.windowNumber, context: nil, characters: "\u{1b}",
                               charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
    try check("pick: Esc with 2+ tasks cancels and offers «Recuperar»",
        day.shell.view.keyFirst(esc) && organizer.composing == nil && column.filling == nil && day.notice == "Bloque descartado.")
    try shot("5-fin")
    organizer.startPicking(DateInterval(start: day.at(15), end: day.at(16.5))); planner.step(1)
    try check("pick: changing day with nothing marked closes composition", organizer.composing == nil && column.filling == nil)
}

@MainActor private func runningGrows(_ state: URL, _ check: (String, Bool) throws -> Void) throws {
    let day = try Day(state, hour: 10), organizer = day.organizer
    let run = day.add("Conectar pagos", 10, 13), next = day.add("Correos", 13, 14), after = day.add("Repaso", 14.5, 15.5)
    organizer.render(); day.planner.onStart(run)
    try check("running: its countdown reads its end and it can be paused", day.shown(run)?.countdown == .running(until: day.at(13)) && {
        day.planner.onPause(run); let paused = day.shown(run)?.paused == true && day.shown(run)?.countdown == .paused(left: 3 * 3600)
        day.planner.onPause(run); return paused && day.shown(run)?.paused == false }())
    day.setClock(12); organizer.render()
    day.planner.onExtend(run)
    try check("+15 min: the timer grows and the next block steps aside; the one with room stays", day.shown(run)?.countdown == .running(until: day.at(13.25))
        && spin { day.hours(next) == [13.25, 14.25] } && day.hours(after) == [14.5, 15.5] && day.notice.hasPrefix("+15 min. «") && day.notice.contains("pasa a las 13:15"))
    try day.shell.undoAction?()
    try check("+15 min: one «Deshacer» takes the minutes and the push back", spin { day.hours(next) == [13, 14] } && day.shown(run)?.countdown == .running(until: day.at(13)))
    // Past its end, still working.
    day.setClock(13 + 2 / 60.0); organizer.render()
    try check("overtime: the next block leaves it a quarter of an hour, with its way back", spin { day.hours(next) == [13.25, 14.25] } && day.notice.hasPrefix("Sigues con «Conectar pagos»"))
    try day.shell.undoAction?()
    day.setClock(13 + 4 / 60.0); organizer.render()
    try check("overtime: undone, it is not pushed again in the same quarter", spin { day.hours(next) == [13, 14] })
    // A timer forgotten for hours: a block whose time passed whole is not dragged along with it.
    day.setClock(14 + 20 / 60.0); organizer.render()
    try check("overtime: a block whose hours passed whole stays there, and one it has not reached too", spin { day.hours(after) == [14.5, 15.5] } && day.hours(next) == [13, 14])
    day.setClock(14 + 31 / 60.0); organizer.render()
    try check("overtime: each quarter moves only what it reaches", spin { day.hours(after) == [14.75, 15.75] } && day.hours(next) == [13, 14])
}

/// Nothing leaves the calendar for going on past midnight, nor by the app itself.
@MainActor private func pastMidnight(_ state: URL, _ check: (String, Bool) throws -> Void) throws {
    let day = try Day(state, hour: 20), organizer = day.organizer, service = day.fixture.service
    let run = day.add("Conectar pagos", 20, 21), next = day.add("Correos", 21, 21.5), late = day.add("Repaso", 21.5, 23.9)
    let night = day.fixture.event("Guardia", day.at(23.5).addingTimeInterval(86400), day.at(23.5).addingTimeInterval(86400 + 7200)); service.events.append(night)
    organizer.render(); day.planner.onStart(run)
    day.setClock(21 + 2 / 60.0); organizer.render()
    try check("midnight: working past its end moves what has room, takes nothing out and says it (\(day.notice))", spin { day.hours(next) == [21.25, 21.75] && day.notice.contains("«Repaso» no cabe y se queda a las 21:30.") } && !spin(timeout: 0.3) { day.hours(late) != [21.5, 23.9] })
    // «+15 min» over one with no room: the timer grows, it is said, and it is taken back.
    let tight = try Day(state.appendingPathComponent("tight"), hour: 20), only = tight.add("Conectar pagos", 20, 21.5), last = tight.add("Repaso", 21.5, 23.9)
    tight.organizer.render(); tight.planner.onStart(only); tight.planner.onExtend(only)
    try check("midnight: «+15 min» over a block with no room leaves it there and says it (\(tight.notice))", tight.shown(only)?.countdown == .running(until: tight.at(21.75))
        && spin { tight.notice.contains("«Repaso» no cabe y se queda a las 21:30.") } && tight.hours(last) == [21.5, 23.9])
    try tight.shell.undoAction?()
    try check("midnight: …and «Deshacer» takes the minutes back", spin { tight.shown(only)?.countdown == .running(until: tight.at(21.5)) })
    // The next day, a block that ends in the one after.
    let first = day.fixture.event("Primero", day.at(9).addingTimeInterval(86400), day.at(10).addingTimeInterval(86400)); service.events.append(first)
    let second = day.fixture.event("Segundo", day.at(10).addingTimeInterval(86400), day.at(11).addingTimeInterval(86400)); service.events.append(second)
    organizer.anchor = day.fixture.today.addingTimeInterval(86400); organizer.render()
    day.drag(first.eventID, by: 0.5)
    try check("midnight: moving another block does not take away one that goes on past it", spin { day.hours(second.eventID) == [34.5, 35.5] } && !spin(timeout: 0.3) { day.hours(night.eventID) != [47.5, 49.5] })
}

/// A task's block somebody is invited to: Google would write to them, so nothing takes it along.
@MainActor private func guestsStay(_ state: URL, _ check: (String, Bool) throws -> Void) throws {
    let day = try Day(state, hour: 10), organizer = day.organizer, service = day.fixture.service
    let run = day.add("Conectar pagos", 10, 13), after = day.add("Correos", 15, 16), late = day.add("Repaso", 20, 21, task: day.fixture.taskID("t1"))
    func invite(_ title: String, _ from: Double, _ to: Double, _ task: String) -> String {
        let id = day.add(title, from, to, task: day.fixture.taskID(task)), index = service.events.firstIndex { $0.eventID == id }!
        service.events[index].hasOtherAttendees = true; service.events[index].attendees = [CalendarAttendee(email: "ana@example.com", name: "Ana")]
        return id
    }
    let shared = invite("Preparar demo", 13, 14, "t4")
    organizer.render(); day.planner.onStart(run)
    day.setClock(12.5); organizer.render(); day.planner.onExtend(run)
    let grown = day.shown(run)?.countdown == .running(until: day.at(13.25))
    day.setClock(13 + 20 / 60.0); organizer.render(); spin(timeout: 0.3) { false }
    try check("guests: neither «+15 min» nor working past the end moves it, and it is said", grown && day.hours(shared) == [13, 14] && service.told.isEmpty && day.notice.contains("«Preparar demo»: tiene invitados y no se mueve"))
    day.drag(after, by: -1.5); spin(timeout: 0.3) { false }
    try check("guests: a block dropped on it goes after it", day.hours(shared) == [13, 14] && day.hours(after)?.first == 14 && service.told.isEmpty)
    // A meeting lands on it: there is no «Reajustar» to press.
    let evening = service.events.firstIndex { $0.eventID == late }!
    service.events[evening].hasOtherAttendees = true; service.events[evening].attendees = [CalendarAttendee(email: "ana@example.com", name: "Ana")]
    let meeting = day.add("Reunión", 20.5, 21, foreign: true); organizer.render()
    let view = day.planner.grid.itemViews[late]
    try check("guests: a clash is still marked, and «Reajustar» is not offered", view?.clashes == true && view?.readjustable == false && view?.offersAction == false)
    // Its own session: the timer grows, its hours in Google do not.
    organizer.finishOpen(); day.setClock(20); service.events.removeAll { $0.eventID == meeting }
    organizer.render(); day.planner.onStart(late); day.planner.onExtend(late); spin(timeout: 0.3) { false }
    try check("guests: «+15 min» in its own block grows only the timer", organizer.openSession.map { organizer.secondsLeft($0) } == 75 * 60 && day.hours(late) == [20, 21] && service.told.isEmpty)
    let near = day.add("Correos dos", 21.25, 22); organizer.render(); day.planner.onExtend(late)
    let pushed = spin { day.hours(near)?.first == 21.5 }
    try day.shell.undoAction?()
    try check("guests: neither does taking it back", pushed && spin { day.hours(near)?.first == 21.25 } && day.hours(late) == [20, 21] && service.told.isEmpty)
    // The editor no longer shows them: a block changed there keeps its guests, and still counts as shared.
    _ = invite("Con Ana", 22.5, 23, "t3"); organizer.render()
    let shown = service.events.first { $0.title == "Con Ana" }!
    var draft = organizer.draft(shown)!; draft.title = "Con Ana, final"
    organizer.saveDraft(draft); day.planner.scopeDialog?.answer(.alertFirstButtonReturn); organizer.render()
    let edited = service.events.first { $0.eventID == shown.eventID }
    try check("guests: changed in the editor, it keeps them and nothing pushes it", edited?.title == "Con Ana, final" && edited?.attendees == shown.attendees
        && edited?.hasOtherAttendees == true && day.planner.state.items.first { $0.id == shown.eventID }?.guests == true)
    var unread = shown; unread.hasOtherAttendees = false
    try check("guests: known by the list itself too", organizer.fields(draft, over: unread).hasOtherAttendees && !organizer.fields(draft, over: nil).hasOtherAttendees)
}

/// What he does himself to a block with guests: it says who hears of it before doing it, and so does taking it back.
@MainActor private func guestsAsked(_ state: URL, _ check: (String, Bool) throws -> Void) throws {
    let day = try Day(state, hour: 9), organizer = day.organizer, service = day.fixture.service, planner = day.planner
    let id = day.add("Reunión", 12, 13, task: day.fixture.taskID("t4"))
    func edit(_ change: (inout CalendarEvent) -> Void) { change(&service.events[service.events.firstIndex { $0.eventID == id }!]); organizer.render() }
    edit { $0.hasOtherAttendees = true; $0.attendees = [CalendarAttendee(email: "yo@example.com", organizer: true, isSelf: true)] + ["ana", "luis"].map { CalendarAttendee(email: $0 + "@example.com") } }
    service.writeDelay = 0.05
    func asks(_ heading: String, _ note: String, _ buttons: [String]) -> Bool {
        guard let dialog = planner.scopeDialog else { return false }
        return dialog.heading == heading && dialog.alert.informativeText == note && dialog.alert.buttons.map(\.title) == buttons
    }
    func yes() { planner.scopeDialog?.answer(.alertFirstButtonReturn) }
    func title() -> String? { service.events.first { $0.eventID == id }?.title }

    day.drag(id, by: 1)
    try check("asked: moving it says who is told, and nothing is written yet", asks("Mover «Reunión»", "Se avisará a 2 invitados.", ["Mover y avisar", "Cancelar"]) && day.hours(id) == [12, 13] && service.told.isEmpty)
    organizer.render()
    try check("asked: it is seen where it would go, also if the day is drawn again meanwhile", day.shown(id)?.start == day.at(13) && day.hours(id) == [12, 13])
    try check("asked: ↵ never writes to anybody; esc leaves", planner.scopeDialog?.alert.buttons.map(\.keyEquivalent) == ["", "\u{1b}"])
    planner.scopeDialog?.answer(.alertSecondButtonReturn); spin(timeout: 0.2) { false }
    try check("asked: Cancelar leaves it as it was", day.shown(id)?.start == day.at(12) && day.hours(id) == [12, 13] && service.told.isEmpty)
    // With Calendar's own keys, the same.
    planner.grid.select(id)
    let down = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .option], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 125)!
    let keyed = planner.grid.handleKey(down) && asks("Mover «Reunión»", "Se avisará a 2 invitados.", ["Mover y avisar", "Cancelar"])
    planner.scopeDialog?.answer(.alertSecondButtonReturn); spin(timeout: 0.2) { false }
    try check("asked: with the keyboard too, and Cancelar leaves it", keyed && day.shown(id)?.start == day.at(12) && day.hours(id) == [12, 13] && service.told.isEmpty)
    day.drag(id, by: 1); yes()
    try check("asked: agreed, it moves and they are told once", spin { day.notice == "Bloque movido." } && day.hours(id) == [13, 14] && service.told.count == 1)
    try day.shell.undoAction?()
    try check("asked: taking it back asks too, and says nothing before", asks("Deshacer «Reunión»", "Se avisará a 2 invitados.", ["Deshacer y avisar", "Cancelar"]) && day.notice.isEmpty && day.hours(id) == [13, 14])
    planner.scopeDialog?.answer(.alertSecondButtonReturn)
    try check("asked: not now, and it can still be taken back", day.hours(id) == [13, 14] && service.told.count == 1 && day.notice == "Bloque movido.")
    day.shell.undoLast(); yes()
    try check("asked: ⌘Z, agreed", spin { day.hours(id) == [12, 13] } && service.told.count == 2)
    spin(timeout: 0.3) { false }

    // Eva is invited with the question on screen: he has not agreed to that, neither to move it nor to take it back.
    let all = service.events.first { $0.eventID == id }!.attendees
    day.drag(id, by: 1); edit { $0.attendees.append(CalendarAttendee(email: "eva@example.com")) }; yes()
    try check("asked: somebody invited with the question open, it asks again", asks("Mover «Reunión»", "Se avisará a 3 invitados.", ["Mover y avisar", "Cancelar"]) && day.shown(id)?.start == day.at(13) && day.hours(id) == [12, 13] && service.told.count == 2)
    yes()
    try check("asked: and then it moves", spin { day.notice == "Bloque movido." && day.hours(id) == [13, 14] } && service.told.count == 3)
    day.shell.undoLast(); edit { $0.attendees.append(CalendarAttendee(email: "leo@example.com")) }; yes()
    try check("asked: the same to take it back", asks("Deshacer «Reunión»", "Se avisará a 4 invitados.", ["Deshacer y avisar", "Cancelar"]) && day.hours(id) == [13, 14] && service.told.count == 3)
    yes()
    try check("asked: and then it goes back", spin { day.hours(id) == [12, 13] } && service.told.count == 4)
    spin(timeout: 0.3) { false }; edit { $0.attendees = all }; service.told.removeLast(2)

    // In the editor.
    planner.onEdit(id); var draft = organizer.screen.blockEditor!.draft
    draft.title = "Revisión"; organizer.screen.blockEditor!.onSave(draft)
    let named = asks("Guardar «Reunión»", "Se avisará a 2 invitados.", ["Guardar y avisar", "Cancelar"])
    planner.scopeDialog?.answer(.alertSecondButtonReturn)
    try check("asked: a new name asks; Cancelar keeps the editor open with it", named && organizer.screen.blockEditor != nil && title() == "Reunión" && service.told.count == 2)
    organizer.screen.blockEditor!.onSave(draft); yes()
    try check("asked: agreed, it is saved", spin { title() == "Revisión" } && organizer.screen.blockEditor == nil && service.told.count == 3)
    spin(timeout: 0.3) { false }
    // With the question on screen somebody is invited and the notes change: he is asked again, and his hour goes over all of it.
    let friends = service.events.first { $0.eventID == id }!.attendees
    planner.onEdit(id); draft = organizer.screen.blockEditor!.draft; draft.start = day.at(13); draft.end = day.at(14); organizer.screen.blockEditor!.onSave(draft)
    edit { $0.attendees.append(CalendarAttendee(email: "eva@example.com")); $0.notes = "Sala 2"; $0.lastModified = "2" }; yes()
    let asked = asks("Guardar «Revisión»", "Se avisará a 3 invitados.", ["Guardar y avisar", "Cancelar"]); yes()
    let kept = spin { day.hours(id) == [13, 14] }, whole = service.events.first { $0.eventID == id }
    try check("editor: his hour goes over the event as it is by then, with who came and its new notes (\(day.notice))", asked && kept && whole?.attendees.count == friends.count + 1 && whole?.notes == "Sala 2" && organizer.screen.blockEditor == nil)
    spin(timeout: 0.3) { false }
    // The same hour changed elsewhere: his stays in the editor, and saving again is his word.
    planner.onEdit(id); draft = organizer.screen.blockEditor!.draft; draft.start = day.at(15); draft.end = day.at(16); organizer.screen.blockEditor!.onSave(draft)
    edit { $0.start = CalendarDates.text(day.at(10)); $0.end = CalendarDates.text(day.at(11)); $0.lastModified = "3" }; yes()
    try check("editor: the same changed elsewhere, nothing is written and what he wrote stays (\(day.notice))", organizer.screen.blockEditor != nil && day.hours(id) == [10, 11] && day.notice.contains("de 10:00 a 11:00"))
    organizer.screen.blockEditor!.onSave(draft); yes()
    try check("editor: saved again, his stays", spin { day.hours(id) == [15, 16] } && organizer.screen.blockEditor == nil)
    spin(timeout: 0.3) { false }
    // What clashed is named: other notes are not said to be another hour. And one more clash is told too.
    planner.onEdit(id); draft = organizer.screen.blockEditor!.draft; draft.notes = "Las mías"
    edit { $0.notes = "Las de Ana"; $0.lastModified = "4" }; organizer.screen.blockEditor!.onSave(draft)
    let notes = day.notice; draft.title = "Otro nombre"; edit { $0.title = "El de Ana"; $0.lastModified = "5" }; organizer.screen.blockEditor!.onSave(draft)
    try check("editor: it says what has changed, each time (\(notes) / \(day.notice))", notes.contains("las notas") && !notes.contains("la hora") && day.notice.contains("el título y las notas") && title() == "El de Ana")
    organizer.screen.blockEditor!.onCancel(); edit { $0.title = "Revisión" }
    // Moved to another day meanwhile, it is not on screen: the editor stays and says where it is.
    planner.onEdit(id); draft = organizer.screen.blockEditor!.draft; draft.start = day.at(17); draft.end = day.at(18)
    let far = Calendar.current.date(byAdding: .day, value: 3, to: day.at(9))!
    edit { $0.start = CalendarDates.text(far); $0.end = CalendarDates.text(far.addingTimeInterval(3600)); $0.lastModified = "6" }
    organizer.screen.blockEditor!.onSave(draft)
    try check("editor: moved to another day, what he wrote is not lost (\(day.notice))", organizer.screen.blockEditor != nil && day.notice.contains("de 9:00 a 10:00"))
    let away = service.events.firstIndex { $0.eventID == id }!, moved = service.events.remove(at: away); organizer.googleCache.removeAll { $0.eventID == id }; organizer.render()
    organizer.screen.blockEditor!.onSave(draft)
    try check("editor: not found, it stays open and says so (\(day.notice))", organizer.screen.blockEditor != nil && day.notice.hasPrefix("No encuentro este bloque"))
    service.events.insert(moved, at: away)
    organizer.screen.blockEditor!.onCancel(); edit { $0.start = CalendarDates.text(day.at(15)); $0.end = CalendarDates.text(day.at(16)) }
    // Refused once the editor has closed: why, and the way back to what he wrote.
    planner.onEdit(id); draft = organizer.screen.blockEditor!.draft; draft.title = "Con prisa"; service.versioned = true
    service.events[service.events.firstIndex { $0.eventID == id }!].lastModified = "7"; organizer.screen.blockEditor!.onSave(draft); yes()
    let why = spin { day.notice.contains("Revísala antes de editar") }, closed = organizer.screen.blockEditor == nil; day.shell.undoAction.map { try? $0() }
    try check("editor: refused after closing, it says why and gives back what he wrote (\(day.notice))", why && closed && organizer.screen.blockEditor?.draft.title == "Con prisa")
    organizer.screen.blockEditor?.onCancel(); service.versioned = false; day.shell.forgetUndo()
    edit { $0.start = CalendarDates.text(day.at(12)); $0.end = CalendarDates.text(day.at(13)); $0.attendees = friends; $0.notes = "" }; service.told = Array(service.told.prefix(3))
    planner.onColor(id, "5")
    try check("asked: a colour is nobody else's business", planner.scopeDialog == nil && spin { service.events.first { $0.eventID == id }?.colorID == "5" } && service.told.count == 3)
    spin(timeout: 0.3) { false }

    // Whatever forgets to ask is refused, and said.
    organizer.writeMove(id, start: day.at(15), end: day.at(16), scope: .this)
    try check("asked: a way that did not ask writes nothing", spin { day.notice.contains("tiene invitados") || day.notice.contains("Tiene invitados") } && day.hours(id) == [12, 13] && service.told.count == 3)

    // Who hears is worked out when it is taken back: with the link Google gave it meanwhile, and whoever was invited since.
    spin(timeout: 0.3) { false }; service.told = []
    planner.onEdit(id); draft = organizer.screen.blockEditor!.draft; draft.addMeet = true; organizer.screen.blockEditor!.onSave(draft); yes()
    _ = spin { day.notice == "Guardado en Google Calendar." }
    edit { $0.addMeet = false; $0.meetURL = "https://meet.google.com/abc-defg-hij" }
    day.shell.undoLast()
    let link = asks("Deshacer «Revisión»", "Se avisará a 2 invitados.", ["Deshacer y avisar", "Cancelar"]); yes()
    try check("asked: a video call added is taken back", link && spin { service.events.first { $0.eventID == id }?.meetURL == "" } && service.told.count == 2)
    spin(timeout: 0.3) { false }
    // Taken back before its link comes: it may be there already, and with it their email. Cancelled, it is still asked for.
    planner.onEdit(id); draft = organizer.screen.blockEditor!.draft; draft.addMeet = true; organizer.screen.blockEditor!.onSave(draft); yes()
    _ = spin { day.notice == "Guardado en Google Calendar." }
    planner.onEdit(id); let shows = organizer.screen.blockEditor!.draft.addMeet; organizer.closeEditor()
    let wrote = service.told.count; day.shell.undoLast()
    let unsure = asks("Deshacer «Revisión»", "Se avisará a 2 invitados.", ["Deshacer y avisar", "Cancelar"]) && !day.notice.hasPrefix("Deshecho"); yes()
    try check("asked: one asked for and not seen yet, too", shows && unsure && spin { service.events.first { $0.eventID == id }?.addMeet == false } && service.told.count == wrote + 1)
    // And one he had taken away: it comes back with another link, and it is said.
    edit { $0.meetURL = "https://meet.google.com/abc-defg-hij" }; spin(timeout: 0.3) { false }
    planner.onEdit(id); draft = organizer.screen.blockEditor!.draft; draft.meetURL = ""; organizer.screen.blockEditor!.onSave(draft); yes()
    _ = spin { service.events.first { $0.eventID == id }?.meetURL == "" && day.notice == "Guardado en Google Calendar." }
    day.shell.undoLast(); let wanted = asks("Deshacer «Revisión»", "Se avisará a 2 invitados.", ["Deshacer y avisar", "Cancelar"]); yes()
    try check("asked: a video call taken away comes back, and it says that its link may be another (\(day.notice))", wanted && spin { service.events.first { $0.eventID == id }?.addMeet == true } && day.notice == "Deshecho. Comprueba el enlace del Meet: puede ser nuevo.")
    // Its link comes with the editor open: what he saves is a name, and the call is the same.
    for before in [true, false] {
        edit { $0.addMeet = before; $0.meetURL = "" }; planner.onEdit(id); draft = organizer.screen.blockEditor!.draft
        edit { $0.addMeet = false; $0.meetURL = "https://meet.google.com/abc-defg-hij" }
        draft.title = before ? "Con enlace" : "Revisión"; organizer.screen.blockEditor!.onSave(draft); yes()
        try check("asked: a link that comes with the editor open stays (\(before))", spin { title() == draft.title } && service.events.first { $0.eventID == id }.map { $0.meetURL.hasSuffix("abc-defg-hij") && !$0.addMeet } == true)
        spin(timeout: 0.3) { false }
    }
    // Unless he takes it away there: the link that came goes too.
    edit { $0.addMeet = true; $0.meetURL = "" }; planner.onEdit(id); draft = organizer.screen.blockEditor!.draft; draft.addMeet = false
    edit { $0.addMeet = false; $0.meetURL = "https://meet.google.com/abc-defg-hij" }; organizer.screen.blockEditor!.onSave(draft); yes()
    try check("asked: taken away in the editor, it goes though its link came meanwhile", spin { service.events.first { $0.eventID == id }.map { $0.meetURL.isEmpty && !$0.addMeet } == true })
    service.told = Array(service.told.prefix(2)); spin(timeout: 0.3) { false }
    let solo = day.add("Lectura", 16, 17); organizer.render(); day.drag(solo, by: 1)
    _ = spin { day.notice == "Bloque movido." }
    service.events[service.events.firstIndex { $0.eventID == solo }!].hasOtherAttendees = true; organizer.render()
    day.shell.undoLast()
    let since = asks("Deshacer «Lectura»", "Se avisará a sus invitados.", ["Deshacer y avisar", "Cancelar"]); yes()
    try check("asked: somebody invited since hears of it", since && spin { day.hours(solo) == [16, 17] } && service.told.count == 3)
    spin(timeout: 0.3) { false }

    // «Mover» and a push are put back by the hours alone: whoever was invited in Google since then is asked about all the same.
    let late = day.add("Repaso", 19, 20); organizer.render()
    organizer.rearrange(PlannerRearrangement(block: .init(id: late, start: day.at(20), end: day.at(21))), notice: "Repaso movido.")
    _ = spin { day.notice == "Repaso movido." && day.hours(late) == [20, 21] }
    service.events[service.events.firstIndex { $0.eventID == late }!].attendees = [CalendarAttendee(email: "ana@example.com")]; organizer.render()
    day.shell.undoLast(); spin(timeout: 0.2) { false }
    try check("asked: invited after a push, nothing goes back until he agrees", asks("Deshacer «Repaso»", "Se avisará a 1 invitado.", ["Deshacer y avisar", "Cancelar"]) && day.hours(late) == [20, 21] && service.told.count == 3)
    yes()
    try check("asked: and then it does", spin { day.hours(late) == [19, 20] } && service.told.count == 4)
    spin(timeout: 0.3) { false }
    // A booked room is nobody.
    let booked = day.add("Sala", 10, 11); service.events[service.events.firstIndex { $0.eventID == booked }!].hasRoom = true; organizer.render()
    day.drag(booked, by: 0.5)
    let straight = planner.scopeDialog == nil && spin { day.hours(booked) == [10.5, 11.5] && day.notice == "Bloque movido." }; day.shell.undoLast()
    try check("asked: with only a room nothing is asked, nor to take it back", straight && planner.scopeDialog == nil && spin { day.hours(booked) == [10, 11] } && service.told.count == 4)
    // Deleted and brought back: neither its room nor the link of its video call are the ones it had.
    service.events[service.events.firstIndex { $0.eventID == booked }!].meetURL = "https://meet.google.com/abc-defg-hij"; organizer.render()
    organizer.deleteBlock(booked); _ = spin { !service.events.contains { $0.title == "Sala" } }; day.shell.undoLast()
    try check("asked: brought back without its room, its video call is spoken of too (\(day.notice))", spin { service.events.contains { $0.title == "Sala" } }
        && day.notice == "«Sala» ha vuelto sin su sala: resérvala otra vez en Google Calendar. El enlace del Meet puede ser nuevo.")
    service.events.removeAll { $0.title == "Sala" }; organizer.render()
    spin(timeout: 0.3) { false }

    // Google answers with the question on screen: one «Deshacer», not two; and none if it refuses.
    service.writeDelay = 0.4
    var steps = day.shell.undoSteps.count
    day.drag(id, by: 1); yes(); day.shell.undoLast()
    let early = planner.scopeDialog != nil; spin(timeout: 0.8) { false }
    try check("asked: its answer does not offer it again behind the question", early && planner.scopeDialog != nil && day.notice.isEmpty && day.shell.undoSteps.count == steps)
    yes()
    try check("asked: and once taken back nothing is left of it", spin { day.hours(id) == [12, 13] } && day.shell.undoSteps.count == steps)
    spin(timeout: 0.8) { false }
    service.rejectedMoves = ["Revisión"]; day.drag(id, by: 1); yes(); day.shell.undoLast()
    try check("asked: refused, the question goes with it", planner.scopeDialog != nil && spin { planner.scopeDialog == nil } && day.hours(id) == [12, 13] && day.shell.undoSteps.count == steps)
    service.rejectedMoves = []; service.writeDelay = 0.05; spin(timeout: 0.3) { false }

    // With the window closed it opens; if it could not, it is as «Cancelar» and the step is still there.
    var opened = 0; steps = day.shell.undoSteps.count
    planner.onUnseen = { opened += 1 }; day.drag(id, by: 1)
    try check("asked: nobody sees the question, nothing is done", opened == 1 && planner.scopeDialog == nil && day.shown(id)?.start == day.at(12) && day.shell.undoSteps.count == steps)
    planner.onUnseen = nil; day.drag(id, by: 1); yes(); _ = spin { day.notice == "Bloque movido." }
    planner.onUnseen = { opened += 1 }; day.shell.undoLast()
    try check("asked: ⌘Z with the window closed is not spent", opened == 2 && day.hours(id) == [13, 14] && day.notice == "Bloque movido." && day.shell.undoSteps.count == steps + 1)
    // Another question over it: the first is answered «Cancelar».
    planner.onUnseen = nil; day.shell.undoLast(); planner.onDelete(id)
    try check("asked: a second question keeps what the first was about", planner.scopeDialog?.heading == "Eliminar «Revisión»" && day.shell.undoSteps.count == steps + 1)
    planner.scopeDialog?.answer(.alertSecondButtonReturn); day.shell.undoLast(); yes(); _ = spin { day.hours(id) == [12, 13] }
    spin(timeout: 0.3) { false }; service.told = Array(repeating: "", count: 3)

    planner.onDelete(id)
    try check("asked: deleting says they are not told", asks("Eliminar «Revisión»", "Los 2 invitados no recibirán aviso.", ["Eliminar", "Cancelar"]) && title() != nil)
    yes()
    try check("asked: and does it", title() == nil && service.told.count == 3)
    try day.shell.undoAction?()
    let again = asks("Deshacer «Revisión»", "Se avisará a 2 invitados.", ["Deshacer y avisar", "Cancelar"]); yes()
    try check("asked: bringing it back invites them again", again && spin { service.events.contains { $0.title == "Revisión" } } && service.told.count == 4)
    var weekly = day.fixture.event("Semanal", day.at(18), day.at(19), guests: true); weekly.attendees = [CalendarAttendee(email: "ana@example.com")]
    weekly.recurrent = true; weekly.recurrence = ["RRULE:FREQ=WEEKLY;BYDAY=MO"]; service.events.append(weekly); organizer.render()
    planner.onChangeBlock(weekly.eventID, day.at(18.5), day.at(19.5))
    try check("asked: a series asks both things at once", asks("Mover «Semanal»", "Es un bloque que se repite. Se avisará a 1 invitado.", ["Solo este", "Este y los siguientes", "Todos", "Cancelar"]))
    planner.scopeDialog?.onCancel()
    // Another colour writes to nobody, unless it splits the series: that one gets another link.
    service.events[service.events.firstIndex { $0.eventID == weekly.eventID }!].meetURL = "https://meet.google.com/abc-defg-hij"; organizer.render()
    planner.onColor(weekly.eventID, "5")
    try check("asked: which of the three writes, and that one is not ↵", asks("Guardar «Semanal»", "Es un bloque que se repite. «Este y los siguientes» cambia el enlace de la reunión: se avisará a 1 invitado.", ["Solo este", "Este y los siguientes", "Todos", "Cancelar"])
        && planner.scopeDialog?.writing.map(\.title) == ["Este y los siguientes"] && planner.scopeDialog?.alert.buttons.first?.keyEquivalent == "\r")
    planner.scopeDialog?.onCancel()
    try check("asked: the yes stays in no event", service.events.allSatisfy { !$0.tellsGuests })
}

/// «Unirse»: in the day and in the notch from five minutes before; only a click opens it.
@MainActor private func joined(_ state: URL, _ folder: URL, _ check: (String, Bool) throws -> Void) throws {
    let day = try Day(state, hour: 15), organizer = day.organizer, service = day.fixture.service
    var opened: [String] = []; organizer.openURL = { opened.append($0.absoluteString) }
    let surface = SystemNotchSurface(preferences: NotchPreferencesStub(), screen: { nil }, present: { _ in }, watchesScreenCapture: false) { _ in }
    let notch = OrganizerNotch(notch: surface, organizer: organizer, now: { Date(timeIntervalSince1970: day.fixture.clock.now / 1000) })
    defer { notch.stop(); organizer.stop() }
    let run = day.add("Conectar pagos", 14.5, 15.9), meeting = day.add("Reunión Tienda", 16, 16.5, foreign: true), later = day.add("Daily", 16.5, 17, foreign: true)
    service.events[service.events.firstIndex { $0.eventID == meeting }!].notes = "Sala: <a href=\"https://us02web.zoom.us/j/123?pwd=x\">entrar</a>"
    service.events[service.events.firstIndex { $0.eventID == later }!].meetURL = "https://meet.google.com/abc-defg-hij"
    organizer.render(); day.planner.onStart(run)
    try check("join: an hour before there is nothing, and the next look is five minutes before", day.shown(meeting)?.joinURL == nil && surface.view.feed.join == nil
        && organizer.meetingWake.map { abs($0.fireDate.timeIntervalSinceNow - 55 * 60) < 5 } == true)
    day.setClock(16 - 5 / 60.0); organizer.meetingWake?.fire()
    try check("join: at 15:55 the day and the notch offer it, and nothing opens alone", day.shown(meeting)?.joinURL == "https://us02web.zoom.us/j/123?pwd=x"
        && surface.view.feed.join == "Reunión Tienda" && opened.isEmpty)
    try fixtureShot(day, folder.appendingPathComponent("unirse-dia.png"))
    day.planner.grid.itemViews[meeting]?.join?.performClick(nil); surface.view.events.join()
    try check("join: each click opens the link once", opened == Array(repeating: "https://us02web.zoom.us/j/123?pwd=x", count: 2))
    day.setClock(16); organizer.render()
    try check("join: the next look is when the second one opens", organizer.meetingWake.map { abs($0.fireDate.timeIntervalSinceNow - 25 * 60) < 5 } == true)
    day.setClock(16 + 25 / 60.0); organizer.meetingWake?.fire()
    surface.view.events.join(); day.planner.grid.itemViews[meeting]?.join?.performClick(nil)
    try check("join: of two in a row, each has its own in the day and the notch offers the one about to begin", day.shown(meeting)?.joinURL != nil && day.shown(later)?.joinURL != nil
        && surface.view.feed.join == "Daily" && opened.suffix(2) == ["https://meet.google.com/abc-defg-hij", "https://us02web.zoom.us/j/123?pwd=x"])
    try check("overtime: «Después» in the notch never names what has already begun", surface.view.feed.nextBlock == "16:30 · Daily")
    try fixtureShot(day, folder.appendingPathComponent("unirse-seguidas-dia.png"))
    day.shell.refresh()
    surface.view.state.notchWidth = 180
    surface.update(day.shell.presentation); surface.view.state.hover(true)
    surface.view.frame.size = NSSize(width: surface.view.state.width, height: surface.view.state.height)
    try snapshot(surface.view, folder.appendingPathComponent("unirse-seguidas-notch.png"))
    day.setClock(16.5); organizer.meetingWake?.fire()
    try check("join: the first one goes when it ends", day.shown(meeting)?.joinURL == nil && day.shown(later)?.joinURL != nil)
}
