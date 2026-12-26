import Foundation
import Sessions
import CalendarDomain
import TasksDomain
import RoutinesDomain

/// The local control channel (T3) starts focus the way a task dropped on «ahora» does: a block from this minute and
/// its session, the task (if any) active in it so its real time lands in the day log. Nothing here asks: an open session
/// is refused instead of offering «Terminar y cambiar».
extension DesktopOrganizer: FocusControlOrganizer {
    func controlStart(minutes: Int, objective: String, kind: String, taskIDs: [String]) throws {
        guard runtime.sessions.snapshot().active == nil else { throw FocusControlFailure.busy }
        guard taskIDs.allSatisfy({ tasks.item(id: $0)?.completed == false }) else { throw FocusControlFailure.unknownTask }
        if let block = currentBlock(containing: taskIDs) {
            startBlock(block, focus: taskIDs.first)
            return
        }
        let title = objective.isEmpty ? automaticBlockName(for: taskIDs) : objective
        let from = calendar.date(bySetting: .second, value: 0, of: now()).map { $0 > now() ? $0.addingTimeInterval(-60) : $0 } ?? now()
        var created: CalendarEvent?
        try coalescingRenders {
            created = try runtime.calendar.create(title: title, start: CalendarDates.text(from),
                end: CalendarDates.text(from.addingTimeInterval(TimeInterval(minutes * 60))), kind: kind,
                url: taskIDs.first.map(OrganizerPlan.blockURL) ?? "")
            render()
        }
        guard let event = created else { return }
        // Started from outside the app: ⌘Z does not go past it to what was done here before.
        shell?.forgetUndo()
        if !taskIDs.isEmpty {
            state.blockTasks[event.eventID] = taskIDs.map { BlockTask(taskID: $0, minutes: taskIDs.count == 1 ? minutes : 0) }
            noteBlockDay(event.eventID, start: from); saveState()
        }
        startBlock(event, focus: taskIDs.first, objective: title)
    }

    func controlBlockTasks() -> [FocusTask] {
        guard let block = runningBlock else { return [] }
        return checklist(block).compactMap(controlTask(id:))
    }

    /// Gestor's list for today first, in its order; then the rest due today or overdue; then everything else.
    func controlTasks() -> [FocusTask] {
        let today = RoutineDays.key(now(), calendar), planned = todayColumn()?.order ?? []
        let open = tasks.items.filter { !$0.completed }.map { controlValue($0, today: today, planned: planned) }
        let first = planned.compactMap { id in open.first { $0.id == id } }, rest = open.filter { !planned.contains($0.id) }
        return Array((first + rest.filter(\.today) + rest.filter { !$0.today }).prefix(120))
    }

    func controlSync() async -> FocusSync {
        // Before start() has loaded the origins there is nothing to read (and that first read must not be skipped);
        // a read under way may have asked the origins before the change the caller is after: let it end, then read.
        while !ready || refreshing || tasks.refreshedAt == nil { try? await Task.sleep(nanoseconds: 50_000_000) }
        await refresh()
        let errors = tasks.sourceErrors
        let origins = (services.origins ?? []).map { origin -> FocusSync.Origin in
            if let off = origin.off { return FocusSync.Origin(name: origin.name, status: "off", note: off) }
            if let key = origin.cursorKey, let reason = errors[key] { return FocusSync.Origin(name: origin.name, status: "error", note: reason) }
            return FocusSync.Origin(name: origin.name, status: "ok", note: nil)
        }
        return FocusSync(syncedAt: ISO8601DateFormatter().string(from: now()), tasks: tasks.items.filter { !$0.completed }.count,
                         origins: origins, localError: tasks.persistError ?? tasks.loadError)
    }

    func controlTask(id: String) -> FocusTask? {
        tasks.item(id: id).map { controlValue($0, today: RoutineDays.key(now(), calendar), planned: todayColumn()?.order ?? []) }
    }

    func controlSessionTasks(_ sessionID: String) -> [FocusTask] {
        var ids: [String] = []
        for id in [state.sessionTasks[sessionID]] + (state.focusSwitches[sessionID] ?? []).map(\.taskID) {
            if let id, !ids.contains(id) { ids.append(id) }
        }
        return ids.compactMap(controlTask(id:))
    }

    func controlCurrentTask(_ sessionID: String) -> FocusTask? { focusTask(sessionID).flatMap(controlTask(id:)) }

    private func controlValue(_ item: TaskItem, today: String, planned: [String]) -> FocusTask {
        var origin = "todoist", workspace: String?
        if case .notion(let name, _) = item.origin { origin = "notion"; workspace = name }
        if item.origin == .reminders { origin = "reminders" }
        return FocusTask(id: item.id, title: item.title, project: item.project, origin: origin, workspace: workspace,
                         originID: item.originID, url: item.url, estimateMinutes: item.estimateMinutes,
                         today: planned.contains(item.id) || item.due.map { $0.date <= today } ?? false)
    }
}
