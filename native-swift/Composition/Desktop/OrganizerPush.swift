import AppKit
import SyncDomain
import CalendarDomain
import Sessions
import TasksDomain
import RoutinesDomain
import DayDomain
import PlannerUI

/// Moving or stretching a block pushes the ones after it (`DayPush`, seen live on the planner): every own block that
/// changed is written to Google by the usual path, one that no longer fits stays at its hour and it is said, and one «Deshacer» takes
/// all of it back. Nothing here deletes a block. A block Google refuses stays where Google has it, marked, and the notice says so.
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
    func known(_ id: String) -> CalendarEvent? { event(id) ?? knownEvents.first { $0.eventID == id } }

    /// `notice`: what the «Deshacer» says, and `withTask` once its task has gone to the new day too; `also` undoes what the caller changed besides the blocks (the timer).
    func rearrange(_ plan: PlannerRearrangement, notice: String = "Bloque movido.", withTask: String? = nil, also: (() -> Void)? = nil) {
        guard let event = known(plan.block.id) else { render(); return }
        let same = Self.same(event.start, CalendarDates.text(plan.block.start)) && Self.same(event.end, CalendarDates.text(plan.block.end))
        // Once it is his: with the question cancelled nothing has been chosen.
        let chosen = { [weak self] (alone: Bool) in _ = self?.sync?.forgetAside([plan.block.id] + (alone ? [] : plan.pushed.map(\.id))) }
        guard !same else { chosen(false); apply(plan, moving: false, notice: notice, withTask: withTask, also: also); return }
        // Before anything is asked: he was at it, though he cancels.
        if runningBlock?.eventID == event.eventID { stillHere() }
        var fields = event; fields.start = CalendarDates.text(plan.block.start); fields.end = CalendarDates.text(plan.block.end)
        // A series asks how much of it moves: only «Solo este» also pushes the day (a series has no «Deshacer»).
        withScope(event, verb: "Mover", to: fields, showing: [plan.block] + plan.pushed, cancelled: { [weak self] in self?.render() }) { [weak self] scope, _, fields in
            // More than this day of a series pushes nobody.
            chosen(scope != .this)
            if scope == .this { self?.apply(plan, moving: true, tells: fields.tellsGuests, notice: notice, withTask: withTask, also: also) }
            else { self?.writeMove(plan.block.id, start: plan.block.start, end: plan.block.end, scope: scope, tells: fields.tellsGuests) }
        }
    }

    /// `tells`: he agreed that Google writes to the guests of the block he moved; the ones it pushes have none.
    private func apply(_ plan: PlannerRearrangement, moving: Bool, tells: Bool = false, notice: String, withTask: String?, also: (() -> Void)?) {
        let staying = plan.overflow.compactMap(known)
        let steps = ((moving ? [plan.block] : []) + plan.pushed).compactMap { move in known(move.id).map { Step(event: $0, start: move.start, end: move.end) } }
        let place = shell?.holdUndo(), follow = moving ? known(plan.block.id).flatMap { keepFollow($0, start: plan.block.start) } : nil
        var replans: [String: () -> Void] = [:], refused: [String: String] = [:], waiting = steps.count, done = false, undone = false
        var followed: (() -> Void)?
        let token = UUID()
        // From the moment it is written, also before Google answers (there may be no network).
        let back: () throws -> Void = { [weak self] in
            guard let self else { return }
            let kept = steps.filter { refused[$0.event.eventID] == nil }
            // A block that is no longer where it was left stays there, and it is said; if none is, nothing is touched.
            let gone = kept.filter { self.reading.worked[$0.event.eventID] == nil && self.untouched($0) == nil }
            guard gone.count < kept.count || kept.isEmpty else { throw CalendarFailure.conflict("El bloque ha cambiado después.") }
            undone = true; tasks.forget(follow: follow?.id, trip: true)
            for step in kept { putBack(step); replans[step.event.eventID]?() }
            followed?(); also?(); render()
            if let first = gone.first { shell?.notify(gone.count == 1 ? "«\(first.event.title)» se queda donde está: ha cambiado después." : "\(gone.count) bloques se quedan donde están: han cambiado después.") }
        }
        let telling: () -> CalendarTelling = { [weak self] in
            guard let self else { return .init() }
            let told = steps.filter { refused[$0.event.eventID] == nil }.compactMap { step in self.untouched(step).map { CalendarTelling($0, back: self.back(step, over: $0)) } }.filter { $0.guests > 0 }
            return CalendarTelling(title: told.first?.title ?? "", guests: told.reduce(0) { $0 + $1.guests }, listed: told.allSatisfy(\.listed), who: told.reduce(into: []) { $0.formUnion($1.who) }, events: Set([plan.block.id] + steps.map(\.event.eventID)))
        }
        // Runs once every block has its answer: from here on what is on screen is what Google has.
        let settled = { [weak self] in
            guard let self, waiting == 0, !done else { return }
            done = true
            defer { tasks.forget(follow: follow?.id) }
            // Taken back while Google answered: there is nothing left to say.
            if undone { render(); return }
            let kept = steps.filter { refused[$0.event.eventID] == nil }
            followed = kept.first { $0.event.eventID == plan.block.id }.flatMap { self.followDay($0.event, start: $0.start, asked: follow) { [weak self] in
                // Only while this change's notice is the one on screen.
                guard let self, let withTask, !undone, shell?.shows(place) == true else { return }
                offerUndo(withTask, place: place, telling: telling, action: back)
            } }
            if !refused.isEmpty, kept.isEmpty { also?() }
            render()
            let aside = kept.filter { $0.event.eventID != plan.block.id }
            let said = [refused.isEmpty ? notice : Self.refusal(steps.map(\.event), refused), refused.isEmpty ? stepped(aside) : nil, refused.count < steps.count || steps.isEmpty ? stuck(staying) : nil].compactMap { $0 }.joined(separator: " ")
            // «+15 min» with nobody to move is taken back all the same.
            guard !kept.isEmpty || also != nil && refused.isEmpty else { dropUndo(place); shell?.notify(said); return }
            offerUndo(said, place: place, telling: telling, action: back)
        }
        coalescingRenders {
            for step in steps {
                let id = step.event.eventID
                var fields = step.event; fields.start = CalendarDates.text(step.start); fields.end = CalendarDates.text(step.end)
                fields.tellsGuests = tells && id == plan.block.id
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
        if waiting > 0 { fillUndo(place, notice, telling: telling, action: back) }
        settled()
    }

    /// Back to its hours, over whatever version Google has now; a block moved again since then keeps its new place.
    private func untouched(_ step: Step) -> CalendarEvent? {
        guard let current = known(runtime.calendar.currentID(step.event.eventID)), reading.worked[current.eventID] == nil,
              Self.same(current.start, CalendarDates.text(step.start)), Self.same(current.end, CalendarDates.text(step.end)) else { return nil }
        return current
    }
    private func back(_ step: Step, over current: CalendarEvent) -> CalendarEvent {
        var fields = current; fields.start = step.event.start; fields.end = step.event.end; return fields
    }
    private func putBack(_ step: Step) {
        guard let current = untouched(step) else { return }
        var fields = back(step, over: current); fields.tellsGuests = undoTells
        let failed: () -> Void = { [weak self] in
            self?.shell?.forgetUndo(); self?.shell?.notify("«\(step.event.title)» no volvió a su hora: se ve como lo tiene Google."); self?.render()
        }
        do {
            let queued = try runtime.calendar.updateInBackground(current, to: fields) { [weak self] error in if error != nil { failed() } else { self?.render() } }
            if !queued { try runtime.calendar.update(current, to: fields) }
        } catch { failed() }
    }

    // MARK: a block nobody did

    /// Where «Mover» takes a past block with nothing measured (`DayGaps.later`). nil: no room today or tomorrow, a day Google
    /// has not given whole, its tasks all done, a series (it would ask how much of it moves), one that stays put
    /// (`guests`: Google writes to them), or a call.
    func later(_ item: PlannerItem, keeping: Date? = nil, busy: ((DateInterval) -> [DaySlot]?)? = nil) -> Date? {
        guard item.missed(at: now()), !item.finished, !item.guests, let event = known(item.id), event.meetURL.isEmpty, !event.recurrent else { return nil }
        let list = state.blockTasks[item.id].flatMap { $0.isEmpty ? nil : $0 } ?? item.taskID.map { [BlockTask(taskID: $0, minutes: 0)] } ?? []
        guard list.isEmpty || list.contains(where: { Self.effectiveOutcome($0, tasks.item(id: $0.taskID)) != .complete }) else { return nil }
        return DayGaps.later(DaySlot(id: item.id, start: item.start, end: item.end), now: now(), keeping: keeping, calendar, slots: busy ?? { [weak self] in self?.taken($0, nil) })
    }
    /// What takes time in a day, and the session under way even without a block. nil: Google has not given it whole.
    /// `planned`: the items of the days on screen, when the caller has them.
    private func taken(_ day: DateInterval, _ planned: [PlannerItem]?) -> [DaySlot]? {
        let range = visibleRange(), seen = range.start <= day.start && day.start < range.end, today = calendar.isDate(day.start, inSameDayAs: now())
        let source = seen ? reading : today ? todayReading : read(day)
        guard source.ready else { return nil }
        var slots = ((seen ? planned : nil) ?? OrganizerPlan.items(source, now: now())).filter { $0.kind != .session }.map { DaySlot(id: $0.id, start: $0.start, end: $0.occupiedEnd) }
        if today, let open = openSession, let left = countdown(open) {
            let end = switch left { case let .running(until): until; case let .paused(left): now().addingTimeInterval(left) }
            if end > now() { slots.append(DaySlot(id: "session:" + open.id, start: now(), end: end)) }
        }
        return slots
    }
    /// The hour every past block on screen can go to: today and tomorrow are read once for all of them.
    func offerLater(_ items: inout [PlannerItem], planned: [PlannerItem]) {
        var days: [Date: [DaySlot]?] = [:]
        for index in items.indices where items[index].missed(at: now()) {
            items[index].moveTo = later(items[index]) { day in
                if let known = days[day.start] { return known }
                let slots = self.taken(day, planned); days.updateValue(slots, forKey: day.start); return slots
            }
        }
    }
    /// To the hour its button said, and only there: taken meanwhile, nothing moves and the button says the new one.
    func moveLater(_ id: String, to start: Date) {
        render()
        guard let item = OrganizerPlan.items(reading, now: now()).first(where: { $0.id == id }) else { return }
        func when(_ date: Date) -> String { Self.blockLabel(date, now: now(), calendar: calendar).lowercased().replacingOccurrences(of: " ", with: " a las ") }
        let free = later(item, keeping: start)
        guard free == start else {
            shell?.notify(free.map { "Ese hueco ya no está libre. El siguiente: " + when($0) + "." } ?? "Ahora no se puede mover."); return
        }
        rearrange(PlannerRearrangement(block: .init(id: id, start: start, end: start.addingTimeInterval(item.end.timeIntervalSince(item.start)))),
                  notice: "Movido a " + when(start) + ".", withTask: "Bloque y tarea movidos a " + when(start) + ".")
    }

    /// What made room for it, which nobody had touched: «“Llamar al gestor” pasa a las 18:00».
    private func stepped(_ aside: [Step]) -> String? {
        guard let first = aside.min(by: { $0.start < $1.start }) else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: first.start), others = aside.count - 1
        return "«\(first.event.title)» pasa a la" + (parts.hour == 1 ? "" : "s") + String(format: " %d:%02d", parts.hour!, parts.minute!)
            + (others == 0 ? "." : others == 1 ? " y se mueve otro más." : " y se mueven otros \(others).")
    }
    /// What has no room later in the day: «“Repaso” no cabe y se queda a las 21:30».
    private func stuck(_ events: [CalendarEvent]) -> String? {
        guard let first = events.first, let start = CalendarDates.parse(first.start) else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: start)
        return events.count > 1 ? "\(events.count) bloques no caben y se quedan a su hora."
            : "«\(first.title)» no cabe y se queda a la" + (parts.hour == 1 ? "" : "s") + String(format: " %d:%02d.", parts.hour!, parts.minute!)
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
        if overtimePushed[open.id] == nil { overtimeStuck = [] }
        overtimePushed = [open.id: quarter]
        if let wall = shared(from: quarter.addingTimeInterval(-900), to: quarter) { shell?.notify("Sigues con «\(block.title)» y pisa «\(wall.title)»: \(staying(wall)) y no se mueve.") }
        guard var plan = pushAfterRunning(from: end, until: quarter) else { return }
        // Said once, not every quarter of an hour.
        plan.overflow.removeAll(where: overtimeStuck.contains); overtimeStuck.formUnion(plan.overflow)
        guard !plan.pushed.isEmpty || !plan.overflow.isEmpty else { return }
        let moves = plan.pushed.compactMap { move in known(move.id).map { (event: $0, to: SyncSpan(start: move.start, end: move.end)) } }, before = sync?.asides ?? [:]
        rearrange(plan, notice: "Sigues con «\(block.title)».")
        sync?.setAside(moves, for: open.id, after: before)
    }
}
