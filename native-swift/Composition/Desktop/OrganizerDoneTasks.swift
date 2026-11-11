import Foundation
import CalendarDomain
import TasksDomain
import PlannerUI

/// «Tareas hechas» of a block: the tasks done in its time, kept in the Google event's description (one line each,
/// «• Título — deepwork-task:id», under «Tareas hechas:») so they stay with the block and can be counted later. Picking
/// them can also complete them in their origin («Hecha»), all under one «Deshacer».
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
    static let workHeader = "Trabajo hecho:"
    /// The lines under «Trabajo hecho:» (up to a blank line or another heading), without their «• ».
    static func work(_ notes: String) -> [String] {
        let lines = notes.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let header = lines.firstIndex(of: workHeader) else { return [] }
        return lines[(header + 1)...].prefix { !$0.isEmpty && $0 != doneHeader }.map { line in
            line.hasPrefix("•") ? String(line.dropFirst()).trimmingCharacters(in: .whitespaces) : line
        }
    }
    /// The description with `lines` added at the end of «Trabajo hecho:» (the heading once, before «Tareas hechas»
    /// when there is one; a line already there is skipped).
    static func notes(_ notes: String, addingWork lines: [String]) -> String {
        var present = Set(work(notes))
        let new = lines.map { $0.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && present.insert($0).inserted }
        guard !new.isEmpty else { return notes }
        var text = notes.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
        if text == [""] { text = [] }
        let added = new.map { "• " + $0 }
        if let header = text.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == workHeader }) {
            var end = header + 1
            while end < text.count, case let line = text[end].trimmingCharacters(in: .whitespaces), !line.isEmpty, line != doneHeader { end += 1 }
            text.insert(contentsOf: added, at: end)
        } else if let done = text.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == doneHeader }) {
            text.insert(contentsOf: [workHeader] + added + [""], at: done)
        } else {
            text += (text.isEmpty ? [] : [""]) + [workHeader] + added
        }
        return text.joined(separator: "\n")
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

    /// Open tasks not yet in the block, by day (overdue and today first), those without a day last.
    func chooseDoneTasks(_ id: String) {
        guard let event = event(id), event.ownedEditable, !reading.stale else { return }
        let present = Set(Self.doneTasks(event.notes).map(\.id))
        let open = tasks.items.filter { !$0.completed && !present.contains($0.id) }.sorted { a, b in
            (a.due == nil ? 1 : 0, a.due?.date ?? "", a.title) < (b.due == nil ? 1 : 0, b.due?.date ?? "", b.title)
        }
        screen.planner.showTaskPicker(id, choices: open.compactMap { linkedTask($0.id) }) { [weak self] picks in self?.addDoneTasks(id, picks) }
    }

    func addDoneTasks(_ id: String, _ picks: [PlannerTaskPick]) {
        guard let event = event(id), !picks.isEmpty else { return }
        let done = picks.compactMap { pick in tasks.item(id: pick.id).map { DoneTask(id: pick.id, title: $0.title) } }
        var fields = event; fields.notes = Self.notes(event.notes, adding: done)
        do { try runtime.calendar.update(event, to: fields, scope: .this); render() }
        catch { shell?.notify(error.localizedDescription); return }
        let notice = done.count == 1 ? "Tarea apuntada en el bloque." : "\(done.count) tareas apuntadas en el bloque."
        let writes = picks.filter { $0.complete && tasks.item(id: $0.id)?.completed == false }.map { TaskWrite(.complete, taskID: $0.id) }
        // «Deshacer» is offered right after the calendar write, so no later calendar edit can take its place; the
        // completions join it when the origin answers (undone before that: they are reverted as soon as they land).
        let unit = TaskWriteUnit(title: "Tareas hechas", writes: writes), state = DoneUndo()
        shell?.offerUndo(notice) { [weak self] in
            try self?.runtime.calendar.undo(); self?.render()
            state.undone = true
            if let id = state.stored { Task { _ = await self?.tasks.undo(unitID: id) } }
        }
        guard !writes.isEmpty else { return }
        Task {
            let stored = await tasks.confirm(unit)
            render()
            guard let stored, stored.writes.contains(where: { $0.state == .applied || $0.state == .pending }) else { return }
            state.stored = stored.id
            if state.undone { _ = await tasks.undo(unitID: stored.id) }
        }
    }
}

/// What the shared «Deshacer» of «Tareas hechas» knows while the origin answers.
private final class DoneUndo { var undone = false; var stored: String? }
