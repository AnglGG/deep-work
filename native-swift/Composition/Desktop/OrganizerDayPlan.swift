import AppKit
import Foundation
import CalendarDomain
import TasksDomain
import PlannerUI
import RoutinesDomain

/// A task inside a block worked on in parallel (with AI agents): Ángel's attention in minutes — never the agent's
/// time — and, once the block is closed, its outcome («complete», «partial», «missed»). Local, keyed by the block's
/// Google event id in `OrganizerState.blockTasks`, like the session links: it is Deep Work's plan, not the event's.
struct BlockTask: Codable, Equatable {
    var taskID: String
    var minutes: Int
    var outcome: String?
}

/// A task dropped on a free hour makes a block of one hour; its bottom edge stretches it afterwards. Tasks carry no
/// duration in Deep Work: a block is time, its tasks a checklist.
enum OrganizerDrop {
    static let blockMinutes = 60
}

/// Answers worked out once per question; it starts again once it holds `limit`.
final class Remembered<Question: Hashable, Answer>: @unchecked Sendable {
    private let lock = NSLock(), limit: Int
    private var answers: [Question: Answer] = [:]
    init(limit: Int = 2048) { self.limit = limit }
    subscript(question: Question, or work: () -> Answer) -> Answer {
        lock.lock(); defer { lock.unlock() }
        if let known = answers[question] { return known }
        if answers.count >= limit { answers = [:] }
        let answer = work(); answers[question] = answer
        return answer
    }
}

/// Deadlines (entregas) are tasks of the origin marked as such — the Todoist list «📅 Fechas fijas del curso» (any
/// project whose name says «Fechas fijas») or the label «entrega» — so they stay where Ángel writes them and nothing
/// is copied. Deep Work shows them as a mark at their hour, never as a task of the column.
enum OrganizerDeadlines {
    static let label = "entrega", list = "fechas fijas"

    /// Every render folds the same labels and projects of every task: each is folded once.
    static func folded(_ text: String) -> String { foldedTexts[text, or: { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES")) }] }
    private static let foldedTexts = Remembered<String, String>()
    /// «HH:mm» → minutes after midnight; nil for anything else.
    static func minutes(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }
    static func isDeadline(_ item: TaskItem) -> Bool {
        item.labels.contains { folded($0) == label } || folded(item.project).contains(list)
    }
    /// The deadline's moment: its day at its time, 23:59 without one.
    static func due(_ item: TaskItem, calendar: Calendar) -> Date? {
        guard let due = item.due, let day = RoutineDays.date(due.date, calendar) else { return nil }
        let time = due.time.flatMap(minutes) ?? (23 * 60 + 59)
        return moments[Moment(day: day, minutes: time, zone: calendar.timeZone), or: { calendar.date(bySettingHour: time / 60, minute: time % 60, second: 0, of: day) }]
    }
    private struct Moment: Hashable { var day: Date, minutes: Int, zone: TimeZone }
    private static let moments = Remembered<Moment, Date?>()
}

extension DesktopOrganizer {
    func connectDayPlan() {
        let planner = screen.planner
        planner.previewDrop = { [weak self] task, date, block in self?.dropPreview(task, at: date, block: block) }
        planner.onDropTaskInBlock = { [weak self] task, block in self?.dropTask(task, inBlock: block) }
        planner.onCreateTaskInBlock = { [weak self] block, title, minutes in self?.createTaskInBlock(block, title: title, minutes: minutes) }
        planner.onBlockTaskOutcome = { [weak self] block, task, outcome in self?.setOutcome(block: block, task: task, outcome) }
        // The circle on the block itself: the same as the card's, without opening it.
        planner.onToggleBlockTask = { [weak self] block, task, done in self?.setOutcome(block: block, task: task, done ? .missed : .complete, card: false) }
        planner.onBlockTaskRemove = { [weak self] block, task in self?.removeFromBlock(block, task) }
        // «Abrir tarea» on a row: the task in its origin (Todoist, Notion, Recordatorios), as the old linked card's «Abrir».
        planner.onBlockTaskOpen = { [weak self] _, task in self?.openTask(task) }
        // «Cambiar a esta tarea» on a row of the running block's card: the same switch as the bandeja's and the notch's.
        planner.onBlockTaskSwitch = { [weak self] _, task in
            guard let self else { return }
            _ = switchToTask(task); render()
        }
    }

    /// The tasks Ángel works on: every task but the deadlines, which are marks on the calendar.
    var workTasks: [TaskItem] { tasks.work }

    // MARK: Drop

    /// Where a drop's block starts: «ahora» is this minute — or, right after a block finished early this minute, the
    /// very instant it ended, so the two never overlap (preview and creation share it).
    func dropStart(_ date: Date) -> Date {
        guard currentSlot(date) else { return date }
        let minute = calendar.dateInterval(of: .minute, for: now())?.start ?? now()
        let ended = screen.planner.state.items.filter { $0.kind == .block && $0.finished }
            .map(\.occupiedEnd).filter { $0 > minute && $0 <= now() }.max()
        return ended ?? minute
    }

    func alreadyAssigned(_ id: String, to event: CalendarEvent) -> Bool {
        state.blockTasks[event.eventID]?.contains { $0.taskID == id } ?? (OrganizerPlan.taskID(url: event.url) == id)
    }

    func dropPreview(_ id: String, at date: Date, block: String?) -> PlannerDropPreview? {
        if tasks.freeItem(id: id) != nil {
            // Taken and with its hour in one gesture. On a block it says what it will do there; both are done.
            var preview = block == nil ? newBlockPreview(at: date) : placed(at: date, block: block)
            preview.action = "Asignarme" + (block == nil ? "" : " y añadir") + (preview.action.hasSuffix("Se solapa") ? " · Se solapa" : "")
            return preview
        }
        guard tasks.item(id: id) != nil else { return nil }
        if block == "__composing__", let comp = composing {
            let action = comp.tasks.contains(id) ? "Ya está en el bloque" : "Añadir al bloque"
            return PlannerDropPreview(start: comp.start, end: comp.end, action: action)
        }
        // A block finished early takes nothing more: the drop makes a block of its own from now (as `dropTask` does).
        if let block, endedBlocks().contains(block), let event = event(block), let end = CalendarDates.parse(event.end), end > now() {
            return newBlockPreview(at: now())
        }
        if let block, let event = event(block), let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) {
            let action = inProgress(event) ? "Empezar ahora en el bloque" : alreadyAssigned(id, to: event) ? "Ya está en el bloque" : "Añadir al bloque"
            return PlannerDropPreview(start: start, end: end, action: action)
        }
        return newBlockPreview(at: date)
    }

    /// The hours of the block a task of nobody's is over.
    private func placed(at date: Date, block: String?) -> PlannerDropPreview {
        guard let block, !endedBlocks().contains(block), let event = event(block), let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return newBlockPreview(at: date) }
        return PlannerDropPreview(start: start, end: end, action: "")
    }

    /// The block a drop on free time starts composing: from the drop's quarter (or now), one hour, shortened to end
    /// where the next busy stretch begins (never under 15 minutes); «Se solapa» only when even that cannot avoid it.
    func newBlockPreview(at date: Date) -> PlannerDropPreview {
        let start = dropStart(date), end = dropEnd(start)
        let overlaps = screen.planner.state.items.contains { $0.kind != .session && $0.start < end && Self.busyEnd($0) > start }
        let action = "Montar bloque"
        return PlannerDropPreview(start: start, end: end, action: action + (overlaps ? " · Se solapa" : ""))
    }

    /// One hour from `start`, or up to the next busy stretch (a meeting is never covered by an automatic hour; only a
    /// stretch under five minutes keeps the hour, and its preview says «Se solapa»).
    func dropEnd(_ start: Date) -> Date {
        let hour = start.addingTimeInterval(TimeInterval(OrganizerDrop.blockMinutes * 60))
        let next = screen.planner.state.items.filter { $0.kind != .session && $0.start >= start && $0.start < hour }.map(\.start).min()
        guard let next, next.timeIntervalSince(start) >= 5 * 60 else { return hour }
        return next
    }

    /// Where an item stops taking time: its end, or — a block finished early — the end of what was worked.
    static func busyEnd(_ item: PlannerItem) -> Date { item.occupiedEnd } // the planner's own rule, shared

    /// A task dropped on a free slot opens block composition there with the task checked (or the full editor in week
    /// view). On the hour now, the button reads «Empezar bloque» so ⌘↵ starts immediately after checking any others.
    func dropTask(_ id: String, at start: Date) {
        if tasks.freeItem(id: id) != nil { takeTask(id, at: start); return }
        guard tasks.item(id: id) != nil else { return }
        guard canPlan else { calendarSetup(); return }
        let from = dropStart(start), end = dropEnd(from), limit = composeLimit(from: from)
        if mode == .week {
            var draft = newDraft(start: from, end: end, title: "")
            if let linked = linkedTask(id) { draft.tasks = [linked]; draft.task = linked }
            openEditor(draft); return
        }
        startComposing(start: from, end: end, limit: limit, tasks: [id], starts: currentSlot(start))
    }

    /// A task dropped on an own block: it joins the block's checklist (sin diálogo); «Deshacer» takes it out again.
    func dropTask(_ id: String, inBlock blockID: String) {
        if tasks.freeItem(id: id) != nil { takeTask(id) }
        guard let item = tasks.item(id: id), let event = event(blockID) else { return }
        // Finished early: its leftover time is free, so the task makes a block of its own there (from now).
        if endedBlocks().contains(blockID), let end = CalendarDates.parse(event.end), end > now() {
            dropTask(id, at: now()); return
        }
        // The block in progress: the task joins it and starts now, no question.
        if inProgress(event) { focusDrop(id, inBlock: event); return }
        if alreadyAssigned(id, to: event) {
            shell?.notify("«\(item.title)» ya está en este bloque."); return
        }
        addBlockTask(blockID, task: id)
    }

    /// «Sacar del bloque» (×, ⌫ or VoiceOver on a row of the card): the task goes back to the bandeja, still open in its
    /// origin; the block keeps the others. The task the block was made for also loses the block's link in Google (its
    /// url). One «Deshacer» puts both back.
    func removeFromBlock(_ blockID: String, _ id: String) {
        guard let event = event(blockID) ?? knownEvents.first(where: { $0.eventID == blockID }), event.ownedEditable else { return }
        let before = state.blockTasks[blockID], day = state.blockDays[blockID]
        let linked = OrganizerPlan.taskID(url: event.url)
        var list = before.flatMap { $0.isEmpty ? nil : $0 } ?? linked.map { [BlockTask(taskID: $0, minutes: 0)] } ?? []
        list.removeAll { $0.taskID == id }
        // Out of the block it stops counting time there (the block's session goes on).
        let focusedSession = openSession.flatMap { sessionBlock($0) == blockID && focusTask($0.id) == id ? $0.id : nil }
        if focusedSession != nil { switchFocus(to: nil) }
        state.blockTasks[blockID] = list.isEmpty ? nil : list; saveState()
        // Google's copy changes only for the task it was made for (its url) or an old «Tareas hechas» line (its notes).
        var fields = event
        if linked == id { fields.url = "" }
        if Self.doneTasks(event.notes).contains(where: { $0.id == id }) { fields.notes = Self.notes(event.notes, removing: id) }
        let writes = fields != event
        // Back goes only what this removal took (the row at its place, the url, the old line, the focus): edits made
        // to the block since then stay.
        let removed = before?.firstIndex(where: { $0.taskID == id }).map { (index: $0, entry: before![$0]) }
        var offered: UUID?
        let restore: () -> Void = { [weak self] in
            guard let self else { return }
            let blockID = runtime.calendar.currentID(blockID)
            var current = state.blockTasks[blockID] ?? []
            if let removed, !current.contains(where: { $0.taskID == id }) {
                current.insert(removed.entry, at: min(removed.index, current.count))
            }
            state.blockTasks[blockID] = current.isEmpty ? nil : current
            if state.blockDays[blockID] == nil { state.blockDays[blockID] = day }
            saveState()
            if let focusedSession, openSession?.id == focusedSession, focusTask(focusedSession) == nil { switchFocus(to: id) }
        }
        // A late answer redraws (the open card follows the model) but never reopens a card the user has left.
        func refused() { shell?.dropUndo(offered); restore(); render(); shell?.notify("Google Calendar no aceptó el cambio: la tarea sigue en el bloque.") }
        if writes {
            do {
                let queued = try runtime.calendar.updateInBackground(event, to: fields) { [weak self] error in
                    if error != nil { refused() } else { self?.render() }
                }
                if !queued { try runtime.calendar.update(event, to: fields, scope: .this) }
            } catch { refused(); return }
        }
        render(); screen.planner.showDetail(blockID)
        let title = tasks.item(id: id)?.title ?? "Tarea"
        offered = offerUndo("«\(title)» fuera del bloque.") { [weak self] in
            guard let self else { return }
            restore()
            let blockID = runtime.calendar.currentID(blockID)
            if writes, let current = self.event(blockID) ?? knownEvents.first(where: { $0.eventID == blockID }) {
                var back = current
                if linked == id { back.url = event.url }
                if fields.notes != event.notes { back.notes = event.notes }
                let failed: () -> Void = { [weak self] in
                    self?.shell?.forgetUndo(); self?.shell?.notify("Google Calendar no aceptó deshacer: el bloque se ve como lo tiene Google."); self?.render()
                }
                do {
                    let queued = try runtime.calendar.updateInBackground(current, to: back) { [weak self] error in
                        if error != nil { failed() } else { self?.render() }
                    }
                    if !queued { try runtime.calendar.update(current, to: back, scope: .this) }
                } catch { failed() }
            }
            render()
        }
    }

    /// «Añadir a un bloque ▸» from a row: the block may be on a day not on screen, so it is looked up among every
    /// event known; then it is the same as dropping the task on it.
    func addToBlock(_ id: String, _ blockID: String) {
        guard let event = event(blockID) ?? (knownEvents + plans(now())).first(where: { $0.eventID == blockID }), tasks.item(id: id) != nil else { return }
        // «Añadir» only assigns, also to the block under way: it never starts, resumes or switches the timer (dropping
        // on the grid, whose preview says «Empezar ahora», and «Cambiar a esta» do that).
        if isPlan(event) { putInPlan(id, event); return }
        if alreadyAssigned(id, to: event) { shell?.notify("Ya está en ese bloque."); return }
        addBlockTask(blockID, task: id, in: event)
    }

    /// Only a simple personal slot can be folded into the running block without losing appointment details.
    private func transferTarget(for source: CalendarEvent) -> CalendarEvent? {
        let id = source.eventID
        guard !reading.stale, reading.worked[id] == nil, blockWrites[id] == nil,
              source.ownedWithoutGuests, !source.shared, !source.allDay, !source.isSegment, !source.recurrent,
              source.recurrence.isEmpty, source.meetURL.isEmpty, source.location.isEmpty, source.notes.isEmpty,
              source.eventType.isEmpty || source.eventType == "default",
              !source.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              source.url.isEmpty || OrganizerPlan.taskID(url: source.url) != nil, checklist(source).count <= 1,
              let target = runningBlock, target.eventID != id, target.ownedEditable, !target.isSegment,
              blockWrites[target.eventID] == nil, OrganizerPlan.isBlock(target, kind: runtime.calendar.workKind(target))
        else { return nil }
        return target
    }

    func taskTransfer(_ id: String) -> (title: String, run: () -> Void)? {
        guard !transferringBlocks.contains(id), let source = event(id), let target = transferTarget(for: source),
              let start = CalendarDates.parse(target.start) else { return nil }
        let linked = checklist(source).first
        return ("Pasar como tarea a «\(target.title)»", { [weak self] in
            guard let self, event(id) == source, checklist(source).first == linked,
                  transferTarget(for: source)?.eventID == target.eventID, transferringBlocks.insert(id).inserted else { return }
            Task { await self.transferSlot(source, to: target, start: start, linked: linked) }
        })
    }

    private func transferSlot(_ source: CalendarEvent, to target: CalendarEvent, start: Date, linked: String?) async {
        let id = source.eventID
        defer { transferringBlocks.remove(id) }
        guard event(id) == source, checklist(source).first == linked, transferTarget(for: source)?.eventID == target.eventID else { return }
        let taskID: String
        var created: [OrganizerUndoStep] = []
        if let linked {
            guard !tasks.units.contains(where: { $0.status.isPending && $0.writes.contains { $0.taskID == linked } }) else { shell?.notify("Espera a que se sincronice la tarea."); return }
            taskID = linked
        } else {
            guard let destination = services.createIn else { shell?.notify("Conecta una lista en Ajustes para crear tareas."); return }
            let due = TaskDue(date: RoutineDays.key(start, calendar))
            let (result, steps, made) = await createTask(title: source.title, due: due, origin: destination.origin, minutes: nil).value
            guard Self.reached(result), tasks.item(id: made) != nil else { return }
            taskID = made
            // A queued creation can still fail. Keep the original slot and its association for a retry.
            guard event(id) == source, checklist(source).isEmpty else {
                offerUndo("La cita cambió. La tarea se creó en tu lista.") { [weak self] in self?.undoUnits(steps) }
                return
            }
            addBlockTask(id, task: made, undo: false)
            guard result == .applied else { shell?.notify("La tarea sigue pendiente de sincronizar. Se conserva la cita."); return }
            created = steps
        }
        guard event(id) == source, checklist(source) == [taskID], let current = transferTarget(for: source), current.eventID == target.eventID,
              tasks.item(id: taskID)?.completed == false else { shell?.notify("Se conserva la cita con su tarea."); return }
        let added = !checklist(current).contains(taskID)
        if added { addBlockTask(current.eventID, task: taskID, in: current, undo: false) }
        guard !stateUnsaved else { return }
        deleteBlock(id, transfer: ("Tarea en «\(current.title)».", { [weak self] in
            guard let self else { return }
            if added {
                let key = runtime.calendar.currentID(current.eventID)
                state.blockTasks[key]?.removeAll { $0.taskID == taskID }
                if state.blockTasks[key]?.isEmpty == true { state.blockTasks[key] = nil; state.blockDays[key] = nil }
                leaveFocus(of: [taskID], in: key)
                saveState()
            }
        }, { [weak self] in
            guard let self else { return }
            if !created.isEmpty {
                let restored = runtime.calendar.restoredEventID ?? id
                state.blockTasks[restored] = nil; state.blockDays[restored] = nil
                saveState(); undoUnits(created)
            }
        }))
    }

    /// `undo` false when the caller offers its own «Deshacer» (a task created for the block).
    func addBlockTask(_ blockID: String, task id: String, in known: CalendarEvent? = nil, undo: Bool = true) {
        guard let event = known ?? event(blockID) else { return }
        let before = state.blockTasks[blockID]
        var list = before ?? []
        // The block's own task is the first of the list.
        if list.isEmpty, let linked = OrganizerPlan.taskID(url: event.url), linked != id {
            list.append(BlockTask(taskID: linked, minutes: 0))
        }
        let addedLinked = before == nil || before?.isEmpty == true ? list.first?.taskID : nil
        list.append(BlockTask(taskID: id, minutes: 0))
        state.blockTasks[blockID] = list; noteBlockDay(blockID); saveState(); render()
        guard undo else { return }
        offerUndo("Tarea añadida al bloque.") { [weak self] in
            guard let self else { return }
            let blockID = runtime.calendar.currentID(blockID)
            // Only what this gesture added leaves: tasks added to the block since then stay.
            var current = state.blockTasks[blockID] ?? []
            current.removeAll { $0.taskID == id }
            if let addedLinked, current.count == 1, current.first?.taskID == addedLinked { current = [] }
            state.blockTasks[blockID] = current.isEmpty ? nil : current; saveState()
            leaveFocus(of: [id], in: blockID); render()
        }
    }

    /// Closing a task of a shared block. «Completado» also completes the task in its origin (with its undo).
    /// The block card's check: done completes the task in its origin (the block records it), pressed again it reopens
    /// it. Both with the usual «Deshacer», and the task, its block and the notch agree whatever happens to the write.
    func setOutcome(block blockID: String, task id: String, _ outcome: PlannerBlockTask.Outcome, card: Bool = true) {
        guard let item = tasks.item(id: id) else { return }
        // The task the block was made for, with nothing else in it yet: its list starts now, so it is checked like any row.
        if (state.blockTasks[blockID] ?? []).isEmpty,
           let event = event(blockID) ?? knownEvents.first(where: { $0.eventID == blockID }), OrganizerPlan.taskID(url: event.url) == id {
            state.blockTasks[blockID] = [BlockTask(taskID: id, minutes: 0)]
        }
        // A row that is only an old «Tareas hechas» line of the event (not in the checklist).
        guard state.blockTasks[blockID]?.contains(where: { $0.taskID == id }) == true else {
            if outcome == .complete { if !item.completed { complete(id) } } else { reopenNoted(block: blockID, task: id) }
            if card { screen.planner.showDetail(blockID) }
            return
        }
        noteBlockDay(blockID)
        if outcome == .complete {
            if item.completed {
                if var list = state.blockTasks[blockID], let index = list.firstIndex(where: { $0.taskID == id }) {
                    list[index].outcome = PlannerBlockTask.Outcome.complete.rawValue; state.blockTasks[blockID] = list
                }
                stopFocus(id)
            } else { complete(id, inBlock: blockID) }
        } else if item.completed { complete(id) }
        else { clearOutcome(id); render() }
        if card { screen.planner.showDetail(blockID) }
    }

    /// Tasks taken out of a block by an undo: if one was the running block's task in focus, it stops counting time
    /// there (the session goes on with no task in focus, as «Sacar del bloque» leaves it).
    func leaveFocus(of ids: Set<String>, in blockID: String) {
        guard let open = openSession, sessionBlock(open) == blockID, let focused = focusTask(open.id), ids.contains(focused) else { return }
        switchFocus(to: nil)
    }

    /// What a block's row shows, the same in the grid, the card and the notch: done when its origin says so (or the block
    /// recorded it); otherwise the outcome an older block saved.
    static func effectiveOutcome(_ entry: BlockTask, _ task: TaskItem?) -> PlannerBlockTask.Outcome? {
        // A completion still on its way keeps its mark (no flicker); reopening clears it (`clearOutcome`).
        if task?.completed == true { return .complete }
        return entry.outcome.flatMap(PlannerBlockTask.Outcome.init(rawValue:))
    }

    /// A task reopened: no block counts it as done any more.
    func clearOutcome(_ id: String) {
        var changed = false
        for (block, list) in state.blockTasks {
            guard let index = list.firstIndex(where: { $0.taskID == id }), list[index].outcome != nil else { continue }
            var list = list; list[index].outcome = nil; state.blockTasks[block] = list; changed = true
        }
        if changed { saveState(); scheduleLog() }
    }

    /// A task typed into an own block (double click or drag inside it): it is created in the usual destination, due
    /// the block's day, and joins its checklist. One «Deshacer» takes both back. Nothing is written to Google: the block
    /// stays one event.
    func createTaskInBlock(_ blockID: String, title: String, minutes: Int) {
        guard let event = event(blockID), let start = CalendarDates.parse(event.start) else { return }
        guard let destination = services.createIn else { shell?.notify("Conecta Todoist, Notion o Recordatorios en Ajustes para crear tareas."); return }
        // What a plan needs is for before it, and nobody knows when: its day is the plan's.
        let making = createTask(title: title, due: isPlan(event) ? nil : TaskDue(date: RoutineDays.key(start, calendar)), origin: destination.origin, minutes: nil), id = making.id
        // In the block from the first moment, on disk with it, and with its «Deshacer»: its list may take minutes to answer.
        let before = state.blockTasks[blockID]
        addBlockTask(blockID, task: id, undo: false)
        let linked = (before ?? []).isEmpty ? state.blockTasks[blockID]?.first?.taskID : nil
        var undone = false
        let leave: () -> Void = { [weak self] in
            guard let self else { return }
            let blockID = runtime.calendar.currentID(blockID)
            // Only the task it created leaves the list: tasks added meanwhile stay.
            var current = state.blockTasks[blockID] ?? []
            current.removeAll { $0.taskID == id }
            if let linked, linked != id, current.count == 1, current.first?.taskID == linked { current = [] }
            state.blockTasks[blockID] = current.isEmpty ? nil : current; saveState()
            leaveFocus(of: [id], in: blockID); render()
        }
        let place = offerUndo("\(Self.quoted(title)) creada en el bloque.") { [weak self] in
            undone = true; self?.undoUnits(making.steps); leave()
        }
        Task {
            let (result, _, _) = await making.value
            guard !undone, !Self.reached(result) || tasks.item(id: id) == nil else { render(); return }
            leave(); shell?.dropUndo(place); render()
        }
    }

    /// A block holding tasks: one row per task (done, and the one in focus while its session runs), and the second
    /// line kept as the tasks themselves («Interpretaciones de salón · Práctica 4») for a short box.
    func sharedBlocks(_ items: [PlannerItem]) -> [PlannerItem] {
        let open = openSession
        return items.map { item in
            guard item.kind == .block else { return item }
            let list = state.blockTasks[item.id].flatMap { $0.isEmpty ? nil : $0 } ?? item.taskID.map { [BlockTask(taskID: $0, minutes: 0)] } ?? []
            // The task the block was made for is its title only while the title says so (matched by id; a block renamed
            // to something else shows that task as a row like the others).
            let titled = list.count == 1 && item.taskID.flatMap { tasks.item(id: $0)?.title } == item.title
            let rows = list.filter { !(titled && $0.taskID == item.taskID) }
            var item = item
            // The task it is titled by, in focus: VoiceOver still says «Ahora» though it is not a row.
            item.titleTaskActive = titled && item.taskID != nil
                && open.flatMap { sessionBlock($0) == item.id ? focusTask($0.id) : nil } == item.taskID
            guard !rows.isEmpty else { return item }
            item.subtitle = rows.map { tasks.item(id: $0.taskID)?.title ?? "Tarea" }.joined(separator: " · ")
            let active = open.flatMap { sessionBlock($0) == item.id ? focusTask($0.id) : nil }
            item.parts = rows.map { entry in
                let task = tasks.item(id: entry.taskID)
                return PlannerBlockPart(id: entry.taskID, title: task?.title ?? "Tarea",
                    done: Self.effectiveOutcome(entry, task) == .complete, active: entry.taskID == active)
            }
            return item
        }
    }

    /// «Tareas del bloque» of the card.
    func blockTaskRows(_ id: String) -> [PlannerBlockTask] {
        // The block's one list: its checklist, or the task it was made for when nothing else joined it yet.
        let linked = (event(id) ?? knownEvents.first { $0.eventID == id }).flatMap { OrganizerPlan.taskID(url: $0.url) }
        let list = state.blockTasks[id].flatMap { $0.isEmpty ? nil : $0 } ?? linked.map { [BlockTask(taskID: $0, minutes: 0)] } ?? []
        return list.map { entry in
            let task = tasks.item(id: entry.taskID)
            var row = PlannerBlockTask(id: entry.taskID, title: task?.title ?? "Tarea", outcome: Self.effectiveOutcome(entry, task))
            if let task { row.completionTitle = "Completar en " + OrganizerText.source(origin: task.origin) }
            row.subtitle = linkedTask(entry.taskID)?.subtitle // shown by the card only when two rows share a title
            return row
        }
    }

    // MARK: Deadlines

    /// The marks of the visible range.
    func deadlineMarks(_ range: DateInterval) -> [PlannerDeadline] {
        let deadlines = tasks.deadlines
        return tasks.items.filter { !$0.completed && deadlines.contains($0.id) }.compactMap { item in
            guard let due = OrganizerDeadlines.due(item, calendar: calendar), range.contains(due) else { return nil }
            return PlannerDeadline(id: item.id, title: item.title, at: due)
        }
    }
}
