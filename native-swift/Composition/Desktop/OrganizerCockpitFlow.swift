import AppKit
import CalendarDomain
import PlannerUI
import Sessions

/// What feeds the cabina de foco: it opens when a block's session starts, follows the session (pause, active task,
/// time per task), and when the block ends (cockpit, ■, ⌘. or the notch) it asks each task's outcome with the answer
/// already inferred: hecha if it was marked done, parcial if it had time, no otherwise. «Cerrar bloque» writes them
/// (Hecha completes the task in its origin) with one «Deshacer».
extension DesktopOrganizer {
    func connectCockpit() {
        let cockpit = screen.cockpit
        cockpit.clock = { [weak self] in self?.cockpitClock() }
        cockpit.onPick = { [weak self] id in self?.cockpitPick(id) }
        cockpit.onDone = { [weak self] id in self?.cockpitDone(id) }
        cockpit.onPause = { [weak self] in self?.cockpitPause() }
        cockpit.onFinish = { [weak self] in
            guard let self, let block = cockpitBlock else { return }
            finishBlock(block)
        }
        cockpit.onDay = { [weak self] in
            guard let self else { return }
            cockpitShown = false; cockpitClosing = nil; render()
        }
        cockpit.onContinue = { [weak self] in
            guard let self, let block = cockpitClosing else { return }
            cockpitClosing = nil
            resumeBlock(block)
            render()
        }
        cockpit.onClose = { [weak self] outcomes in self?.closeBlockOutcomes(outcomes) }
        screen.focusReturn.handler = { [weak self] in
            guard let self else { return }
            cockpitShown = true; render(); focusCockpit()
        }
    }

    /// Seconds worked on the open session (pauses out) and left of its target.
    func sessionSeconds(_ record: SessionRecord) -> (worked: TimeInterval, left: TimeInterval, total: TimeInterval) {
        let nowMs = now().timeIntervalSince1970 * 1000
        let running = record.phase == "running" ? max(0, min(nowMs, record.deadline ?? nowMs) - (record.since ?? nowMs)) : 0
        let worked = min(record.targetMs, record.elapsedMs + running)
        return (worked / 1000, max(0, record.targetMs - worked) / 1000, record.targetMs / 1000)
    }

    func cockpitClock() -> (remaining: TimeInterval, seconds: [String: TimeInterval])? {
        guard let open = openSession, let block = cockpitBlock else { return nil }
        let range = DateInterval(start: now().addingTimeInterval(-86400), end: now().addingTimeInterval(1))
        let times = taskTimes(in: range, block: block).tasks.mapValues(\.seconds)
        return (sessionSeconds(open).left, times)
    }

    /// The tasks of a block: its list, or the task it was created for.
    func cockpitTasks(_ block: String) -> [String] {
        if let list = state.blockTasks[block], !list.isEmpty { return list.map(\.taskID) }
        return event(block).flatMap { OrganizerPlan.taskID(url: $0.url) }.map { [$0] } ?? []
    }

    func renderCockpit() {
        let open = openSession
        if let open, open.id != cockpitSession {
            // A new session: the cockpit opens on its block.
            let isNew = cockpitSession == nil || !cockpitShown
            cockpitSession = open.id; cockpitBlock = sessionBlock(open); cockpitClosing = nil; cockpitShown = cockpitBlock != nil
            if isNew { DispatchQueue.main.async { [weak self] in self?.focusCockpit() } }
        } else if open == nil, cockpitSession != nil {
            // The session ended (here, ⌘. or the notch): its block asks its outcomes when it holds tasks.
            cockpitSession = nil
            if let block = cockpitBlock, !cockpitTasks(block).isEmpty, reading.events.contains(where: { $0.eventID == block }) {
                cockpitClosing = block; cockpitShown = true
            } else { cockpitShown = false; cockpitBlock = nil }
        }
        let cockpit = screen.cockpit
        guard cockpitShown, let block = cockpitClosing ?? cockpitBlock, let event = event(block) else {
            cockpit.isHidden = true; cockpit.model = nil
            screen.focusReturn.isHidden = open == nil || cockpitBlock == nil
            screen.needsLayout = true
            return
        }
        let start = CalendarDates.parse(event.start), end = CalendarDates.parse(event.end)
        let clock = { (date: Date?) -> String in
            guard let date else { return "" }
            let parts = self.calendar.dateComponents([.hour, .minute], from: date)
            return String(format: "%d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        }
        let title = OrganizerPlan.taskID(url: event.url).flatMap { tasks.item(id: $0)?.title } ?? event.title
        let range = DateInterval(start: now().addingTimeInterval(-86400), end: now().addingTimeInterval(1))
        let times = taskTimes(in: range, block: block).tasks.mapValues(\.seconds)
        let ids = cockpitTasks(block), active = activeTask
        var model = OrganizerCockpitModel(blockID: block, intent: clock(start) + "–" + clock(end) + " · " + title, remaining: 0, total: 0)
        if let open, cockpitClosing == nil {
            let seconds = sessionSeconds(open)
            model.remaining = seconds.left; model.total = seconds.total; model.paused = open.phase == "paused"
        }
        model.rows = ids.map { id in
            let item = tasks.item(id: id)
            return .init(id: id, title: item?.title ?? "Tarea", seconds: times[id] ?? 0, active: id == active, done: item?.completed == true)
        }
        if cockpitClosing != nil {
            let saved = Dictionary((state.blockTasks[block] ?? []).compactMap { entry in entry.outcome.flatMap(PlannerBlockTask.Outcome.init).map { (entry.taskID, $0) } },
                                   uniquingKeysWith: { a, _ in a })
            model.closing = model.rows.map { row in
                let inferred: PlannerBlockTask.Outcome = row.done ? .complete : row.seconds >= 60 ? .partial : .missed
                return .init(id: row.id, title: row.title, seconds: row.seconds, outcome: saved[row.id] ?? inferred)
            }
        }
        cockpit.model = model
        cockpit.isHidden = false
        screen.focusReturn.isHidden = true
        screen.needsLayout = true
    }

    /// The keyboard goes to the cockpit when it opens (never away from a field being typed in).
    func focusCockpit() {
        guard !screen.cockpit.isHidden, let window = screen.window, !(window.firstResponder is NSTextView) else { return }
        window.makeFirstResponder(screen.cockpit)
    }

    func cockpitPick(_ id: String) {
        guard let open = openSession else { return }
        if open.phase == "paused" { do { try runtime.commands.resume() } catch { shell?.notify(error.localizedDescription) } }
        switchFocus(to: id)
    }

    /// The circle of a task in the cockpit: completes it in its origin (with its «Deshacer»); the next pending task of
    /// the block becomes the active one.
    func cockpitDone(_ id: String) {
        guard let item = tasks.item(id: id), !item.completed else { return }
        let wasActive = activeTask == id, block = cockpitBlock
        complete(id)
        if wasActive, let block {
            let next = cockpitTasks(block).first { $0 != id && tasks.item(id: $0)?.completed != true }
            switchFocus(to: next)
        }
        render()
    }

    func cockpitPause() {
        guard let open = openSession else { return }
        do { if open.phase == "running" { try runtime.commands.pause() } else { try runtime.commands.resume() } }
        catch { shell?.notify(error.localizedDescription) }
        render()
    }

    /// «Cerrar bloque»: each outcome is saved in the block's list; Hecha also completes the task in its origin.
    func closeBlockOutcomes(_ outcomes: [String: PlannerBlockTask.Outcome]) {
        guard let block = cockpitClosing else { return }
        let before = state.blockTasks[block]
        var list = before ?? []
        if list.isEmpty { list = cockpitTasks(block).map { BlockTask(taskID: $0, minutes: 0) } }
        for index in list.indices { if let outcome = outcomes[list[index].taskID] { list[index].outcome = outcome.rawValue } }
        state.blockTasks[block] = list; noteBlockDay(block); saveState()
        cockpitClosing = nil; cockpitShown = false; cockpitBlock = nil
        let completing = outcomes.filter { $0.value == .complete }.map(\.key).filter { tasks.item(id: $0)?.completed == false }
        for id in completing { complete(id) }
        scheduleLog(); render()
        if completing.isEmpty {
            offerUndo("Bloque cerrado.") { [weak self] in
                guard let self else { return }
                state.blockTasks[block] = before; saveState(); scheduleLog(); render()
            }
        }
    }
}
