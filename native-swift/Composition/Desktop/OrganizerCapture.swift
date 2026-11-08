import AppKit
import TasksDomain
import RoutinesDomain
import CaptureDomain
import CaptureUI

/// ⌘K inside the window and ⌥Space anywhere: one CapturePanel whose answers go through the same paths as the
/// window (task engine, routines, the AI panel, «Cerrar el día»).
extension DesktopOrganizer {
    static let todoistDestination = "todoist"

    func connectCapture() {
        capture.onCreateTask = { [weak self] in self?.createTask($0) }
        capture.onCreateRoutine = { [weak self] in self?.createRoutine($0) }
        capture.onOpenResult = { [weak self] in self?.openResult($0) }
        capture.onAsk = { [weak self] question in self?.showWindow(); self?.openFlow(.question, ask: question) }
        capture.onCloseDay = { [weak self] in self?.showWindow(); self?.openCloseDay() }
    }

    func captureContext() -> CaptureContext {
        let destination = services.createIn.map { CaptureDestination(id: Self.todoistDestination, label: $0.label) }
            ?? CaptureDestination(id: "", label: "Sin origen conectado")
        return CaptureContext(now: now(), calendar: calendar, projects: [], defaultDestination: destination)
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
        capture.closeDayAvailable = state.closeDay.open
        presentCapture(capture)
    }

    func createTask(_ task: CaptureTask) {
        guard let destination = services.createIn else { shell?.notify("Conecta Todoist o Notion en Ajustes para crear tareas."); return }
        let due = task.day.map { TaskDue(date: $0, time: task.time) }
        write(TaskWriteUnit(title: task.title, writes: [TaskWrite(.create(title: task.title, due: due, origin: destination.origin, parent: nil))]),
              notice: "Creada en \(destination.label).")
    }

    func createRoutine(_ draft: RoutineDraft) {
        do {
            let undo = try routines.add(draft).undo
            render()
            shell?.offerUndo("Rutina «\(draft.title)» creada.") { [weak self] in try self?.routines.undo(undo); self?.render() }
        } catch { shell?.notify("No se pudo guardar la rutina.") }
    }

    /// A search result: the window comes forward, the planner goes to the task's day and the column to its tab.
    func openResult(_ row: CaptureRow) {
        showWindow()
        shell?.navigate(.calendar)
        guard let item = tasks.item(id: row.id) else { return }
        let today = RoutineDays.key(now(), calendar), tomorrow = RoutineDays.key(calendar.date(byAdding: .day, value: 1, to: now())!, calendar)
        if let due = item.due?.date, let day = RoutineDays.date(due, calendar) {
            anchor = day; mode = .day
            Task { await readUsage(); render() }
            if due <= today { screen.column.select(.today) } else if due == tomorrow { screen.column.select(.tomorrow) }
        } else { screen.column.select(.inbox) }
        render()
    }
}
