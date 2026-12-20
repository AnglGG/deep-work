import Foundation
import CalendarDomain
import TasksDomain
import PlannerUI

/// The block card's one list. «+ Añadir tarea» puts the tasks picked in the block's checklist (`blockTasks`, as a drop
/// does), and «Hecha» in the picker also completes them in their origin, all under one «Deshacer». Older blocks may
/// still carry «Tareas hechas» lines in their Google description («• Título — deepwork-task:id»): the card lists them
/// as done rows, and unchecking one reopens the task and takes its line out.
extension DesktopOrganizer {
    static let doneHeader = "Tareas hechas:", doneMarker = "deepwork-task:"

    struct DoneTask: Equatable { var id: String, title: String }
    /// The tasks noted in a description.
    static func doneTasks(_ notes: String) -> [DoneTask] {
        notes.components(separatedBy: "\n").compactMap { line in
            guard let marker = line.range(of: doneMarker) else { return nil }
            let id = line[marker.upperBound...].trimmingCharacters(in: .whitespaces)
            var title = String(line[..<marker.lowerBound]).trimmingCharacters(in: .whitespaces)
            if title.hasPrefix("•") { title = String(title.dropFirst()).trimmingCharacters(in: .whitespaces) }
            if title.hasSuffix("—") { title = String(title.dropLast()).trimmingCharacters(in: .whitespaces) }
            return id.isEmpty ? nil : DoneTask(id: id, title: title)
        }
    }

    /// The description without its «Tareas hechas» lines (what the card shows as the description).
    static func notesWithoutDoneTasks(_ notes: String) -> String {
        notes.components(separatedBy: "\n").filter { !$0.contains(doneMarker) && $0.trimmingCharacters(in: .whitespaces) != doneHeader }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// The description with `tasks` added under «Tareas hechas:» (the heading once; a task already there is skipped).
    static func notes(_ notes: String, adding tasks: [DoneTask]) -> String {
        let present = Set(doneTasks(notes).map(\.id)), new = tasks.filter { !present.contains($0.id) }
        guard !new.isEmpty else { return notes }
        var text = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.components(separatedBy: "\n").contains(where: { $0.trimmingCharacters(in: .whitespaces) == doneHeader }) {
            text += (text.isEmpty ? "" : "\n\n") + doneHeader
        }
        return text + new.map { "\n• " + $0.title.replacingOccurrences(of: "\n", with: " ") + " — " + doneMarker + $0.id }.joined()
    }

    func connectDoneTasks() {
        screen.planner.onAddTasks = { [weak self] id in self?.chooseDoneTasks(id) }
    }

    /// The description without the «Tareas hechas» line of `id` (the heading goes with its last line).
    static func notes(_ notes: String, removing id: String) -> String {
        var lines = notes.components(separatedBy: "\n").filter { line in
            guard let marker = line.range(of: doneMarker) else { return true }
            return line[marker.upperBound...].trimmingCharacters(in: .whitespaces) != id
        }
        if !lines.contains(where: { $0.contains(doneMarker) }) { lines.removeAll { $0.trimmingCharacters(in: .whitespaces) == doneHeader } }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Unchecking a row that only exists as an old «Tareas hechas» line: the task reopens and the line leaves.
    func reopenNoted(block id: String, task: String) {
        if tasks.item(id: task)?.completed == true { complete(task) }
        guard let event = event(id), Self.doneTasks(event.notes).contains(where: { $0.id == task }) else { return }
        var fields = event; fields.notes = Self.notes(event.notes, removing: task)
        do { try runtime.calendar.update(event, to: fields, scope: .this); render() } catch { shell?.notify(error.localizedDescription) }
    }

    /// Open tasks not yet in the block, by day (overdue and today first), those without a day last.
    func chooseDoneTasks(_ id: String) {
        guard let event = event(id), event.ownedEditable else { return }
        let present = Set(Self.doneTasks(event.notes).map(\.id) + checklist(event))
        let open = tasks.items.filter { !$0.completed && !present.contains($0.id) }.sorted { a, b in
            (a.due == nil ? 1 : 0, a.due?.date ?? "", a.title) < (b.due == nil ? 1 : 0, b.due?.date ?? "", b.title)
        }
        screen.planner.showTaskPicker(id, choices: open.compactMap { linkedTask($0.id) }) { [weak self] picks in self?.addDoneTasks(id, picks) }
    }

    func addDoneTasks(_ id: String, _ picks: [PlannerTaskPick]) {
        guard let event = event(id), !picks.isEmpty else { return }
        // Into the block's checklist (local, as a drop): nothing is written to Google for it.
        let before = state.blockTasks[id]
        var list = before ?? []
        if list.isEmpty, let linked = OrganizerPlan.taskID(url: event.url) { list.append(BlockTask(taskID: linked, minutes: 0)) }
        for pick in picks where tasks.item(id: pick.id) != nil && !list.contains(where: { $0.taskID == pick.id }) {
            list.append(BlockTask(taskID: pick.id, minutes: 0, outcome: pick.complete ? PlannerBlockTask.Outcome.complete.rawValue : nil))
        }
        state.blockTasks[id] = list; noteBlockDay(id); saveState(); render()
        let notice = picks.count == 1 ? "Tarea añadida al bloque." : "\(picks.count) tareas añadidas al bloque."
        let writes = picks.filter { $0.complete && tasks.item(id: $0.id)?.completed == false }.map { TaskWrite(.complete, taskID: $0.id) }
        // «Deshacer» is offered at once; the
        // completions join it when the origin answers (undone before that: they are reverted as soon as they land).
        let unit = TaskWriteUnit(title: "Tareas hechas", writes: writes), undoState = DoneUndo()
        offerUndo(notice) { [weak self] in
            guard let self else { return }
            self.state.blockTasks[id] = before; self.saveState(); self.render()
            undoState.undone = true
            if let stored = undoState.stored { Task { _ = await self.tasks.undo(unitID: stored) } }
        }
        guard !writes.isEmpty else { return }
        Task {
            let stored = await tasks.confirm(unit)
            render()
            guard let stored, stored.writes.contains(where: { $0.state == .applied || $0.state == .pending }) else { return }
            undoState.stored = stored.id
            if undoState.undone { _ = await tasks.undo(unitID: stored.id) }
        }
    }
}

/// What the shared «Deshacer» of «Tareas hechas» knows while the origin answers.
private final class DoneUndo { var undone = false; var stored: String? }
