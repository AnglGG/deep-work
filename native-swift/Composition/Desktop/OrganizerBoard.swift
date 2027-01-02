import AppKit
import CalendarDomain
import PlannerUI
import RoutinesDomain
import Sessions
import TasksDomain
import TasksUI

/// What was worked on each task in the last month, and what it was counted from.
struct WorkedTasks {
    var minute: Int, records: Int, switches: [String: [FocusSwitch]], links: [String: String]
    var seconds: [String: TimeInterval] = [:], last: [String: Date] = [:]
}

/// «Tablero» and where each task stands. A task is «En curso» from the first time he works on it, or when its board or he says so. What an origin can keep
/// goes to it (a day, «Algún día», «Esperando»); «En curso», «Siguiente» and what it cannot keep stay here (`OrganizerState.placed`).
extension DesktopOrganizer {
    func connectBoard() {
        screen.onView = { [weak self] in self?.showBoard($0) }
        screen.column.onPlace = { [weak self] id, bucket, day in self?.coalescingRenders { self?.placeTask(id, in: bucket, day: day) } }
        screen.column.onEdit = { [weak self] id, changes in self?.coalescingRenders {
            guard let self else { return }
            // «Algún día» and «Esperando» from a row's menu, where its origin has no place for them.
            let label = changes.lazy.compactMap { change -> String? in if case let .setLabel(label, true) = change { label } else { nil } }.first
            if let label, let item = self.tasks.item(id: id), !self.keepsLabel(label, item.origin) { self.placeTask(id, in: label == TaskLabels.waiting ? .waiting : .someday, day: nil) }
            else { self.edit(id, changes) }
        } }
        screen.column.onPause = { [weak self] in self?.coalescingRenders {
            guard let self, let open = self.openSession, let block = self.sessionBlock(open) else { return }
            self.pauseBlock(block)
        } }
    }
    func showBoard(_ shown: Bool) {
        // Making up a block needs the day; nothing of it is lost by not leaving.
        guard shown != board, !(shown && composing != nil) else { screen.views.selectedSegment = board ? 1 : 0; return }
        board = shown
        if shown { screen.planner.closeDetail(); screen.column.showsFree = false }
        render()
    }
    /// The seconds of the one in progress, on its task.
    func tickBoard(_ open: SessionRecord) { if board { screen.column.clock = countdown(open)?.text(at: now()) ?? "" } }

    /// Counted again only when the work changes, and each minute of a session.
    func workedTasks(_ now: Date) -> WorkedTasks {
        let records = runtime.sessions.records().count, minute = openSession == nil ? -1 : Self.minute(now)
        if let kept = workedKept, kept.minute == minute, kept.records == records, kept.switches == state.focusSwitches, kept.links == state.sessionTasks { return kept }
        var worked = WorkedTasks(minute: minute, records: records, switches: state.focusSwitches, links: state.sessionTasks)
        for (id, time) in taskTimes(in: DateInterval(start: now.addingTimeInterval(-30 * 86400), end: now.addingTimeInterval(1))).tasks where time.seconds >= 60 {
            worked.seconds[id] = time.seconds; worked.last[id] = time.spans.map(\.end).max()
        }
        workedKept = worked; return worked
    }
    /// Where each task was put, which are started and what was worked on each.
    func placeTasks(_ context: inout TaskColumnContext, now: Date) {
        let worked = workedTasks(now)
        context.plans = planColumn(now)
        context.placed = state.placed.mapValues(\.kind)
        for (id, seconds) in worked.seconds { context.worked[id] = Int((seconds / 60).rounded()) }
        for (id, last) in worked.last where last > state.placed[id]?.at ?? .distantPast { context.started.insert(id) }
        for item in tasks.work where state.placed[item.id] == nil && !item.completed && TaskBucket.isStarted(status: item.status) { context.started.insert(item.id) }
    }

    /// Puts it there here, and gives how to put it back where it was.
    func place(_ id: String, _ kind: TaskPlacement.Kind) -> () -> Void {
        let before = state.placed[id]
        state.placed[id] = TaskPlacement(kind, at: now()); saveState()
        return { [weak self] in
            guard let self else { return }
            state.placed[id] = before; saveState(); render()
        }
    }

    /// What a new date does to where a task stands: a day ahead takes it there, and any takes it out of «Esperando» and «Algún día».
    func placement(for due: TaskDue?, of id: String) -> TaskPlacement.Kind? {
        due.map { $0.date > RoutineDays.key(now(), calendar) } ?? false || [.waiting, .someday].contains(state.placed[id]?.kind) ? .later : nil
    }
    /// The block in progress and where each task was put: all that says where one stands.
    func standing(_ now: Date) -> TaskColumnContext {
        var context = TaskColumnContext()
        context.today = todayColumn()
        if let open = openSession {
            context.activeID = focusTask(open.id)
            if let block = workBlock(open) { context.running = checklist(block) }
        }
        placeTasks(&context, now: now)
        return context
    }

    /// What putting it there writes in its origin, and what is kept here.
    func moving(_ item: TaskItem, to bucket: TaskBucket, day: String? = nil) -> (changes: [TaskChange], kind: TaskPlacement.Kind) {
        // Its board still calls it «En curso»: it goes back to what is to be done there.
        let reopened = TaskBucket.isStarted(status: item.status) && bucket != .doing ? source(item.origin)?.openStatus(item.origin).map { [TaskChange.setStatus($0)] } ?? [] : []
        let leaving = [TaskLabels.waiting, TaskLabels.someday].filter(item.labels.contains).map { TaskChange.setLabel($0, add: false) } + reopened
        switch bucket {
        case .doing: return (leaving, .doing)
        case .next: return (leaving, .next)
        case .dated:
            let due = day.map { TaskDue(date: $0, time: item.due?.time) } ?? item.due
            return (leaving + (due == item.due ? [] : [.setDue(due)]), .later)
        case .waiting, .someday:
            let label = bucket == .waiting ? TaskLabels.waiting : TaskLabels.someday
            guard keepsLabel(label, item.origin) else { return (leaving, bucket == .waiting ? .waiting : .someday) }
            // A day ahead stays with one that waits: it is when to ask again, or when it is due.
            let keepsDay = item.due == nil || bucket == .waiting && item.due!.date > RoutineDays.key(now(), calendar)
            return (leaving.filter { $0 != .setLabel(label, add: false) && !reopened.contains($0) } + (keepsDay ? [] : [.setDue(nil)]) + [.setLabel(label, add: true)], .later)
        }
    }

    /// Dropped on a place of the board, or sent there from its menu. `day`: for «Con fecha».
    func placeTask(_ id: String, in bucket: TaskBucket, day: String?) {
        guard let item = tasks.item(id: id), !item.completed else { return }
        defer { render() }
        if bucket == .dated, day == nil { return }
        // Put by hand among the others of later: it is no longer for that.
        if TaskBucket.later.contains(bucket), let plan = planColumn(now()).first(where: { $0.tasks.contains(id) }) { leavePlan(id, plan.id) }
        let (changes, kind) = moving(item, to: bucket, day: day)
        let name = "A \(TaskColumnView.name(bucket))."
        if changes.isEmpty { keepPlace(id, kind, name) }
        // Its origin says it by itself: «A Algún día en Todoist.»
        else { edit(id, changes, notice: kind == .later ? nil : name, placed: kind) }
    }
    private func keepPlace(_ id: String, _ kind: TaskPlacement.Kind, _ notice: String) {
        let back = place(id, kind)
        offerUndo(notice) { back() }
    }
    /// Whether its origin has where to say it: a Notion board without that status and Recordatorios do not.
    func keepsLabel(_ label: String, _ origin: TaskOrigin) -> Bool { source(origin)?.keepsLabel(label, origin) ?? true }
}
