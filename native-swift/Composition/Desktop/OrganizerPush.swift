import AppKit
import CalendarDomain
import Sessions
import TasksDomain
import RoutinesDomain
import PlannerUI

/// Moving or stretching a block pushes the ones after it (`DayPush`, seen live on the planner): every own block that
/// changed is written to Google by the usual path, the ones out of the day go back to the list, and one «Deshacer» takes
/// all of it back. A block Google refuses stays where Google has it, marked, and the notice says so.
extension DesktopOrganizer {
    /// One block of the change as it was and as it was asked for.
    private struct Step { let event: CalendarEvent, start: Date, end: Date }

    func connectPush() {
        let planner = screen.planner
        planner.onRearrange = { [weak self] in self?.rearrange($0) }
        planner.onReadjust = { [weak self] id in
            guard let self, let plan = screen.planner.state.pushed(id) else { self?.shell?.notify("No cabe en lo que queda de día."); return }
            rearrange(plan, notice: "Día reajustado.")
        }
    }

    /// The block as the calendar has it now, also of a day not on screen (the running one, while another day is looked at).
    private func known(_ id: String) -> CalendarEvent? { event(id) ?? knownEvents.first { $0.eventID == id } }

    /// `notice`: what the «Deshacer» says; `also` undoes what the caller changed besides the blocks (the timer).
    func rearrange(_ plan: PlannerRearrangement, notice: String = "Bloque movido.", also: (() -> Void)? = nil) {
        guard let event = known(plan.block.id) else { render(); return }
        let same = Self.same(event.start, CalendarDates.text(plan.block.start)) && Self.same(event.end, CalendarDates.text(plan.block.end))
        if !same, runningBlock?.eventID == event.eventID { stillHere() }
        // A series asks how much of it moves: only «Solo este» also pushes the day (a series has no «Deshacer»).
        guard !same, event.recurrent else { apply(plan, moving: !same, notice: notice, also: also); return }
        withScope(event, verb: "Mover", cancelled: { [weak self] in self?.render() }) { [weak self] scope in
            if scope == .this { self?.apply(plan, moving: true, notice: notice, also: also) }
            else { self?.writeMove(plan.block.id, start: plan.block.start, end: plan.block.end, scope: scope) }
        }
    }

    private func apply(_ plan: PlannerRearrangement, moving: Bool, notice: String, also: (() -> Void)?) {
        let leaving = plan.overflow.compactMap(known)
        // Nothing leaves the day for a list that cannot take it.
        guard leaving.allSatisfy({ !tasksOf($0).isEmpty }) || services.createIn != nil else {
            render(); also?(); shell?.notify("No cabe en el día. Conecta una lista para poder sacar bloques de él."); return
        }
        let steps = ((moving ? [plan.block] : []) + plan.pushed).compactMap { move in known(move.id).map { Step(event: $0, start: move.start, end: move.end) } }
        let place = shell?.holdUndo()
        var replans: [String: () -> Void] = [:], refused: [String: String] = [:], waiting = steps.count, done = false, undone = false
        var returned: (() -> Void)?, followed: (() -> Void)?
        let token = UUID()
        // From the moment it is written, also before Google answers (there may be no network).
        let back: () throws -> Void = { [weak self] in
            guard let self else { return }
            let kept = steps.filter { refused[$0.event.eventID] == nil }
            // A block that is no longer where it was left stays there, and it is said; if none is, nothing is touched.
            let gone = kept.filter { self.reading.worked[$0.event.eventID] == nil && self.untouched($0) == nil }
            guard gone.count < kept.count || kept.isEmpty else { throw CalendarFailure.conflict("El bloque ha cambiado después.") }
            undone = true
            for step in kept { putBack(step); replans[step.event.eventID]?() }
            returned?(); followed?(); also?(); render()
            if let first = gone.first { shell?.notify(gone.count == 1 ? "«\(first.event.title)» se queda donde está: ha cambiado después." : "\(gone.count) bloques se quedan donde están: han cambiado después.") }
        }
        // Runs once every block has its answer: from here on what is on screen is what Google has.
        let settled = { [weak self] in
            guard let self, waiting == 0, !done else { return }
            done = true
            // Taken back while Google answered: nobody leaves the day.
            if undone { render(); return }
            let kept = steps.filter { refused[$0.event.eventID] == nil }
            // With nothing moved there is no reason to take anything out of the day.
            let left = refused.count < steps.count || steps.isEmpty ? leaving : []
            returned = leaveDay(left)
            followed = kept.first { $0.event.eventID == plan.block.id }.flatMap { self.followDay($0.event, start: $0.start) }
            if !refused.isEmpty, kept.isEmpty { also?() }
            render()
            let aside = kept.filter { $0.event.eventID != plan.block.id }
            let said = [refused.isEmpty ? notice : Self.refusal(steps.map(\.event), refused), refused.isEmpty ? stepped(aside) : nil, Self.returned(left)].compactMap { $0 }.joined(separator: " ")
            guard !kept.isEmpty || !left.isEmpty else { shell?.dropUndo(place); shell?.notify(said); return }
            offerUndo(said, place: place, action: back)
        }
        coalescingRenders {
            for step in steps {
                let id = step.event.eventID
                var fields = step.event; fields.start = CalendarDates.text(step.start); fields.end = CalendarDates.text(step.end)
                // Google holds what was worked: only the plan its session keeps moves.
                if reading.worked[id] != nil { replans[id] = replanSessions(from: step.event, to: fields); waiting -= 1; continue }
                let answered: (Error?) -> Void = { [weak self] error in
                    guard let self else { return }
                    waiting -= 1
                    // A later gesture on the same block owns it now.
                    if blockWrites[id]?.token == token { settleWrite(id, token: token, error: error) }
                    if let error {
                        refused[id] = error.localizedDescription
                        replans[id]?(); replans[id] = nil
                        if !step.event.recurrent { retryMoves[id] = (step.event, step.start, step.end) }
                    }
                    settled()
                }
                do {
                    let queued = try runtime.calendar.updateInBackground(step.event, to: fields, done: answered)
                    retryMoves[id] = nil
                    if queued { blockWrites[id] = (token, .pending) } else { try runtime.calendar.update(step.event, to: fields); blockWrites[id] = nil; waiting -= 1 }
                    replans[id] = replanSessions(from: step.event, to: fields)
                } catch {
                    refused[id] = error.localizedDescription; blockWrites[id] = (token, .failed); waiting -= 1
                    if !step.event.recurrent { retryMoves[id] = (step.event, step.start, step.end) }
                }
            }
            render()
        }
        if waiting > 0 { shell?.fillUndo(place, notice, action: back) }
        settled()
    }

    /// Back to its hours, over whatever version Google has now; a block moved again since then keeps its new place.
    private func untouched(_ step: Step) -> CalendarEvent? {
        guard let current = known(runtime.calendar.currentID(step.event.eventID)), reading.worked[current.eventID] == nil,
              Self.same(current.start, CalendarDates.text(step.start)), Self.same(current.end, CalendarDates.text(step.end)) else { return nil }
        return current
    }
    private func putBack(_ step: Step) {
        guard let current = untouched(step) else { return }
        var fields = current; fields.start = step.event.start; fields.end = step.event.end
        let failed: () -> Void = { [weak self] in
            self?.shell?.forgetUndo(); self?.shell?.notify("«\(step.event.title)» no volvió a su hora: se ve como lo tiene Google."); self?.render()
        }
        do {
            let queued = try runtime.calendar.updateInBackground(current, to: fields) { [weak self] error in if error != nil { failed() } else { self?.render() } }
            if !queued { try runtime.calendar.update(current, to: fields) }
        } catch { failed() }
    }

    // MARK: what no longer fits

    private func tasksOf(_ event: CalendarEvent) -> [TaskItem] { checklist(event).compactMap { tasks.item(id: $0) }.filter { !$0.completed } }

    /// Blocks pushed out of the day: gone from the calendar, their tasks back in the list for that day (a block without
    /// one becomes a task). Returns the way back.
    private func leaveDay(_ events: [CalendarEvent]) -> (() -> Void)? {
        guard !events.isEmpty else { return nil }
        var undos: [() -> Void] = []
        for event in events {
            let id = event.eventID, day = CalendarDates.parse(event.start).map { RoutineDays.key($0, calendar) } ?? RoutineDays.key(now(), calendar)
            let kind = runtime.calendar.workKind(event), open = tasksOf(event)
            let released = (tasks: state.blockTasks[id], day: state.blockDays[id])
            let answered: (Error?) -> Void = { [weak self] error in
                guard let self, let error else { return }
                state.blockTasks[id] = released.tasks; state.blockDays[id] = released.day; saveState(); render()
                shell?.notify("«\(event.title)» sigue en el calendario: \(error.localizedDescription)")
            }
            do { if try !runtime.calendar.removeInBackground(event, done: answered) { try runtime.calendar.remove(event) } }
            catch { answered(error); continue }
            state.blockTasks[id] = nil; state.blockDays[id] = nil
            for task in open where task.due?.date != day { undos.append(due(task, TaskDue(date: day))) }
            if open.isEmpty, let origin = services.createIn?.origin {
                let made = Task { let (_, steps, _) = await createTask(title: event.title, due: TaskDue(date: day), origin: origin, minutes: nil); render(); return steps }
                undos.append { [weak self] in Task { await self?.undoUnits(await made.value); self?.render() } }
            }
            undos.append { [weak self] in
                guard let self else { return }
                // A deleted event comes back as a new one: its tasks follow its new id.
                var fields = event; fields.eventID = ""; fields.externalID = ""; fields.seriesID = ""; fields.originalStart = ""; fields.recurrent = false; fields.recurrence = []
                do {
                    let refused: (Error?) -> Void = { [weak self] error in if let error { self?.undoRefused(error.localizedDescription) } else { self?.render() } }
                    let back = try runtime.calendar.createInBackground(fields, kind: ["deep", "shallow"].contains(kind) ? kind : "deep", done: refused) ?? runtime.calendar.create(fields, kind: kind)
                    runtime.calendar.broughtBack(id, as: back.eventID)
                    state.blockTasks[back.eventID] = released.tasks; state.blockDays[back.eventID] = released.day; saveState()
                } catch { shell?.notify(error.localizedDescription) }
            }
        }
        saveState()
        return { undos.forEach { $0() } }
    }

    /// What made room for it, which nobody had touched: «“Llamar al gestor” pasa a las 18:00».
    private func stepped(_ aside: [Step]) -> String? {
        guard let first = aside.min(by: { $0.start < $1.start }) else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: first.start), others = aside.count - 1
        return "«\(first.event.title)» pasa a la" + (parts.hour == 1 ? "" : "s") + String(format: " %d:%02d", parts.hour!, parts.minute!)
            + (others == 0 ? "." : others == 1 ? " y se mueve otro más." : " y se mueven otros \(others).")
    }
    private static func returned(_ events: [CalendarEvent]) -> String? {
        events.isEmpty ? nil : events.count == 1 ? "«\(events[0].title)» vuelve a la lista." : "\(events.count) bloques vuelven a la lista."
    }
    /// «Google no movió «Llamar al gestor»: …», or how many when there are several.
    private static func refusal(_ events: [CalendarEvent], _ refused: [String: String]) -> String {
        let failed = events.filter { refused[$0.eventID] != nil }, reason = refused.values.first ?? ""
        return (failed.count == 1 ? "Google no movió «\(failed[0].title)»: " : "Google no movió \(failed.count) de \(events.count) bloques: ") + reason
    }

    // MARK: the running block grows

    /// The blocks after the running one step aside when it ends later than planned («+15 min», or work that goes on).
    /// `planned`: the end it had before growing. nil: nobody is in the way.
    func pushAfterRunning(from planned: Date, until end: Date) -> PlannerRearrangement? {
        guard let block = runningBlock else { return nil }
        var day = PlannerState(mode: .day, anchor: now(), now: now(), items: todayItems(now()), calendar: calendar)
        if let index = day.items.firstIndex(where: { $0.id == block.eventID }) { day.items[index].end = planned }
        // A block whose hours passed whole stays where it was: it is for «Lo hice» or a new hour of Ángel's choosing.
        day.items.removeAll { $0.id != block.eventID && $0.kind == .block && $0.session == nil && $0.end <= now() }
        guard var plan = day.pushed(block.eventID, end: end), !plan.pushed.isEmpty || !plan.overflow.isEmpty else { return nil }
        plan.block = .init(id: block.eventID, start: CalendarDates.parse(block.start) ?? plan.block.start, end: CalendarDates.parse(block.end) ?? plan.block.end)
        return plan
    }
    /// Why nothing moves it by itself.
    func staying(_ item: PlannerItem) -> String { known(item.id).map { !$0.hasOtherAttendees } == true ? "tiene una sala reservada" : "tiene invitados" }
    /// The next block with guests that work until `end` runs into, not reached before `start`: it stays, and that is said.
    func shared(from start: Date, to end: Date) -> PlannerItem? {
        todayItems(now()).first { $0.guests && $0.id != runningBlock?.eventID && $0.start >= start && $0.start < end }
    }
    /// Work past the block's end: at most once per quarter of an hour, the next blocks leave it that quarter.
    func followOvertime() {
        guard let open = openSession, open.phase == "running", let block = runningBlock, let end = CalendarDates.parse(block.end), now() >= end, !reading.stale else { return }
        let quarter = Date(timeIntervalSince1970: (floor(now().timeIntervalSince1970 / 900) + 1) * 900)
        guard overtimePushed[open.id].map({ $0 < quarter }) ?? true else { return }
        overtimePushed = [open.id: quarter]
        if let wall = shared(from: quarter.addingTimeInterval(-900), to: quarter) { shell?.notify("Sigues con «\(block.title)» y pisa «\(wall.title)»: \(staying(wall)) y no se mueve.") }
        // By itself it only moves: a block with no room left stays where it is, and leaves the calendar only when Ángel moves something.
        guard var plan = pushAfterRunning(from: end, until: quarter), !plan.pushed.isEmpty else { return }
        plan.overflow = []
        rearrange(plan, notice: "Sigues con «\(block.title)».")
    }
}
