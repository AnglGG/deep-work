import AppKit
import TasksDomain
import RoutinesDomain
import CaptureDomain
import CaptureUI
import AssistantUI

/// ⌘K inside the window and ⌥Space anywhere: one CapturePanel whose answers go through the same paths as the
/// window (task engine, routines, the AI panel, «Cerrar el día»).
extension DesktopOrganizer {
    func connectCapture() {
        capture.onCreateTask = { [weak self] in self?.createTask($0) }
        capture.onCreateRoutine = { [weak self] in self?.createRoutine($0) }
        capture.onOpenResult = { [weak self] in self?.openResult($0) }
        capture.onAsk = { [weak self] question in self?.showWindow(); self?.openFlow(.question, ask: question) }
        capture.onCloseDay = { [weak self] in self?.showWindow(); self?.openCloseDay() }
    }

    /// Capture destination id of an origin («todoist», «notion/<workspace>/<database>»).
    static func destinationID(_ origin: TaskOrigin) -> String {
        switch origin {
        case .todoist: "todoist"
        case let .notion(workspace, database): "notion/" + workspace + "/" + database
        }
    }

    /// The projects of the open tasks whose origin is connected, each pointing at that origin.
    func captureProjects() -> [CaptureProject] {
        var seen: Set<String> = [], projects: [CaptureProject] = []
        for item in tasks.items where !item.completed && !item.project.isEmpty && services.sources.contains(where: { $0.handles(item.origin) }) {
            let id = Self.destinationID(item.origin)
            guard seen.insert(item.project + "|" + id).inserted else { continue }
            projects.append(CaptureProject(name: item.project, destination: CaptureDestination(id: id, label: OrganizerText.source(origin: item.origin))))
        }
        return projects
    }

    /// Where a project's new tasks go: its origin; nil when no open task of a connected origin has that project.
    func destination(project: String?) -> OrganizerDestination? {
        guard let project else { return nil }
        return captureProjects().first { $0.name.compare(project, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            .flatMap { found in destination(id: found.destination.id) }
    }

    func destination(id: String) -> OrganizerDestination? {
        if let createIn = services.createIn, Self.destinationID(createIn.origin) == id { return createIn }
        return tasks.items.first { item in Self.destinationID(item.origin) == id && services.sources.contains { $0.handles(item.origin) } }
            .map { OrganizerDestination(origin: $0.origin, label: OrganizerText.source(origin: $0.origin)) }
    }

    func captureContext() -> CaptureContext {
        let destination = services.createIn.map { CaptureDestination(id: Self.destinationID($0.origin), label: $0.label) }
            ?? CaptureDestination(id: "", label: "Sin origen conectado")
        return CaptureContext(now: now(), calendar: calendar, projects: captureProjects(), defaultDestination: destination)
    }

    /// Search rows: open tasks with their origin and project.
    func captureRows() -> [CaptureRow] {
        tasks.items.filter { !$0.completed }.map { item in
            CaptureRow(id: item.id, title: item.title, detail: [OrganizerText.source(item), item.project].filter { !$0.isEmpty }.joined(separator: " · "))
        }
    }

    /// Refreshes what the panel knows and shows it (only the installed app presents; fixtures record the call).
    func openCapture() {
        capture.context = captureContext()
        capture.rows = captureRows()
        capture.closeDayAvailable = state.closeDay.available
        presentCapture(capture)
    }

    /// ⌘K «Crear tarea»: in the project's origin (or the default one) with its day and duration, one undo for all.
    func createTask(_ task: CaptureTask) {
        guard let destination = destination(id: task.destination.id) ?? services.createIn else {
            shell?.notify("Conecta Todoist o Notion en Ajustes para crear tareas."); return
        }
        Task {
            let (result, steps) = await createTask(title: task.title, due: task.day.map { TaskDue(date: $0, time: task.time) },
                origin: destination.origin, minutes: task.durationMinutes)
            render()
            if !Self.reached(result), case let .failed(reason) = result { shell?.notify(reason) }
            guard !steps.isEmpty else { return }
            shell?.offerUndo("Creada en \(destination.label).") { [weak self] in
                Task { await self?.undoUnits(steps) }
            }
        }
    }

    /// A new task in `origin`; its estimate follows in the next engine unit (the engine only writes tasks it
    /// knows). Both units are returned for undo, newest last.
    func createTask(title: String, due: TaskDue?, origin: TaskOrigin, minutes: Int?) async -> (ProposalItemResult, [OrganizerUndoStep]) {
        let create = TaskWrite(.create(title: title, due: due, origin: origin, parent: nil))
        let (result, steps) = await confirm(TaskWriteUnit(title: title, writes: [create]), source: OrganizerText.source(origin: origin))
        guard result == .applied, let minutes, let item = tasks.item(id: create.taskID) else { return (result, steps) }
        let (estimate, more) = await confirm(TaskWriteUnit(title: title, writes: [TaskWrite(.setEstimate(minutes), taskID: item.id)]), item)
        return (estimate, steps + more)
    }

    /// Undoes engine units, newest first.
    func undoUnits(_ steps: [OrganizerUndoStep]) async {
        for case let .unit(id) in steps.reversed() { _ = await tasks.undo(unitID: id) }
        render()
    }

    func createRoutine(_ draft: RoutineDraft) {
        do {
            let undo = try routines.add(draft).undo
            render()
            shell?.offerUndo("Rutina «\(draft.title)» creada.") { [weak self] in try self?.routines.undo(undo); self?.render() }
        } catch { shell?.notify("No se pudo guardar la rutina.") }
    }

    /// A search result: the window comes forward, the planner goes to the task's day and the column to its tab (a later day, Esperando or Algún día go to Todavía no).
    func openResult(_ row: CaptureRow) {
        showWindow()
        shell?.navigate(.calendar)
        guard let item = tasks.item(id: row.id) else { return }
        let today = RoutineDays.key(now(), calendar)
        if let due = item.due?.date, let day = RoutineDays.date(due, calendar) {
            anchor = day; mode = .day
            Task { await readUsage(); render() }
            screen.column.select(due <= today ? .now : .later)
        } else { screen.column.select(item.labels.contains(TaskLabels.someday) || item.labels.contains(TaskLabels.waiting) ? .later : .inbox) }
        render()
    }
}
