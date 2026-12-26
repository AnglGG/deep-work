import Foundation
import Sessions
import CalendarDomain
import TasksDomain
import PlannerUI
import RoutinesDomain

/// The task Ángel is on inside a session, from `at` until the next switch or the session's end (nil: none).
/// Kept per session in `OrganizerState.focusSwitches`; pauses are left out by the session's own segments.
struct FocusSwitch: Codable, Equatable {
    var taskID: String?
    var at: Date
}

/// Real time per task: there is no «start» button. Dropping a task on the block in progress (or on the current hour)
/// starts that block's session and makes the task the active one; marking it done, or its origin reporting it done or
/// «En revisión», stops it. A day log for Gestor (`registro/registro-<day>.json`, `deep-work.log/1`) is rewritten
/// after each of those events.
extension DesktopOrganizer {
    // MARK: Active task

    var openSession: SessionRecord? { runtime.sessions.snapshot().active.flatMap { $0.phase == "finished" ? nil : $0 } }

    /// The task a session is on now: its last switch, else the task it was started from.
    func focusTask(_ sessionID: String) -> String? {
        if let last = state.focusSwitches[sessionID]?.last { return last.taskID }
        return state.sessionTasks[sessionID]
    }

    /// The task of the open session, if any.
    var activeTask: String? { openSession.flatMap { focusTask($0.id) } }

    /// The block (event id) a session was started from, as the calendar knows it now.
    func sessionBlock(_ record: SessionRecord) -> String? {
        guard let event = PlannedEvents.event(record) else { return nil }
        return (reading.events + todayEvents).first { $0.planKey == event.planKey }?.eventID ?? event.eventID
    }

    /// One active task at a time: the previous one is paused where the new one begins.
    func switchFocus(to taskID: String?) {
        guard let session = openSession else { return }
        var list = state.focusSwitches[session.id] ?? []
        if list.isEmpty, let linked = state.sessionTasks[session.id], linked != taskID,
           let start = CalendarDates.parse(session.startedAt) {
            list.append(FocusSwitch(taskID: linked, at: start))
        }
        guard list.last.map({ $0.taskID != taskID }) ?? (taskID != nil) else { return }
        list.append(FocusSwitch(taskID: taskID, at: now()))
        state.focusSwitches[session.id] = list
        pruneFocus()
        saveState(); render(); scheduleLog()
    }

    /// Switches older than a month are dropped (the log of those days was written long ago).
    func pruneFocus() {
        let limit = now().addingTimeInterval(-30 * 86400)
        state.focusSwitches = state.focusSwitches.filter { $0.value.last.map { $0.at > limit } ?? false }
        state.tasksDone = state.tasksDone.filter { $0.value > limit }
    }

    // MARK: Drop = start

    /// The block is under way now.
    /// Under way now: within its hours and not finished early (a block whose session ended is history, its leftover
    /// time free; resuming it is only the explicit ↻).
    func inProgress(_ event: CalendarEvent) -> Bool {
        guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return false }
        return start <= now() && now() < end && !endedBlocks().contains(event.eventID)
    }

    /// A slot of the hour now (or the quarter about to begin, where the grid snaps a late drop).
    /// Only the grid's quarter that holds this minute (where a drop lands «ahora»): any other hour chosen is kept, even
    /// one a few minutes ahead.
    func currentSlot(_ start: Date) -> Bool {
        let now = now()
        // A drop rounded up to the next minute (the grid's free start right after a block ended) is still «ahora».
        if start > now { return start.timeIntervalSince(now) < 60 }
        return now < start.addingTimeInterval(15 * 60)
    }

    /// A task dropped on the own block in progress: it joins the block without asking and becomes the active task;
    /// the block's session starts if it is not running (ending another open one through «Terminar y cambiar»).
    func focusDrop(_ id: String, inBlock event: CalendarEvent) {
        var list = state.blockTasks[event.eventID] ?? []
        if list.isEmpty, let linked = OrganizerPlan.taskID(url: event.url) { list.append(BlockTask(taskID: linked, minutes: 0)) }
        if !list.contains(where: { $0.taskID == id }) { list.append(BlockTask(taskID: id, minutes: 0)) }
        state.blockTasks[event.eventID] = list; noteBlockDay(event.eventID); saveState()
        if let session = openSession, sessionBlock(session) == event.eventID {
            stillHere()
            // Its session paused: dropping a task means working on it now.
            if session.phase == "paused" {
                do { try runtime.commands.resume() } catch { shell?.notify(error.localizedDescription); render(); return }
            }
            switchFocus(to: id); return
        }
        render()
        startBlock(event, focus: id)
    }

    /// A task dropped on the hour now without a block: a one-hour block from this minute, started at once without
    /// blocking the main thread on Google.
    func focusDrop(_ id: String, now start: Date) {
        guard let item = tasks.item(id: id), canPlan else { return }
        let from = dropStart(start), end = dropEnd(from)
        focusDrop(tasks: [id], title: item.title, start: from, end: end)
    }

    /// Creates a block from `start` to `end` with all chosen tasks and starts its session at once without blocking
    /// the main thread on Google. Returns true when accepted/queued.
    @discardableResult func focusDrop(tasks ids: [String], title: String, start: Date, end: Date) -> Bool {
        guard canPlan else { return false }
        let from = dropStart(start)
        let blockEnd = max(from.addingTimeInterval(900), end)
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmed.isEmpty ? automaticBlockName(for: ids) : trimmed
        var fields = CalendarEvent(calendarID: runtime.calendar.settings.destination, title: finalTitle,
                                   start: CalendarDates.text(from), end: CalendarDates.text(blockEnd))
        fields.url = ids.first.map(OrganizerPlan.blockURL) ?? ""
        do {
            var created: CalendarEvent?
            let token = UUID()
            var shownID: String?, step: UUID?
            if let shown = try runtime.calendar.createInBackground(fields, kind: "deep", done: { [weak self] error in
                guard let self else { return }
                if let shownID {
                    if error != nil {
                        blockWrites[shownID] = nil; googleCache.removeAll { $0.eventID == shownID }
                        if state.blockTasks.removeValue(forKey: shownID) != nil { state.blockDays.removeValue(forKey: shownID); saveState() }
                    } else {
                        let realID = runtime.calendar.currentID(shownID)
                        if realID != shownID, let carried = state.blockTasks.removeValue(forKey: shownID) {
                            state.blockTasks[realID] = carried
                            state.blockDays.removeValue(forKey: shownID); noteBlockDay(realID, start: from); saveState()
                        }
                        settleWrite(shownID, token: token, error: nil)
                    }
                }
                render()
                if let error { shell?.dropUndo(step); shell?.notify(error.localizedDescription) }
            }) {
                shownID = shown.eventID; keepShown(shown)
                blockWrites[shown.eventID] = (token, .pending)
                created = shown
                render()
            } else {
                try coalescingRenders {
                    created = try runtime.calendar.create(title: finalTitle, start: fields.start, end: fields.end, kind: "deep", url: fields.url)
                    render()
                }
            }
            guard let event = created else { return false }
            step = shell?.blockUndo("Un bloque ya empezado se borra desde el calendario.")
            if !ids.isEmpty {
                state.blockTasks[event.eventID] = ids.map { BlockTask(taskID: $0, minutes: 0) }
                noteBlockDay(event.eventID, start: from); saveState()
            }
            startBlock(event, focus: ids.first)
            return true
        } catch { shell?.notify(error.localizedDescription); return false }
    }

    /// The local day of a block holding tasks, so the day log finds its outcomes whatever the calendar shows.
    func noteBlockDay(_ id: String, start: Date? = nil) {
        guard let start = start ?? (event(id) ?? knownEvents.first { $0.eventID == id }).flatMap({ CalendarDates.parse($0.start) }) else { return }
        state.blockDays[id] = RoutineDays.key(start, calendar)
    }

    // MARK: Stop

    /// A task done (or «En revisión»): it stops being the active one and its outcome in the open session's block is
    /// «Completado». The session keeps running.
    func stopFocus(_ id: String) {
        // One that repeats is done again another day.
        if state.tasksDone[id] == nil || tasks.item(id: id)?.repeats != nil { state.tasksDone[id] = now() }
        if let session = openSession {
            if focusTask(session.id) == id { switchFocus(to: nil) }
            if let block = sessionBlock(session), var list = state.blockTasks[block], let index = list.firstIndex(where: { $0.taskID == id }),
               list[index].outcome != PlannerBlockTask.Outcome.complete.rawValue {
                list[index].outcome = PlannerBlockTask.Outcome.complete.rawValue
                state.blockTasks[block] = list; noteBlockDay(block)
            }
        }
        saveState(); render(); scheduleLog()
    }

    /// Done in the origin, or Notion's «En revisión».
    static func finished(_ item: TaskItem) -> Bool {
        item.completed || item.status.map { OrganizerDeadlines.folded($0).trimmingCharacters(in: .whitespaces) == "en revision" } == true
    }

    /// After each refresh: the active task done elsewhere stops; a task of today's list or worked today that is now
    /// done (or «En revisión») takes its done time (the origin's, else now); a task reopened forgets it.
    func followFinished() {
        if let id = activeTask, let item = tasks.item(id: id), Self.finished(item) { stopFocus(id) }
        var changed = false
        for (id, _) in state.tasksDone { if let item = tasks.item(id: id), !Self.finished(item), tasks.wentOn(id) == nil { state.tasksDone[id] = nil; changed = true } }
        // Reopened in its origin (not by a completion still on its way): no block counts it done any more, so every
        // surface shows it open and its check completes it again.
        let completing = Set(tasks.units.flatMap { unit in
            unit.writes.filter { $0.state == .pending && $0.change == .complete }.map(\.taskID)
        })
        for (block, list) in state.blockTasks {
            var list = list, touched = false
            for index in list.indices where list[index].outcome == PlannerBlockTask.Outcome.complete.rawValue {
                let id = list[index].taskID
                guard let item = tasks.item(id: id), !Self.finished(item), !completing.contains(id), tasks.wentOn(id) == nil else { continue }
                list[index].outcome = nil; touched = true
            }
            if touched { state.blockTasks[block] = list; changed = true }
        }
        // One made in a block that its list refused with the app closed, or taken back then: there is no such task.
        let never = Set(tasks.units.filter { [.failed, .expired, .undone].contains($0.status) }.flatMap(\.writes).compactMap { write -> String? in
            if case .create = write.change, tasks.item(id: write.taskID) == nil { write.taskID } else { nil }
        })
        for (block, list) in state.blockTasks where list.contains(where: { never.contains($0.taskID) }) {
            let left = list.filter { !never.contains($0.taskID) }
            leaveFocus(of: never, in: block); state.blockTasks[block] = left.isEmpty ? nil : left; changed = true
        }
        let today = calendar.startOfDay(for: now())
        let worked = taskTimes(in: DateInterval(start: today, end: now().addingTimeInterval(1))).tasks.keys
        let listed = todayColumn()?.order ?? []
        for id in Set(worked).union(listed) where state.tasksDone[id] == nil {
            guard let item = tasks.item(id: id), Self.finished(item) else { continue }
            state.tasksDone[id] = item.completedAt.flatMap(OriginTime.instant) ?? now(); changed = true
        }
        if changed { saveState() }
        scheduleLog()
    }

    // MARK: Real time

    /// `spans`: the stretches worked on the task (they meet the block's distraction for the task's share of it).
    struct TaskTime { var seconds: TimeInterval = 0; var sessions = Set<String>(); var first: Date?; var spans: [DateInterval] = [] }

    /// Real time per task inside `range`: each switch's span meets the session's worked segments (pauses out).
    /// A session without switches counts whole for the task it was started from. `block` keeps one block's sessions.
    func taskTimes(in range: DateInterval, block: String? = nil) -> (tasks: [String: TaskTime], focus: TimeInterval) {
        var times: [String: TaskTime] = [:], focus: TimeInterval = 0
        let now = now()
        var seen = Set<String>()
        let records = (runtime.sessions.snapshot().active.map { [$0] } ?? []) + runtime.sessions.records()
        for record in records where seen.insert(record.id).inserted {
            guard let start = CalendarDates.parse(record.startedAt) else { continue }
            if let block, sessionBlock(record) != block { continue }
            let running = record.endedAt == nil && ["running", "paused"].contains(record.phase)
            let end = running ? now : (record.endedAt ?? record.checkpointAt).flatMap(CalendarDates.parse) ?? start
            let worked = OrganizerPlan.worked(record, start: start, end: max(start, end), now: now).compactMap { $0.intersection(with: range) }
            focus += worked.reduce(0) { $0 + $1.duration }
            var spans: [(String, DateInterval)] = []
            if let switches = state.focusSwitches[record.id], !switches.isEmpty {
                for (index, change) in switches.enumerated() {
                    guard let task = change.taskID else { continue }
                    let until = index + 1 < switches.count ? switches[index + 1].at : .distantFuture
                    if until > change.at { spans.append((task, DateInterval(start: change.at, end: until))) }
                }
            } else if let task = state.sessionTasks[record.id] {
                spans.append((task, DateInterval(start: .distantPast, end: .distantFuture)))
            }
            for (task, span) in spans {
                for part in worked {
                    guard let shared = part.intersection(with: span), shared.duration > 0 else { continue }
                    times[task, default: TaskTime()].seconds += shared.duration
                    times[task]!.sessions.insert(record.id)
                    times[task]!.first = min(times[task]!.first ?? shared.start, shared.start)
                    times[task]!.spans.append(shared)
                }
            }
        }
        return (times, focus)
    }

    /// «Tareas del bloque» with the active task marked.
    func focusRows(_ id: String, _ rows: [PlannerBlockTask]) -> [PlannerBlockTask] {
        guard !rows.isEmpty else { return rows }
        let open = openSession.flatMap { sessionBlock($0) == id ? $0 : nil }
        let active = open.flatMap { focusTask($0.id) }
        return rows.map { row in var row = row; row.active = row.id == active; return row }
    }

    // MARK: Day log

    /// The log of one day: every task of that day's list and every task worked, done or closed that day.
    func dayLog(_ dayStart: Date, list: GestorDay?) -> [String: Any]? {
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return nil }
        let range = DateInterval(start: dayStart, end: dayEnd), key = RoutineDays.key(dayStart, calendar)
        let (times, focus) = taskTimes(in: range)
        var refs: [String: GestorDay.TaskRef] = [:], titles: [String: String] = [:], estimates: [String: Int] = [:]
        var order: [String] = [], inList = Set<String>()
        func add(_ id: String) { if !order.contains(id) { order.append(id) } }
        for item in list?.items ?? [] {
            let id = gestorTask(item.task)?.id ?? "gestor:" + item.task.key
            guard !inList.contains(id) else { continue }
            inList.insert(id); add(id)
            refs[id] = item.task; titles[id] = item.title
            if let minutes = item.estimateMinutes { estimates[id] = minutes }
        }
        // Outcomes of the blocks of that day.
        var missed = Set<String>(), closed = Set<String>()
        // The block's day as noted when its tasks changed; for older entries, the calendar as shown.
        for (blockID, list) in state.blockTasks {
            let shown = reading.events.first { $0.eventID == blockID }.flatMap { CalendarDates.parse($0.start) }.map { RoutineDays.key($0, calendar) }
            guard (state.blockDays[blockID] ?? shown) == key else { continue }
            for entry in list {
                if entry.outcome == PlannerBlockTask.Outcome.missed.rawValue { missed.insert(entry.taskID); add(entry.taskID) }
                if entry.outcome == PlannerBlockTask.Outcome.complete.rawValue { closed.insert(entry.taskID) }
            }
        }
        for id in times.keys.sorted(by: { (times[$0]?.first ?? .distantPast) < (times[$1]?.first ?? .distantPast) }) { add(id) }
        for (id, at) in state.tasksDone where range.contains(at) { add(id) }
        let stamp = Self.stamp(calendar)
        var entries: [[String: Any]] = []
        for id in order {
            let item = tasks.item(id: id), time = times[id]
            guard item != nil || refs[id] != nil else { continue }
            var entry: [String: Any] = ["task": (refs[id] ?? Self.ref(item!)).json, "title": item?.title ?? titles[id] ?? "Tarea", "inToday": inList.contains(id)]
            if let project = item?.project, !project.isEmpty { entry["project"] = project }
            entry["estimateMinutes"] = (estimates[id] ?? item?.estimateMinutes).map { $0 as Any } ?? NSNull()
            let real = Int(((time?.seconds ?? 0) / 60).rounded())
            entry["realMinutes"] = real
            entry["sessions"] = time?.sessions.count ?? 0
            entry["firstStartedAt"] = time?.first.map { stamp.string(from: $0) as Any } ?? NSNull()
            // Done that day: Deep Work saw it (checkbox, «Completado», a refresh), or the origin's completion time.
            let doneAt = state.tasksDone[id].flatMap { range.contains($0) ? $0 : nil }
                ?? item.flatMap { $0.completed ? $0.completedAt.flatMap(OriginTime.instant) : nil }.flatMap { range.contains($0) ? $0 : nil }
            let done = doneAt != nil || closed.contains(id) && item.map(Self.finished) == true
            entry["doneAt"] = doneAt.map { stamp.string(from: $0) as Any } ?? NSNull()
            entry["outcome"] = done ? "hecha" : missed.contains(id) ? "no hecha" : real > 0 || (time?.seconds ?? 0) > 0 ? "parcial" : "sin tocar"
            entries.append(entry)
        }
        guard !entries.isEmpty || focus >= 60 else { return nil }
        return ["schema": "deep-work.log/1", "day": key, "todayRevision": list.map { $0.revision as Any } ?? NSNull(),
                "focusMinutes": Int((focus / 60).rounded()), "tasks": entries]
    }

    static func ref(_ item: TaskItem) -> GestorDay.TaskRef {
        switch item.origin {
        case .todoist: GestorDay.TaskRef(origin: "todoist", workspace: nil, originID: item.originID)
        case .reminders: GestorDay.TaskRef(origin: "reminders", workspace: nil, originID: item.originID)
        case let .notion(workspace, _): GestorDay.TaskRef(origin: "notion", workspace: workspace.isEmpty ? nil : workspace, originID: item.originID)
        }
    }

    static func stamp(_ calendar: Calendar) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = calendar.timeZone
        return formatter
    }

    private static let logs = DispatchQueue(label: "deep-work.organizer.day-log", qos: .utility)

    /// Coalesced: the first event waits `logDelay` and every event in between rides along (≤ 1 write per delay).
    /// Each event notes its own day: one just before midnight still rewrites that day's log after it.
    func scheduleLog() {
        guard let root = services.planFolder else { return }
        logDays.insert(calendar.startOfDay(for: now()))
        guard !logPending else { return }
        logPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + logDelay) { [weak self] in
            guard let self else { return }
            logPending = false
            let days = logDays.sorted(); logDays = []
            for day in days {
                let key = RoutineDays.key(day, calendar)
                if gestorToday?.day == key { writeLog(day, list: gestorToday); continue }
                let folder = GestorFolder(root: root)
                Task { [weak self] in
                    let list = await Task.detached { try? folder.list(day: key)?.get() }.value
                    self?.writeLog(day, list: list)
                }
            }
        }
    }

    /// Builds the day's log here and writes it on a serial queue, atomically, only under the plan folder; nothing
    /// without the folder, nothing when the day has nothing to say or nothing changed since the last write.
    func writeLog(_ day: Date, list: GestorDay?) {
        guard let root = services.planFolder, var log = dayLog(day, list: list.flatMap { $0.day == RoutineDays.key(day, calendar) ? $0 : nil }) else { return }
        let key = RoutineDays.key(day, calendar)
        guard let body = try? JSONSerialization.data(withJSONObject: log, options: [.sortedKeys]), lastLog[key] != body else { return }
        lastLog[key] = body
        if lastLog.count > 7 {
            for stale in lastLog.keys.sorted().dropLast(7) { lastLog.removeValue(forKey: stale) }
        }
        log["generatedAt"] = Self.stamp(calendar).string(from: now())
        guard let data = try? JSONSerialization.data(withJSONObject: log, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return }
        logWrites += 1
        let folder = GestorFolder(root: root)
        Self.logs.async {
            do { try folder.writeLog(data, day: key) } catch { NSLog("Deep Work: no se pudo escribir registro-%@.json: %@", key, String(describing: error)) }
        }
    }

    /// At start: yesterday's log written again with what this Mac knows (if it has anything).
    func rewriteYesterday() async {
        guard let root = services.planFolder, let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now())) else { return }
        let key = RoutineDays.key(yesterday, calendar), folder = GestorFolder(root: root)
        let list = await Task.detached { try? folder.list(day: key)?.get() }.value
        writeLog(yesterday, list: list)
    }

    /// Waits for pending writes (tests).
    static func flushLogs() { logs.sync {} }
}
