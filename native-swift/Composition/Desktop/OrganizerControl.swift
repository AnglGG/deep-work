import Foundation
import Sessions
import CalendarDomain
import TasksDomain
import RoutinesDomain

/// The local control channel (T3) starts focus the way a task dropped on «ahora» does: a block from this minute and
/// its session, the task (if any) active in it so its real time lands in the day log. Nothing here asks: an open session
/// is refused instead of offering «Terminar y cambiar».
extension DesktopOrganizer: FocusControlOrganizer {
    func controlStart(minutes: Int, objective: String, kind: String, taskID: String?) throws {
        guard runtime.sessions.snapshot().active == nil else { throw FocusControlFailure.busy }
        let task = try taskID.map { id -> TaskItem in
            guard let item = tasks.item(id: id) else { throw FocusControlFailure.unknownTask }
            return item
        }
        let from = calendar.date(bySetting: .second, value: 0, of: now()).map { $0 > now() ? $0.addingTimeInterval(-60) : $0 } ?? now()
        var created: CalendarEvent?
        try coalescingRenders {
            created = try runtime.calendar.create(title: objective, start: CalendarDates.text(from),
                end: CalendarDates.text(from.addingTimeInterval(TimeInterval(minutes * 60))), kind: kind,
                url: task.map { OrganizerPlan.blockURL(taskID: $0.id) } ?? "")
            render()
        }
        guard let event = created else { return }
        if let task {
            state.blockTasks[event.eventID] = [BlockTask(taskID: task.id, minutes: minutes)]
            noteBlockDay(event.eventID, start: from); saveState()
        }
        startBlock(event, focus: task?.id, objective: objective)
    }

    func controlTasks() -> [FocusTask] {
        let today = RoutineDays.key(now(), calendar)
        let open = tasks.items.filter { !$0.completed }.map { controlValue($0, today: today) }
        return Array((open.filter(\.today) + open.filter { !$0.today }).prefix(120))
    }

    func controlTask(id: String) -> FocusTask? {
        tasks.item(id: id).map { controlValue($0, today: RoutineDays.key(now(), calendar)) }
    }

    func controlSessionTasks(_ sessionID: String) -> [FocusTask] {
        var ids: [String] = []
        for id in [state.sessionTasks[sessionID]] + (state.focusSwitches[sessionID] ?? []).map(\.taskID) {
            if let id, !ids.contains(id) { ids.append(id) }
        }
        return ids.compactMap(controlTask(id:))
    }

    func controlCurrentTask(_ sessionID: String) -> FocusTask? { focusTask(sessionID).flatMap(controlTask(id:)) }

    func controlLinkActive(_ taskID: String) { linkActiveSession(taskID) }

    private func controlValue(_ item: TaskItem, today: String) -> FocusTask {
        var origin = "todoist", workspace: String?
        if case .notion(let name, _) = item.origin { origin = "notion"; workspace = name }
        return FocusTask(id: item.id, title: item.title, project: item.project, origin: origin, workspace: workspace,
                         originID: item.originID, url: item.url, estimateMinutes: item.estimateMinutes,
                         today: item.due.map { $0.date <= today } ?? false)
    }
}
