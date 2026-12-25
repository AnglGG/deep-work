import Foundation
import CalendarDomain
import TasksDomain
import PlannerUI

/// The block card's one list. «+ Añadir tarea» puts the tasks picked in the block's checklist (`blockTasks`, as a drop
/// does); they start pending, and only a «Hecha» turned on by hand also completes one in its origin, all under one «Deshacer». Older blocks may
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

    /// All open tasks in the column's exact order (rest by priority), with «En «bloque» · Hoy 16:00» for tasks already in
    /// other blocks. Shared by both the block card's «+ Añadir tarea» picker and the block editor's inline task section.
    func blockTaskChoices(except blockID: String?, excluding present: Set<String> = []) -> [PlannerBlockDetail.Task] {
        var rank: [String: Int] = [:]
        for (index, id) in screen.column.orderedIDs.enumerated() where rank[id] == nil { rank[id] = index }
        func level(_ item: TaskItem) -> Int { (1...3).contains(item.priority) ? item.priority : 4 }
        func key(_ item: TaskItem) -> (Int, Int, Int, String, String) {
            (rank[item.id] ?? Int.max, level(item), item.due == nil ? 1 : 0, item.due?.date ?? "", item.title)
        }
        let open = tasks.items.filter { !$0.completed && $0.repeats != TaskRepeat.yearly && !present.contains($0.id) && !OrganizerDeadlines.isDeadline($0) }
            .sorted { key($0) < key($1) }
        let elsewhere = plannedElsewhere(except: blockID ?? "")
        return open.compactMap { item -> PlannerBlockDetail.Task? in
            guard var choice = linkedTask(item.id) else { return nil }
            choice.elsewhere = elsewhere[item.id]
            return choice
        }
    }

    /// Open tasks not yet in the block, by day (overdue and today first), those without a day last.
    func chooseDoneTasks(_ id: String) {
        guard let event = event(id) ?? knownEvents.first(where: { $0.eventID == id }), event.ownedEditable else { return }
        let present = Set(Self.doneTasks(event.notes).map(\.id) + checklist(event))
        let choices = blockTaskChoices(except: id, excluding: present)
        // «Hecha» only for a block already started (or past): planning ahead, the only choice is which tasks go in.
        let started = CalendarDates.parse(event.start).map { $0 <= now() } ?? false
        screen.planner.showTaskPicker(id, choices: choices, allowDone: started) { [weak self] picks in self?.addDoneTasks(id, picks) }
    }

    /// Task → «En «bloque» · Hoy 16:00» for the blocks still ahead (or under way) that hold it, other than `blockID`.
    func plannedElsewhere(except blockID: String) -> [String: String] {
        var result: [String: String] = [:]
        let now = now(), ended = endedBlocks()
        for event in knownEvents where event.eventID != blockID && !event.allDay && !ended.contains(event.eventID) {
            guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > now else { continue }
            let ids = (state.blockTasks[event.eventID].flatMap { $0.isEmpty ? nil : $0.map(\.taskID) })
                ?? OrganizerPlan.taskID(url: event.url).map { [$0] } ?? []
            let text = "En «\(Self.blockName(event, tasks))» · " + Self.blockLabel(start, now: now, calendar: calendar)
            for task in ids where result[task] == nil { result[task] = text }
        }
        return result
    }

    func addDoneTasks(_ id: String, _ picks: [PlannerTaskPick]) {
        guard let event = event(id), !picks.isEmpty else { return }
        // Into the block's checklist (local, as a drop): nothing is written to Google for it.
        let before = state.blockTasks[id]
        var list = before ?? []
        if list.isEmpty, let linked = OrganizerPlan.taskID(url: event.url) { list.append(BlockTask(taskID: linked, minutes: 0)) }
        for pick in picks where tasks.item(id: pick.id) != nil && !list.contains(where: { $0.taskID == pick.id }) {
            list.append(BlockTask(taskID: pick.id, minutes: 0))
        }
        state.blockTasks[id] = list; noteBlockDay(id); saveState(); render()
        let notice = picks.count == 1 ? "Tarea añadida al bloque." : "\(picks.count) tareas añadidas al bloque."
        // One gesture, one «Deshacer»: the tasks leave the block and every «Hecha» is reopened (those still on their
        // way are undone as soon as their write lands).
        let group = PickUndo()
        offerUndo(notice) { [weak self] in
            guard let self else { return }
            let id = runtime.calendar.currentID(id)
            // Only what this gesture added leaves (tasks added since then stay).
            let added = Set(picks.map(\.id)).subtracting(before?.map(\.taskID) ?? [])
            var current = state.blockTasks[id] ?? []
            current.removeAll { added.contains($0.taskID) }
            if before?.isEmpty ?? true, current.count == 1, current.first.map({ OrganizerPlan.taskID(url: event.url) == $0.taskID }) == true { current = [] }
            state.blockTasks[id] = current.isEmpty ? nil : current; saveState()
            leaveFocus(of: added, in: id); render()
            group.undone = true
            group.actions.forEach { $0() }
        }
        // «Hecha» in the picker: each task through the one reversible completion, so a refusal puts back only its own mark.
        for pick in picks where pick.complete && tasks.item(id: pick.id)?.completed == false {
            complete(pick.id, inBlock: id, undo: { action in if group.undone { action() } else { group.actions.append(action) } }, offer: false)
        }
    }
}

/// The picker's one «Deshacer»: the completions' own undos, collected as their writes land.
private final class PickUndo { var undone = false; var actions: [() -> Void] = [] }
