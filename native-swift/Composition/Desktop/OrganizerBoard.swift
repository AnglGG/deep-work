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

    /// Dropped on a place of the board, or sent there from its menu. `day`: for «Con fecha».
    func placeTask(_ id: String, in bucket: TaskBucket, day: String?) {
        guard let item = tasks.item(id: id), !item.completed else { return }
        defer { render() }
        let name: String
        switch bucket {
        case .doing: name = "A En curso."
        case .next: name = "A Siguiente."
        case .waiting: name = "A Esperando."
        case .someday: name = "A Algún día."
        case .dated: name = ""
        }
        // Its board still calls it «En curso»: it goes back to what is to be done there.
        let started = TaskBucket.isStarted(status: item.status), reopened = started && bucket != .doing ? source(item.origin)?.openStatus(item.origin).map { [TaskChange.setStatus($0)] } ?? [] : []
        let leaving = [TaskLabels.waiting, TaskLabels.someday].filter(item.labels.contains).map { TaskChange.setLabel($0, add: false) }
        switch bucket {
        case .dated:
            guard let day else { return }
            let due = TaskDue(date: day, time: item.due?.time), changes = leaving + reopened + (due == item.due ? [] : [.setDue(due)])
            changes.isEmpty ? keepPlace(id, .later, "Con fecha.") : edit(id, changes, placed: .later)
        case .doing, .next:
            let kind: TaskPlacement.Kind = bucket == .doing ? .doing : .next, changes = leaving + reopened
            changes.isEmpty ? keepPlace(id, kind, name) : edit(id, changes, notice: name, placed: kind)
        case .waiting, .someday:
            let label = bucket == .waiting ? TaskLabels.waiting : TaskLabels.someday
            guard keepsLabel(label, item.origin) else {
                let kind: TaskPlacement.Kind = bucket == .waiting ? .waiting : .someday, changes = leaving + reopened
                changes.isEmpty ? keepPlace(id, kind, name) : edit(id, changes, notice: name, placed: kind)
                return
            }
            // A day ahead stays with one that waits: it is when to ask again, or when it is due.
            let keepsDay = item.due == nil || bucket == .waiting && item.due!.date > RoutineDays.key(now(), calendar)
            edit(id, leaving.filter { $0 != .setLabel(label, add: false) } + (keepsDay ? [] : [.setDue(nil)]) + [.setLabel(label, add: true)], placed: .later)
        }
    }
    private func keepPlace(_ id: String, _ kind: TaskPlacement.Kind, _ notice: String) {
        let back = place(id, kind)
        offerUndo(notice) { back() }
    }
    /// Whether its origin has where to say it: a Notion board without that status and Recordatorios do not.
    func keepsLabel(_ label: String, _ origin: TaskOrigin) -> Bool { source(origin)?.keepsLabel(label, origin) ?? true }
}
