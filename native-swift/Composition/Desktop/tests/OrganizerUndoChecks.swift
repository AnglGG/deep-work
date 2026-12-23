import AppKit
@testable import DesktopComposition
import CalendarDomain
import NativeApp
import Sessions
import TasksDomain
@testable import PlannerUI
@testable import AppShell

/// ⌘Z takes back the last thing done, a task or a block, however long ago its notice went; again, the one before. What
/// can no longer be taken back is said, and nothing older is touched in its place.
@MainActor func organizerUndoChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try undoOrderChecks(root.appendingPathComponent("order"), check)
    try undoRefusalChecks(root.appendingPathComponent("refusal"), check)
    try undoWaitingChecks(root.appendingPathComponent("waiting"), check)
    try undoTogetherChecks(root.appendingPathComponent("together"), check)
}

@MainActor private struct UndoDay {
    let fixture: OrganizerFixture, block: CalendarEvent, practice: String, budget: String
    var organizer: DesktopOrganizer { fixture.organizer }
    var shell: ShellHost { fixture.app.shell }
    var notice: String { shellNotice(fixture) }
    init(_ root: URL, delay: TimeInterval = 0) throws {
        fixture = try OrganizerFixture(root); _ = try fixture.start()
        fixture.service.writeDelay = delay
        block = fixture.event("Informe", fixture.at(16), fixture.at(17))
        fixture.service.events.append(block)
        practice = fixture.taskID("t1"); budget = fixture.taskID("t2")
        fixture.runtime.calendar.refresh(); fixture.organizer.render()
    }
    /// ⌘Z, as the window gets it.
    func undo() {
        _ = shell.handleKey(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0,
            context: nil, characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!)
    }
    /// The notice of the last change goes.
    func wait() { fixture.clock.now += 9000; shell.pulse() }
    func done(_ id: String) -> Bool { fixture.source.items[id]?.completed == true }
    func complete(_ id: String, _ origin: String) { organizer.complete(id); spin { done(origin) } }
    /// Where the block starts now, whatever id it has.
    var hour: Date? { fixture.service.events.first { $0.title == "Informe" }.flatMap { CalendarDates.parse($0.start) } }
    func move(_ hour: Int, _ minute: Int = 0) {
        let start = fixture.at(hour, minute), id = fixture.service.events.first { $0.title == "Informe" }!.eventID
        organizer.changeBlock(id, start: start, end: start.addingTimeInterval(3600))
    }
}

@MainActor private func undoOrderChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    // The one that changed Ángel's calendar unseen: a block moved, later a task done, and ⌘Z once its notice was gone.
    let day = try UndoDay(root.appendingPathComponent("late"))
    day.move(18); day.wait()
    day.complete(day.practice, "t1"); day.wait()
    day.undo()
    try check("⌘Z once the notice is gone reopens the task just done, and the block moved before stays where it is",
        spin(timeout: 2) { !day.done("t1") } && day.hour == day.fixture.at(18))
    try check("…and says what it took back (\(day.notice))", day.notice == "Deshecho: Hecha en Todoist.")
    day.undo()
    try check("⌘Z again goes on to the block", spin(timeout: 2) { day.hour == day.fixture.at(16) } && day.notice == "Deshecho: Bloque movido.")
    day.undo()
    try check("With nothing left it says so, in plain words (\(day.notice))", day.notice == "No hay nada que deshacer.")

    // Many, tasks and blocks mixed, with the block deleted on the way: back one at a time in the order they were done.
    let long = try UndoDay(root.appendingPathComponent("long"))
    long.move(17); long.wait()
    long.complete(long.practice, "t1")
    long.move(18)
    long.complete(long.budget, "t2"); long.wait()
    long.organizer.deleteBlock(long.block.eventID)
    func state() -> [String] {
        [long.hour.map { "\(Calendar.current.component(.hour, from: $0))" } ?? "sin bloque", long.done("t1") ? "1 hecha" : "1", long.done("t2") ? "2 hecha" : "2"]
    }
    try check("Five changes are made", state() == ["sin bloque", "1 hecha", "2 hecha"])
    let back = [["18", "1 hecha", "2 hecha"], ["18", "1 hecha", "2"], ["17", "1 hecha", "2"], ["17", "1", "2"], ["16", "1", "2"]]
    for (index, expected) in back.enumerated() {
        long.undo(); spin(timeout: 2) { state() == expected }
        try check("⌘Z \(index + 1) of 5 takes back one change, the last left: \(expected.joined(separator: ", ")) (\(state().joined(separator: ", ")))", state() == expected)
    }
}

@MainActor private func undoRefusalChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    // The block just moved is moved again in Google itself: its «Deshacer» would undo that, so it does nothing.
    let day = try UndoDay(root.appendingPathComponent("elsewhere"))
    day.complete(day.practice, "t1")
    day.move(18); day.wait()
    let index = day.fixture.service.events.firstIndex { $0.title == "Informe" }!
    day.fixture.service.events[index].start = CalendarDates.text(day.fixture.at(20)); day.fixture.service.events[index].end = CalendarDates.text(day.fixture.at(21))
    day.fixture.runtime.calendar.refresh(); day.organizer.render()
    day.undo()
    try check("A block changed elsewhere since is left as it is, and it is said (\(day.notice))",
        day.hour == day.fixture.at(20) && day.notice == "No se ha podido deshacer. El bloque ha cambiado después.")
    spin(timeout: 0.3) { !day.done("t1") }
    try check("…and the task done before it stays done", day.done("t1"))
    day.undo(); spin(timeout: 0.3) { !day.done("t1") }
    try check("…also with another ⌘Z", day.done("t1") && day.notice == "No hay nada que deshacer.")

    // A series has no way back.
    let series = try UndoDay(root.appendingPathComponent("series"))
    series.complete(series.practice, "t1")
    series.fixture.service.events[0].recurrent = true; series.fixture.service.events[0].seriesID = "s"
    series.fixture.runtime.calendar.refresh(); series.organizer.render()
    series.organizer.writeMove(series.block.eventID, start: series.fixture.at(18), end: series.fixture.at(19), scope: .all); series.wait()
    series.undo(); spin(timeout: 0.3) { !series.done("t1") }
    try check("After a whole series is moved, ⌘Z says it cannot and leaves the task before it (\(series.notice))",
        series.done("t1") && series.notice == "No se ha podido deshacer. Un cambio en una serie solo se corrige a mano.")

    // «Bloque reanudado», long after: another session is under way by now, and it is not the one to end.
    let session = try UndoDay(root.appendingPathComponent("session"))
    let running = session.fixture.event("Redes", session.fixture.at(13), session.fixture.at(15))
    session.fixture.service.events.append(running); session.fixture.runtime.calendar.refresh()
    try session.fixture.finishedSession(from: running, session.fixture.at(13), session.fixture.at(13, 30))
    session.organizer.render(); session.organizer.resumeBlock(running.eventID)
    let resumed = session.organizer.openSession?.id
    try session.fixture.runtime.commands.finish(); session.organizer.startBlock(session.block.eventID); session.wait()
    let other = session.organizer.openSession?.id
    try check("A block is resumed, ended, and another started", resumed != nil && other != nil && other != resumed)
    session.undo()
    try check("⌘Z never ends a session other than the one it speaks of (\(session.notice))", session.organizer.openSession?.id == other)
}

@MainActor private func undoWaitingChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    // Google answers later: the order is that of the gestures, not that of the answers.
    let day = try UndoDay(root.appendingPathComponent("answers"), delay: 0.25)
    day.move(18)
    day.organizer.complete(day.practice)
    day.undo()
    try check("⌘Z right after completing reopens the task although the block before it is still being saved",
        spin(timeout: 2) { !day.done("t1") && !day.organizer.blockWrites.values.contains { $0.status == .pending } } && day.hour == day.fixture.at(18))
    day.undo()
    try check("…and the next one is the block", spin(timeout: 2) { day.hour == day.fixture.at(16) })

    // Without network Google never answers: ⌘Z works all the same, and nothing of the change comes back later.
    let train = try UndoDay(root.appendingPathComponent("no-network"), delay: 1)
    train.move(17); train.move(18)
    train.undo()
    try check("⌘Z does not wait for Google (\(train.notice))", train.hour == train.fixture.at(17) && train.notice == "Deshecho: Bloque movido.")
    train.undo()
    try check("…and a block moved twice goes back step by step", train.hour == train.fixture.at(16))
    let linked = train.fixture.event("Práctica 4 de Redes", train.fixture.at(20), train.fixture.at(21), url: OrganizerPlan.blockURL(taskID: train.practice))
    train.fixture.service.events.append(linked); train.fixture.runtime.calendar.refresh(); train.organizer.render()
    let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: train.fixture.at(20))!
    train.organizer.changeBlock(linked.eventID, start: tomorrow, end: tomorrow.addingTimeInterval(3600))
    train.undo()
    spin(timeout: 3) { !train.organizer.blockWrites.values.contains { $0.status == .pending } }; spin(timeout: 0.3) { false }
    try check("Taken back before Google answered, its task keeps its day and no notice offers it again (\(train.notice))",
        train.fixture.source.items["t1"]?.due?.date == OrganizerFixture.day(train.fixture.today) && train.shell.view.undoButton.isHidden
            && train.fixture.service.events.first { $0.eventID == linked.eventID }.flatMap { CalendarDates.parse($0.start) } == train.fixture.at(20))

    // The note written on the phone after moving the block.
    let note = try UndoDay(root.appendingPathComponent("note"))
    note.move(18); note.wait()
    note.fixture.service.events[note.fixture.service.events.firstIndex { $0.title == "Informe" }!].notes = "Llevar el contrato"
    note.fixture.runtime.calendar.refresh(); note.organizer.render()
    note.undo()
    try check("⌘Z brings the block back with the note written since", note.hour == note.fixture.at(16)
        && note.fixture.service.events.first { $0.title == "Informe" }?.notes == "Llevar el contrato")

    // A colour the calendar does not take: its place goes with it.
    let colour = try UndoDay(root.appendingPathComponent("colour"))
    colour.complete(colour.practice, "t1")
    colour.fixture.service.events[0].isOwn = false; colour.fixture.runtime.calendar.refresh(); colour.organizer.render()
    colour.organizer.recolorBlock(colour.block.eventID, "9")
    colour.undo()
    try check("A colour refused leaves nothing waiting: ⌘Z goes on (\(colour.notice))", spin(timeout: 2) { !colour.done("t1") })
}

@MainActor private func undoTogetherChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    // A task's block taken to tomorrow, answered by Google with its new version: both come back, on a day not on screen.
    let day = try UndoDay(root.appendingPathComponent("tomorrow"), delay: 0.05)
    day.fixture.service.versioned = true
    let linked = day.fixture.event("Práctica 4 de Redes", day.fixture.at(20), day.fixture.at(21), url: OrganizerPlan.blockURL(taskID: day.practice))
    day.fixture.service.events.append(linked); day.fixture.runtime.calendar.refresh(); day.organizer.render()
    let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: day.fixture.at(20))!, next = OrganizerFixture.day(day.fixture.today, 1)
    func start() -> Date? { day.fixture.service.events.first { $0.eventID == linked.eventID }.flatMap { CalendarDates.parse($0.start) } }
    day.organizer.changeBlock(linked.eventID, start: tomorrow, end: tomorrow.addingTimeInterval(3600))
    spin { day.fixture.source.items["t1"]?.due?.date == next }; day.wait()
    try check("The block and its task are tomorrow", start() == tomorrow && day.fixture.source.items["t1"]?.due?.date == next)
    day.undo(); spin { day.fixture.source.items["t1"]?.due?.date != next }; spin(timeout: 0.3) { false }
    try check("⌘Z brings both back (\(day.notice))", start() == day.fixture.at(20) && day.fixture.source.items["t1"]?.due?.date == OrganizerFixture.day(day.fixture.today))

    // ⌃⌥→ twice before Google answers the first: the task goes two days with its block, and comes back a day at a time.
    let two = try UndoDay(root.appendingPathComponent("two-days"), delay: 0.2)
    let walked = two.fixture.event("Práctica 4 de Redes", two.fixture.at(20), two.fixture.at(21), url: OrganizerPlan.blockURL(taskID: two.practice))
    two.fixture.service.events.append(walked); two.fixture.runtime.calendar.refresh(); two.organizer.render()
    func evening(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: days, to: two.fixture.at(20))! }
    func place() -> Date? { two.fixture.service.events.first { $0.eventID == walked.eventID }.flatMap { CalendarDates.parse($0.start) } }
    func due() -> String? { two.fixture.source.items["t1"]?.due?.date }
    for days in 1...2 { two.organizer.changeBlock(walked.eventID, start: evening(days), end: evening(days).addingTimeInterval(3600)) }
    spin { due() == OrganizerFixture.day(two.fixture.today, 2) }
    try check("Two days in two quick presses: the block and its task are together (\(due() ?? "-"))", place() == evening(2) && due() == OrganizerFixture.day(two.fixture.today, 2))
    two.wait(); two.undo(); spin { due() == OrganizerFixture.day(two.fixture.today, 1) }
    try check("⌘Z brings both back one day (\(two.notice))", place() == evening(1) && due() == OrganizerFixture.day(two.fixture.today, 1))
    two.undo(); spin { due() == OrganizerFixture.day(two.fixture.today) }
    try check("…and the next one, the other", place() == evening(0) && due() == OrganizerFixture.day(two.fixture.today))

    // «+15 min» on the block under way: ⌘Z takes the minutes, not the change before.
    let more = try UndoDay(root.appendingPathComponent("more"))
    let running = more.fixture.event("Redes", more.fixture.at(13, 30), more.fixture.at(15))
    more.fixture.service.events.append(running); more.fixture.runtime.calendar.refresh(); more.organizer.render()
    more.organizer.startBlock(running.eventID); more.complete(more.budget, "t2")
    // Google holds what is worked on it: the plan its session keeps is what grows, with the timer.
    func end() -> Date? { more.organizer.runningBlock.flatMap { CalendarDates.parse($0.end) } }
    func left() -> Int { more.organizer.openSession.map { Int(($0.targetMs / 60000).rounded()) } ?? 0 }
    let before = left()
    more.organizer.extendRunningBlock(); more.wait()
    try check("The block under way is a quarter longer (\(before) → \(left()) min)", end() == more.fixture.at(15, 15) && left() == before + 15)
    more.undo(); spin(timeout: 0.3) { !more.done("t2") }
    try check("⌘Z takes the quarter back and leaves the task done (\(left()) min, \(more.notice))", end() == more.fixture.at(15) && left() == before && more.done("t2"))

    // A list with no room for the length it was given (Reminders): the task made goes all the same.
    let made = try UndoDay(root.appendingPathComponent("made"))
    made.fixture.source.ignoresLength = true
    let organizer = made.organizer
    Task { let (_, steps, _) = await organizer.createTask(title: "Comprar pan", due: nil, origin: .todoist, minutes: 30)
        organizer.offerUndo("Creada en Todoist.") { Task { await organizer.undoUnits(steps) } } }
    func bread() -> Bool { made.fixture.source.items.values.contains { $0.title == "Comprar pan" } }
    spin { made.notice == "Creada en Todoist." && bread() }
    made.wait(); made.undo()
    try check("Undoing a new task deletes it although its length cannot be taken back (\(made.notice))", spin { !bread() })

    // A block saved as a task in a list that refuses its length: the task is there, and it is the last thing done.
    let fence = try UndoDay(root.appendingPathComponent("fence"))
    fence.fixture.source.refusesLength = true
    fence.move(18)
    var draft = PlannerBlockDraft(title: "Pintar la valla", start: fence.fixture.at(20), end: fence.fixture.at(21), calendarID: "work", calendars: []); draft.destination = "todoist"
    fence.organizer.saveBlockAsTask(draft)
    func painted() -> Bool { fence.fixture.source.items.values.contains { $0.title == "Pintar la valla" } }
    spin { fence.notice.contains("guardado") }
    try check("A task made without its length is said to be there (\(fence.notice))", painted() && fence.notice == "«Pintar la valla» guardado en Todoist como tarea, sin su duración.")
    fence.wait(); fence.undo()
    try check("…and ⌘Z takes it away, not the block moved before", spin(timeout: 2) { !painted() } && fence.hour == fence.fixture.at(18))

    // Two in a row: the button of the first goes as the second is made, and each notice says whose it is.
    let pair = try UndoDay(root.appendingPathComponent("pair"))
    func there(_ title: String) -> Bool { pair.fixture.source.items.values.contains { $0.title == title } }
    pair.organizer.createFromColumn(title: "Comprar pan", due: nil); spin { there("Comprar pan") && pair.notice == "«Comprar pan» creada en Todoist." }
    let first = !pair.shell.view.undoButton.isHidden
    pair.organizer.createFromColumn(title: "Llamar a Marta para confirmar la reserva del sábado", due: nil)
    try check("With the second on its way there is no button that undoes the first", first && pair.shell.view.undoButton.isHidden && pair.notice.isEmpty)
    pair.shell.undoNotice(); spin { !pair.shell.view.undoButton.isHidden }
    try check("Its notice says which one, a long title cut short (\(pair.notice))", there("Comprar pan") && pair.notice == "«Llamar a Marta para confirmar la…» creada en Todoist.")
    pair.shell.undoNotice()
    try check("…and it is the one that goes", spin { !there("Llamar a Marta para confirmar la reserva del sábado") } && there("Comprar pan"))
    // The answer of the first comes when the second is already on its way: said, without its button.
    var taken: [String] = []
    let slow = pair.shell.holdUndo(), newer = pair.shell.holdUndo()
    pair.shell.offerUndo("«Primera» creada.", id: slow) { taken.append("primera") }
    let bare = pair.notice == "«Primera» creada." && pair.shell.view.undoButton.isHidden
    pair.shell.offerUndo("«Segunda» creada.", id: newer) { taken.append("segunda") }
    pair.shell.undoNotice(); pair.shell.undoLast()
    try check("An answer that comes late brings no button over the newer change, and ⌘Z keeps the order (\(taken))", bare && taken == ["segunda", "primera"])

    // Google refuses later, when the change already had its place: it leaves the order and the one before is next.
    for (name, act) in [("colour", { (day: UndoDay) in day.organizer.recolorBlock(day.block.eventID, "9") }), ("delete", { (day: UndoDay) in day.organizer.deleteBlock(day.block.eventID) })] {
        let late = try UndoDay(root.appendingPathComponent("late-" + name), delay: 0.05)
        late.fixture.service.deletesLate = true; late.fixture.service.rejectedMoves = ["Informe"]
        late.complete(late.practice, "t1"); act(late)
        spin(timeout: 0.6) { false }; late.wait()
        try check("\(name) refused later by Google: the block is as it was", late.fixture.service.events.map(\.title) == ["Informe"] && late.hour == late.fixture.at(16))
        late.undo()
        try check("\(name) refused later by Google: ⌘Z goes on to the task and makes no second block (\(late.notice))",
            spin(timeout: 2) { !late.done("t1") } && late.fixture.service.events.map(\.title) == ["Informe"] && late.fixture.service.events[0].colorID.isEmpty)
    }

    // A block pushed out of the day comes back as a new event: the step before still finds it.
    let pushed = try UndoDay(root.appendingPathComponent("pushed"))
    pushed.move(18)
    let other = pushed.fixture.event("Redes", pushed.fixture.at(15), pushed.fixture.at(16))
    pushed.fixture.service.events.append(other); pushed.fixture.runtime.calendar.refresh(); pushed.organizer.render()
    pushed.organizer.rearrange(PlannerRearrangement(block: .init(id: other.eventID, start: pushed.fixture.at(17), end: pushed.fixture.at(18)), overflow: [pushed.block.eventID]))
    spin { pushed.hour == nil && pushed.fixture.source.items.values.contains { $0.title == "Informe" } }; pushed.wait()
    try check("The block that no longer fits leaves the day", pushed.hour == nil)
    pushed.undo(); spin(timeout: 2) { pushed.hour != nil && !pushed.fixture.source.items.values.contains { $0.title == "Informe" } }
    let returned = pushed.fixture.service.events.first { $0.title == "Informe" }
    try check("⌘Z brings it back as a new event", pushed.hour == pushed.fixture.at(18) && returned?.eventID != pushed.block.eventID)
    pushed.undo()
    try check("…and the next one takes that same block to where it was (\(pushed.notice))", pushed.hour == pushed.fixture.at(16)
        && pushed.fixture.service.events.filter { $0.title == "Informe" }.count == 1)
}

/// What the bar is saying.
@MainActor func shellNotice(_ fixture: OrganizerFixture) -> String { fixture.app.shell.view.notice.stringValue }
