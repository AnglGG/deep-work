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
    try continuityChecks(root.appendingPathComponent("continuity"), check)
    try roundFourChecks(root.appendingPathComponent("round4"), check)
}

/// Round 4 of the audit: one effective state for a block's task everywhere; «Sacar del bloque» reversible against a
/// refusal and leaving the task in focus; «+15 min» refused keeps the minutes and says so.
@MainActor private func roundFourChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Round 4: the fixture starts", try fixture.start())
    let organizer = fixture.organizer, planner = organizer.screen.planner, shell = fixture.app.shell!
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }
    defer { organizer.endWarning?.cancel(); organizer.stop() }
    let ideas = fixture.taskID("t5"), call = fixture.taskID("t3")

    // 1. A block made for one task (only its url): the card's check completes it, shows it done, reopens it.
    organizer.createBlock(title: "Ideas para el blog", start: fixture.at(17), end: fixture.at(18), taskID: ideas)
    organizer.render()
    guard let single = fixture.service.events.first(where: { OrganizerPlan.taskID(url: $0.url) == ideas })?.eventID else {
        try check("Round 4: the one-task block exists", false); return
    }
    try check("Round 4: a one-task block's card lists its task, open", organizer.blockDetail(single)?.blockTasks.map(\.outcome) == [nil])
    organizer.setOutcome(block: single, task: ideas, .complete)
    try check("Round 4: its check completes it and the card shows it done",
        spin { fixture.source.items["t5"]?.completed == true && organizer.tasks.item(id: ideas)?.completed == true && organizer.blockDetail(single)?.blockTasks.first?.outcome == .complete })
    organizer.setOutcome(block: single, task: ideas, .missed)
    try check("Round 4: pressed again it reopens and the card shows it open",
        spin { fixture.source.items["t5"]?.completed == false && organizer.blockDetail(single)?.blockTasks.first?.outcome == nil })

    // 2. «Sacar del bloque» of the task in focus: it stops being the active one; the session goes on.
    setClock(fixture.at(14)); planner.onDropTask(call, fixture.at(14)); organizer.commitComposing(); organizer.render()
    guard let running = organizer.runningBlock, organizer.activeTask == call else { try check("Round 4: a block runs with its task", false); return }
    organizer.removeFromBlock(running.eventID, call)
    try check("Round 4: taking the active task out of its block leaves no task in focus, the session runs",
        organizer.activeTask == nil && organizer.openSession != nil)
    shell.undoNotice()
    try check("Round 4: «Deshacer» puts it back in the block and in focus",
        spin { OrganizerPlan.taskID(url: fixture.service.events.first { $0.eventID == running.eventID }?.url ?? "") == call } && organizer.activeTask == call)

    // 3. Refused by Google: the task stays in the block and the reason is said.
    fixture.service.fails = true
    organizer.removeFromBlock(running.eventID, call)
    fixture.service.fails = false
    organizer.render()
    try check("Round 4: a refused «Sacar del bloque» leaves the task in its block (\(shell.view.notice.stringValue))",
        spin { OrganizerPlan.taskID(url: fixture.service.events.first { $0.eventID == running.eventID }?.url ?? "") == call }
            && organizer.screen.column.context.running.contains(call) && organizer.activeTask == call)

    // 4. «+15 min» refused by Google: the timer keeps its minutes and the notch says Google did not take it.
    let target = organizer.openSession?.targetMs ?? 0
    fixture.service.fails = true
    let worked = organizer.reading.worked[running.eventID] != nil || organizer.todayReading.worked[running.eventID] != nil
    organizer.extendRunningBlock()
    let right = organizer.openSession?.targetMs ?? 0
    fixture.service.fails = false
    try check("Round 4: «+15 min» keeps its minutes at once: worked \(worked) phase \(organizer.openSession?.phase ?? "-") mode \(organizer.openSession?.mode ?? "-") right after \(right) ext \(organizer.extendedEnds.mapValues { "\($0.from)→\($0.to) \($0.pending)" })", right == target + 15 * 60_000)
    let notice = spin { shell.notchNotice?.text == "Temporizador ampliado · Google sin actualizar" }
    try check("Round 4: «+15 min» refused keeps the minutes and says so in the notch (\(shell.notchNotice?.text ?? "nil"), target \(target) → \(organizer.openSession?.targetMs ?? 0), notice \(notice))",
        organizer.openSession?.targetMs == target + 15 * 60_000
            && spin { shell.notchNotice?.text == "Temporizador ampliado · Google sin actualizar" })
    organizer.render()
    try check("Round 4: …and the old end does not take the minutes back on the next render", organizer.openSession?.targetMs == target + 15 * 60_000)

    // Round 5. A second «+15 min» after the refusal counts from the end asked for: 30 minutes in all, in the timer and
    // in what is asked of Google.
    fixture.service.fails = true
    organizer.extendRunningBlock()
    fixture.service.fails = false
    let asked = organizer.extendedEnds[running.eventID].flatMap { CalendarDates.parse($0.to) }
    let from = organizer.extendedEnds[running.eventID].flatMap { CalendarDates.parse($0.from) }
    try check("Round 5: two «+15 min» add 30 minutes even when Google refused the first (asked \(asked.map { "\($0)" } ?? "nil"))",
        organizer.openSession?.targetMs == target + 30 * 60_000 && asked != nil && from != nil && asked!.timeIntervalSince(from!) == 30 * 60)

    // Round 5. A refused «Sacar del bloque» puts back only that task: one added meanwhile stays.
    organizer.state.blockTasks[running.eventID] = [BlockTask(taskID: call, minutes: 0), BlockTask(taskID: ideas, minutes: 0)]
    organizer.saveState(); organizer.render()
    fixture.service.writeDelay = 0.3
    fixture.service.fails = true
    organizer.removeFromBlock(running.eventID, call)
    let budget = fixture.taskID("t2")
    organizer.state.blockTasks[running.eventID]?.append(BlockTask(taskID: budget, minutes: 0))
    let back = spin { organizer.state.blockTasks[running.eventID]?.contains { $0.taskID == call } == true }
    fixture.service.fails = false; fixture.service.writeDelay = 0
    try check("Round 5: a late refusal of «Sacar del bloque» puts the task back at its place and keeps the one added meanwhile (\(organizer.state.blockTasks[running.eventID]?.map(\.taskID) ?? []))",
        back && organizer.state.blockTasks[running.eventID]?.map(\.taskID) == [call, ideas, budget])

    // Round 5. The notch's row hears the write's own reason when its origin refuses.
    fixture.source.rejected.insert("t2")
    var heard: String?? = nil
    organizer.complete(budget, settled: { refusal, _ in heard = .some(refusal) })
    _ = spin { heard != nil }
    fixture.source.rejected.remove("t2")
    try check("Round 5: a refused completion reports its reason to the surface that asked (\(String(describing: heard)))",
        (heard ?? nil)?.isEmpty == false)
    try check("Round 6: the reason is a short sentence with the origin (\(String(describing: heard)))",
        (heard ?? nil) == "Todoist no da permiso: revisa la conexión en Ajustes")
    try check("Round 6: the engine's causes read as sentences",
        DesktopOrganizer.readable("deleted", source: "Notion") == "Ya no existe en Notion"
            && DesktopOrganizer.readable("ignored by origin", source: "Todoist") == "Todoist no guardó el cambio: ábrela allí"
            && DesktopOrganizer.readable("503 unavailable", source: "Todoist") == "Todoist falló: prueba en un momento"
            && DesktopOrganizer.readable("400 Deep Work id is not a property that exists.", source: "Notion Tienda") == "Falta la columna «Deep Work id» en Notion Tienda"
            && DesktopOrganizer.readable("400 2026 Objetivo is not a property that exists.", source: "Notion Tienda") == "Falta la columna «2026 Objetivo» en Notion Tienda"
            && DesktopOrganizer.readable("400 Área is expected to be relation.", source: "Notion Tienda") == "La columna «Área» de Notion Tienda tiene otro tipo"
            && DesktopOrganizer.readable("0 no date property", source: "Notion") == "Notion no tiene columna de fecha")

    // Round 6. «Añadir a un bloque» to the block under way only assigns: the timer and the task in focus stay.
    let focusBefore = organizer.activeTask, phaseBefore = organizer.openSession?.phase
    let extra = fixture.taskID("t4")
    organizer.addToBlock(extra, running.eventID)
    try check("Round 6: «Añadir a un bloque» on the running block adds the task without switching focus or the timer",
        organizer.state.blockTasks[running.eventID]?.contains { $0.taskID == extra } == true
            && organizer.activeTask == focusBefore && organizer.openSession?.phase == phaseBefore)
    // …and its «Deshacer» takes out only that task.
    organizer.state.blockTasks[running.eventID]?.append(BlockTask(taskID: fixture.taskID("t1"), minutes: 0))
    shell.undoNotice()
    try check("Round 6: «Deshacer» of an addition takes out only the task it added",
        organizer.state.blockTasks[running.eventID].map { list in
            !list.contains { $0.taskID == extra } && list.contains { $0.taskID == fixture.taskID("t1") } } == true)

    // Round 6. A block's name is its own everywhere: the options of «Añadir a un bloque» use the event's title.
    organizer.render()
    let label = organizer.screen.column.context.blocks.first { $0.id == single }?.label ?? ""
    try check("Round 6: «Añadir a un bloque» names the block by its own title (\(label))", label.hasSuffix("· Ideas para el blog"))

    // Round 6. Done in a block, reopened in its origin: the block stops counting it done (every surface shows it open).
    organizer.state.blockTasks[single] = [BlockTask(taskID: ideas, minutes: 0, outcome: PlannerBlockTask.Outcome.complete.rawValue)]
    fixture.source.items["t5"]?.completed = false
    Task { await organizer.refresh() }; _ = spin { organizer.refreshing }; _ = spin { !organizer.refreshing }
    _ = spin { organizer.tasks.item(id: ideas)?.completed == false }
    organizer.followFinished()
    try check("Round 6: a task reopened in its origin loses the block's «hecha» mark",
        organizer.state.blockTasks[single]?.first?.outcome == nil)

    // Round 7. The card of the block under way keeps «+ Añadir tarea» and its list editable, whatever Google holds.
    try check("Round 7: the running block's list stays editable in its card",
        organizer.blockDetail(running.eventID)?.listEditable == true)
    // Round 7. A block finished early is no longer offered to plan into.
    organizer.finishBlock(running.eventID)
    organizer.render()
    try check("Round 7: a block finished early leaves «Añadir a un bloque»",
        !organizer.screen.column.context.blocks.contains { $0.id == running.eventID })
    try check("Round 7: …and the picker does not count its tasks as planned elsewhere",
        organizer.plannedElsewhere(except: single)[call] == nil)

    // Round 8. Finished early, its leftover time is free: not «in progress», a task dropped on it makes its own block.
    let finishedEvent = fixture.service.events.first { $0.eventID == running.eventID }!
    try check("Round 8: a block finished early is no longer in progress", !organizer.inProgress(finishedEvent))
    let blocksBefore = fixture.service.events.count, loose = fixture.taskID("t4")
    let hadIt = organizer.state.blockTasks[running.eventID]?.contains { $0.taskID == loose } == true
    organizer.dropTask(loose, inBlock: running.eventID)
    organizer.commitComposing()
    try check("Round 8: a task dropped on a block finished early makes a block of its own in the freed time",
        !hadIt && spin { fixture.service.events.count == blocksBefore + 1 }
            && organizer.state.blockTasks[running.eventID]?.contains { $0.taskID == loose } != true)

    // Round 9. A block finished early is busy only up to what was worked; a drop's block stops where the next begins.
    organizer.render()
    if let item = planner.state.items.first(where: { $0.id == running.eventID }), item.finished {
        let worked = item.session.map { max(item.start, $0.end) } ?? item.start
        try check("Round 9: a block finished early is busy only up to its worked end (nothing worked: none of it)",
            DesktopOrganizer.busyEnd(item) == min(item.end, worked) && DesktopOrganizer.busyEnd(item) < item.end)
    } else { try check("Round 9: the finished block is drawn finished", false) }
    let next = fixture.at(20), probe = fixture.at(19, 30)
    _ = try fixture.runtime.calendar.create(title: "Siguiente", start: CalendarDates.text(next), end: CalendarDates.text(fixture.at(21)), kind: "deep", url: "")
    organizer.render()
    let preview = organizer.newBlockPreview(at: probe)
    try check("Round 9: a drop at 19:30 before a block at 20:00 makes a block until 20:00, no «Se solapa» (\(preview.action))",
        preview.end == next && !preview.action.contains("Se solapa"))

    // Round 10. ⌘N's slot never collides with what is on the day and may be shorter than an hour to use a short gap.
    organizer.render()
    let slot = organizer.nextFreeSlot(on: fixture.at(14), durationMinutes: 60)
    let clash = planner.state.items.filter { $0.kind != .session && $0.start < slot.end && $0.occupiedEnd > slot.start }.map(\.title)
    try check("Round 10: ⌘N proposes free time only (\(slot), clashes \(clash))",
        clash.isEmpty && slot.duration >= 15 * 60 && slot.duration <= 60 * 60)
    // Round 11. A capture that names its length («90 min») gets all of it, in free time.
    let long = organizer.nextFreeSlot(on: fixture.at(14), durationMinutes: 90)
    let longClash = planner.state.items.filter { $0.kind != .session && $0.start < long.end && $0.occupiedEnd > long.start }.map(\.title)
    try check("Round 11: a capture asking 90 minutes gets 90 free minutes (\(long), clashes \(longClash))",
        long.duration == 90 * 60 && longClash.isEmpty)
    // Round 12. A block started part-way ends its countdown exactly at its end (14:31:30 → 15:00:00, not 15:00:30).
    let late = try fixture.runtime.calendar.create(title: "Con segundos", start: CalendarDates.text(fixture.at(21)), end: CalendarDates.text(fixture.at(22)),
                                                   kind: "deep", url: "")
    if organizer.openSession != nil { _ = organizer.finishOpen() }
    setClock(fixture.at(21, 31).addingTimeInterval(30))
    organizer.render()
    organizer.startBlock(late.eventID)
    if let open = organizer.openSession {
        let endsAt = fixture.clock.now / 1000 + organizer.secondsLeft(open)
        try check("Round 12: started at 21:31:30, the countdown ends at 22:00:00 (\(Date(timeIntervalSince1970: endsAt)))",
            abs(endsAt - fixture.at(22).timeIntervalSince1970) < 1.5)
        _ = organizer.finishOpen()
    } else { try check("Round 12: the part-way block starts", false) }
    setClock(fixture.at(14))
    // Round 11. A drop the grid rounded up to the next minute (right after a block ended) still starts now.
    let soon = Date(timeIntervalSince1970: fixture.clock.now / 1000 + 30)
    try check("Round 11: a drop half a minute ahead is still «ahora»", organizer.currentSlot(soon)
        && !organizer.currentSlot(soon.addingTimeInterval(14 * 60)))
    // Round 10. «Proyecto · Origen» with a configured project; origin first, then its list, without one (as the bandeja).
    if let item = organizer.tasks.item(id: call) {
        let plain = OrganizerText.place(item, project: nil)
        try check("Round 10: without a configured project a task reads «Origen · Lista», as the bandeja (\(plain))",
            plain.hasPrefix(OrganizerText.source(item)))
    }
}

/// What the audit asked to hold whatever happens: the block in progress whatever day is on screen; completing and
/// «Deshacer» keep the task and its block in step; the block card's one check; «Añadir a un bloque ▸» from a row.
@MainActor private func continuityChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    try check("Continuity: the fixture starts", try fixture.start())
    let organizer = fixture.organizer, planner = organizer.screen.planner, shell = fixture.app.shell!
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }
    let practice = fixture.taskID("t1"), call = fixture.taskID("t3"), budget = fixture.taskID("t2")
    let surface = SystemNotchSurface(preferences: NotchPreferencesStub(), screen: { nil }, present: { _ in },
                                     watchesScreenCapture: false) { _ in }
    let notch = OrganizerNotch(notch: surface, organizer: organizer, now: { Date(timeIntervalSince1970: fixture.clock.now / 1000) })
    defer { notch.stop(); organizer.endWarning?.cancel(); organizer.stop() }
    setClock(fixture.at(14))
    planner.onDropTask(practice, fixture.at(14)); organizer.commitComposing()
    guard let block = organizer.runningBlock else { try check("Continuity: a block runs", false); return }
    planner.onDropTaskInBlock(call, block.eventID)
    organizer.render()

    // 1. Looking at tomorrow keeps the block in progress, its «En curso» and the notch's checklist.
    organizer.anchor = organizer.calendar.date(byAdding: .day, value: 1, to: fixture.at(14))!; organizer.render()
    try check("Continuity: with tomorrow on screen the running block is still known",
        organizer.runningBlock?.eventID == block.eventID && organizer.screen.column.context.running == [practice, call])
    try check("Continuity: …and the notch keeps its checklist (\(surface.view.feed.blockTasks.map(\.title)))",
        surface.view.feed.blockTasks.map(\.id) == [practice, call])
    organizer.anchor = fixture.at(14); organizer.render()

    // Round 8. «Terminar» in the notch is the organizer's own finish: same «Deshacer», answered in the notch.
    surface.finishOverride?()
    try check("Round 8: the notch's «Terminar» finishes the block and says «Bloque terminado · Deshacer» in the notch",
        organizer.openSession == nil && surface.view.state.notice == "Bloque terminado" && surface.view.state.noticeFold == "Deshacer")
    surface.view.foldNotice()
    try check("Round 8: …its «Deshacer» brings the block's session back", organizer.openSession.flatMap(organizer.sessionBlock) == block.eventID)
    organizer.render()

    // 2. Completing from the bandeja marks it done in its block; «Deshacer» brings both back.
    organizer.complete(call)
    try check("Continuity: completing marks the task done in its origin and in its block",
        spin { fixture.source.items["t3"]?.completed == true } && organizer.state.blockTasks[block.eventID]?.first { $0.taskID == call }?.outcome == "complete")
    _ = spin { shell.view.undoButton.title == "Deshacer" && !shell.view.undoButton.isHidden }
    shell.undoNotice()
    // Local state follows the origin: it goes back once the undo itself got there.
    try check("Continuity: «Deshacer» reopens it in its origin and the block no longer counts it done",
        spin { fixture.source.items["t3"]?.completed == false && organizer.state.blockTasks[block.eventID]?.first { $0.taskID == call }?.outcome == nil
            && organizer.state.tasksDone[call] == nil })

    // 3. The block card's check: done, then pressed again, open.
    organizer.setOutcome(block: block.eventID, task: call, .complete)
    try check("Continuity: the card's check completes the task", spin { fixture.source.items["t3"]?.completed == true && organizer.tasks.item(id: call)?.completed == true })
    organizer.setOutcome(block: block.eventID, task: call, .missed)
    try check("Continuity: pressed again it reopens it and the block forgets the outcome",
        spin { fixture.source.items["t3"]?.completed == false } && organizer.state.blockTasks[block.eventID]?.first { $0.taskID == call }?.outcome == nil)

    // 4. «Añadir a un bloque ▸»: a block of tomorrow, not on screen, offered by its day and hour; choosing it joins it.
    // Calendar days, not 86 400 s: the fixture's Saturday is the eve of the October clock change.
    func tomorrow(_ hour: Int) -> Date { organizer.calendar.date(byAdding: .day, value: 1, to: fixture.at(hour))! }
    organizer.createBlock(title: "Revisión", start: tomorrow(10), end: tomorrow(11), taskID: nil)
    organizer.anchor = tomorrow(10); organizer.render()
    organizer.anchor = fixture.at(14); organizer.render()
    guard let later = fixture.service.events.first(where: { $0.title == "Revisión" })?.eventID else { try check("Continuity: tomorrow's block exists", false); return }
    let options = organizer.screen.column.context.blocks
    try check("Continuity: a row offers the blocks not ended yet by day and hour (\(options.map(\.label)))",
        options.contains { $0.id == later && $0.label == "Mañana 10:00 · Revisión" } && !options.contains { $0.id == block.eventID && $0.label.hasPrefix("Mañana") })
    organizer.screen.column.onAddToBlock?(budget, later)
    organizer.render()
    try check("Continuity: choosing it puts the task in that block while keeping it in the bandeja",
        organizer.state.blockTasks[later]?.contains { $0.taskID == budget } == true && organizer.screen.column.context.planned.contains(budget)
            && listed(organizer).contains(budget))

    // 5. Deleting that block gives its task back at once; «Deshacer» puts it in the block again.
    organizer.anchor = tomorrow(10); organizer.render()
    organizer.deleteBlock(later)
    organizer.anchor = fixture.at(14); organizer.render()
    try check("Continuity: deleting a later block gives its tasks back to the bandeja at once",
        organizer.state.blockTasks[later] == nil && !organizer.screen.column.context.planned.contains(budget) && listed(organizer).contains(budget))
    // The toast leaves with the day change; ⌘Z keeps the same undo.
    var undoError = ""
    do { try shell.undoAction?() } catch { undoError = String(describing: error) }
    organizer.anchor = tomorrow(10); organizer.render(); organizer.anchor = fixture.at(14); organizer.render()
    let again = fixture.service.events.first { $0.title == "Revisión" }?.eventID ?? ""
    try check("Continuity: «Deshacer» brings the block back with its task in it (still in the bandeja) (\(undoError))",
        organizer.state.blockTasks[again]?.contains { $0.taskID == budget } == true && organizer.screen.column.context.planned.contains(budget)
            && listed(organizer).contains(budget))

    // 6. Reopening from the row's checkbox is the same operation: the block forgets it was done.
    organizer.complete(call, inBlock: block.eventID)
    _ = spin { fixture.source.items["t3"]?.completed == true && organizer.tasks.item(id: call)?.completed == true }
    organizer.edit(call, [.uncomplete])
    let reopened = spin { fixture.source.items["t3"]?.completed == false }
    let mark = organizer.state.blockTasks[block.eventID]?.first { $0.taskID == call }?.outcome ?? "nil"
    try check("Continuity: reopening from the row clears the block's «hecha» (reopened \(reopened), mark \(mark))",
        reopened && mark == "nil")

    // While the origin has not answered the reopening, the task is open here: pressing it again completes it.
    organizer.complete(call); _ = spin { organizer.tasks.item(id: call)?.completed == true }
    fixture.source.silent = ["t3"]
    organizer.edit(call, [.uncomplete])
    try check("Continuity: a task reopened is open at once, with the origin still to answer",
        spin { organizer.tasks.item(id: call)?.completed == false } && fixture.source.items["t3"]?.completed == true)
    // Pressed as he would, once the notch shows it open: on one still drawn done, the press means opening it, and it is already open.
    try check("Continuity: …and the notch draws it open too, with the origin still silent",
        spin { !surface.view.feed.blockTasks.contains { $0.id == call && $0.done } } && fixture.source.items["t3"]?.completed == true)
    surface.view.events.complete(call); fixture.source.silent = []
    try check("Continuity: pressed again before the answer it ends done, and the notch says so (\(surface.view.feed.undo?.text ?? "no notice"))",
        spin { surface.view.feed.undo?.text == "hecha" } && fixture.source.items["t3"]?.completed == true && organizer.tasks.item(id: call)?.completed == true)
    surface.view.events.undo()
    _ = spin { fixture.source.items["t3"]?.completed == false && organizer.tasks.item(id: call)?.completed == false }

    // 7. A drop keeps the hour chosen: at 14:02, 14:45 is a block at 14:45, not «ahora».
    try fixture.runtime.commands.finish(); organizer.sessionChanged()
    setClock(fixture.at(14, 2)); organizer.render()
    try check("Continuity: only the quarter holding this minute counts as «ahora»",
        organizer.currentSlot(fixture.at(14)) && !organizer.currentSlot(fixture.at(14, 45)) && !organizer.currentSlot(fixture.at(14, 15)))

    // 8. Completing from the notch offers the window's own «Deshacer» there too: used once, from either place.
    setClock(fixture.at(14)); planner.onDropTask(practice, fixture.at(14)); organizer.commitComposing(); organizer.render()
    guard let running = organizer.runningBlock else { try check("Continuity: a second block runs", false); return }
    planner.onDropTaskInBlock(call, running.eventID); organizer.render()
    let before = organizer.tasks.item(id: call)?.completed, marked = surface.view.feed.blockTasks.first { $0.id == call }?.done
    surface.view.events.complete(call)
    _ = spin { surface.view.feed.undo?.text == "hecha" }
    // Were it ever to fail: what the press found, and where it stopped.
    let press = "done before \(before as Any), marked \(marked as Any); after: \(surface.view.feed.undo?.text ?? "no notice"), origin \(fixture.source.items["t3"]?.completed as Any), \(organizer.tasks.units.suffix(3).map { "\($0.writes.map(\.change)) \($0.status)" })"
    try check("Continuity: the notch says «… · hecha» with its «Deshacer» (\(press))", surface.view.feed.undo == ShellNotchUndoNotice(text: "hecha", detail: "Llamar al gestor"))
    surface.view.events.undo()
    try check("Continuity: the notch's «Deshacer» reopens the task, its block mark and the notch agree",
        spin { fixture.source.items["t3"]?.completed == false && organizer.state.blockTasks[running.eventID]?.first { $0.taskID == call }?.outcome == nil }
            && surface.view.feed.undo == nil)
    let unitsBefore = organizer.tasks.units.count
    shell.undoNotice()
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    try check("Continuity: the window's copy of that «Deshacer» does nothing a second time", organizer.tasks.units.count == unitsBefore
        && fixture.source.items["t3"]?.completed == false)

    // 9. «+15 min» answers in the notch, not in the window's toast.
    organizer.extendRunningBlock()
    try check("Continuity: «+15 min» says the new end in the notch (\(shell.notchNotice?.text ?? "nil"))",
        shell.notchNotice?.text.hasPrefix("Hasta las 15:15") == true)

    // 10. A block renamed away from its task shows that task as a row; the card has one list with it.
    try fixture.runtime.commands.finish(); organizer.sessionChanged()
    let ideas = fixture.taskID("t5")
    organizer.createBlock(title: "Ideas para el blog", start: fixture.at(17), end: fixture.at(18), taskID: ideas)
    organizer.render()
    guard var renamed = fixture.service.events.first(where: { OrganizerPlan.taskID(url: $0.url) == ideas && $0.title == "Ideas para el blog" }) else {
        try check("Continuity: the ideas block exists", false); return
    }
    try check("Continuity: a block titled as its task has no row repeating it",
        organizer.screen.planner.state.items.first { $0.id == renamed.eventID }?.parts.isEmpty == true)
    renamed.title = "Finanzas"; fixture.service.events.removeAll { $0.eventID == renamed.eventID }; fixture.service.events.append(renamed)
    organizer.render()
    try check("Continuity: renamed, the block shows its task as a row, and the card lists it once in its one list",
        organizer.screen.planner.state.items.first { $0.id == renamed.eventID }?.parts.map(\.id) == [ideas]
            && organizer.blockDetail(renamed.eventID).map { $0.blockTasks.map(\.id) == [ideas] && $0.task == nil } == true)

    // 10b. «Sacar del bloque»: the task the renamed block was made for goes back to the bandeja and loses the link;
    // «Deshacer» puts it back.
    organizer.removeFromBlock(renamed.eventID, ideas)
    organizer.render()
    let afterURL = fixture.service.events.first { $0.eventID == renamed.eventID }?.url ?? "nil"
    try check("Continuity: «Sacar del bloque» sends the task back to the bandeja and unlinks the block (url \(afterURL), listed \(listed(organizer).contains(ideas)), planned \(organizer.screen.column.context.planned.contains(ideas)), list \(organizer.state.blockTasks[renamed.eventID]?.map(\.taskID) ?? []))",
        listed(organizer).contains(ideas) && OrganizerPlan.taskID(url: fixture.service.events.first { $0.eventID == renamed.eventID }?.url ?? "") == nil)
    shell.undoNotice(); organizer.render()
    try check("Continuity: «Deshacer» links it again while keeping it in the bandeja",
        spin { OrganizerPlan.taskID(url: fixture.service.events.first { $0.eventID == renamed.eventID }?.url ?? "") == ideas }
            && listed(organizer).contains(ideas))

    // 11. «Las tareas nuevas van a»: a choice among the destinations, kept.
    organizer.services.destinations = [OrganizerDestination(origin: .todoist, label: "Todoist"), DesktopOrganizer.remindersDestination]
    organizer.chooseDestination("reminders")
    try check("Continuity: choosing Recordatorios makes it where new tasks go, and it is kept",
        organizer.services.createIn?.origin == .reminders && organizer.state.captureDestination == "reminders")
    organizer.remindersAnswered(false)
    try check("Continuity: Reminders refused, new tasks go to the next destination", organizer.services.createIn?.origin == .todoist)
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
    try check("Simple: dropped in a later block, the task stays in the bandeja while also planned in the calendar",
        organizer.state.blockTasks[block]?.map(\.taskID) == [call] && organizer.screen.column.context.planned.contains(call)
            && listed(organizer).contains(call))
    try snapshot(fixture.app.shell.view, root.appendingPathComponent("planned-block.png"))
    setClock(fixture.at(16, 30)); organizer.render()
    try check("Simple: while its block runs its hours the task stays in the bandeja", listed(organizer).contains(call))
    setClock(fixture.at(17, 1)); organizer.render()
    try check("Simple: once the block has ended with the task undone, it is no longer planned and stays in the bandeja",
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
    planner.onDropTask(practice, fixture.at(14)); organizer.commitComposing()
    guard let block = organizer.runningBlock, organizer.openSession != nil else { try check("Simple: a block runs", false); return }
    try check("Simple: dropping on the hour now starts a one-hour block at once",
        CalendarDates.parse(block.start) == fixture.at(14) && CalendarDates.parse(block.end) == fixture.at(15) && organizer.activeTask == practice)
    planner.onDropTaskInBlock(call, block.eventID)
    let next = fixture.event("Escribir memoria", fixture.at(16), fixture.at(17))
    fixture.service.events.append(next)
    setClock(fixture.at(14, 10)); organizer.render()
    let sections = organizer.screen.column.listing.sections
    try check("Simple: the running block's tasks lead the bandeja under «En curso», once each (\(sections.map { $0.title ?? "" }))",
        sections.first?.title == "En curso · bloque de 14:00 a 15:00" && sections.first?.items.map(\.id) == [practice, call]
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
    try check("Simple: «+15 min» on the notice adds a quarter of an hour to the session and the notch says the new end",
        organizer.openSession?.targetMs == target + 15 * 60_000 && shell.notchNotice?.text.hasPrefix("Hasta las ") == true)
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
        try check("Simple: «+15 min» from overtime replaces «Tiempo cumplido» by the new end and allows it to show again later",
            shell.notchNotice?.text.hasPrefix("Hasta las ") == true && organizer.endNoticeShown == nil)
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
    planner.onDropTask(demo, fixture.at(17)); organizer.commitComposing()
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

    // Astra review regression checks (Mac P1s #5, #6, #7 + refusal retry P1 #4 & P2).
    // P1 #5: ⌘E transfers composed draft to editor and keeps editor.json on disk immediately.
    organizer.startComposing(start: fixture.at(16), end: fixture.at(17), tasks: [demo])
    organizer.setComposeTitle("Borrador importante")
    organizer.openComposeInEditor()
    let draftFile = organizer.services.directory.appendingPathComponent("editor.json")
    try check("Astra P1 #5: ⌘E from composing persists the draft on disk before releasing composition",
        organizer.composing == nil && organizer.screen.blockEditor != nil
        && FileManager.default.fileExists(atPath: draftFile.path))
    organizer.closeEditor()

    // P1 #6: failed calendar write on commitComposing keeps the composition intact.
    organizer.startComposing(start: fixture.at(16), end: fixture.at(17), tasks: [demo])
    organizer.setComposeTitle("No se pierde")
    service.createsShown = false; service.fails = true
    organizer.commitComposing()
    service.fails = false; service.createsShown = true
    try check("Astra P1 #6: a failed calendar write keeps composition intact instead of dropping it",
        organizer.composing?.title == "No se pierde" && organizer.composing?.tasks == [demo])

    // P1 #7: «Apuntar trabajo aquí…» (beginDraft) cancels active composing AND offers recovery even with 1 task + title.
    planner.grid.beginDraft(fixture.at(12), fixture.at(12, 30), noting: true)
    try check("Astra P1 #7: beginDraft and composing are mutually exclusive and offer recovery for any typed draft",
        organizer.composing == nil && planner.grid.composing == nil && planner.grid.draft != nil
        && fixture.app.shell?.notice == "Bloque descartado.")
    planner.grid.endDraft()

    // P1 #4 & P2: refusal retry never duplicates a create that already has originID, and remembers priority/minutes.
    var confirmedThenDeleted = TaskWrite(.create(title: "Ya creada", due: nil, origin: .todoist, parent: nil))
    confirmedThenDeleted.originID = "remote-123"; confirmedThenDeleted.state = .failed("deleted")
    let dupUnit = TaskWriteUnit(title: "Ya creada", writes: [confirmedThenDeleted])
    organizer.tasks.rememberRetry("r-meta", priority: 1, minutes: 45)
    let savedMeta = organizer.tasks.retryMeta(for: "r-meta")
    organizer.tasks.heard("r-meta")
    let clearedMeta = organizer.tasks.retryMeta(for: "r-meta")
    try check("Astra P1 #4 & P2: refusal retry metadata persists and clears on heard, and originID-bearing create is never re-POSTed",
        savedMeta?.priority == 1 && savedMeta?.minutes == 45 && clearedMeta == nil
        && DesktopOrganizer.creation(dupUnit) == nil
        && !OrganizerTasks.isMissingDeepWorkIDCreate(dupUnit))
}
