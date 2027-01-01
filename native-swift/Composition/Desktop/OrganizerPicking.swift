import AppKit
import CalendarDomain
import TasksDomain
import TasksUI
import PlannerUI

/// State of a multi-task work block being composed in the column and previewed live on the day grid.
/// Clicking a task only checks or unchecks it; only «Poner» / «Empezar» (or ⌘↵ / ↵ in title) creates the block.
struct BlockComposition: Equatable {
    var start: Date
    var end: Date
    /// Maximum end allowed without overlapping the next block/meeting (or midnight).
    var limit: Date
    var title: String = ""
    var tasks: [String] = []
    /// True when composing a block starting right now («Empezar» instead of «Poner»).
    var starts: Bool = false
}

extension DesktopOrganizer {
    func connectPicking() {
        let planner = screen.planner, column = screen.column
        planner.onGap = { [weak self] gap in self?.startComposing(in: gap) }
        planner.onGapAt = { [weak self] gap, clicked in self?.startComposing(in: gap, at: clicked) }
        planner.onPickCancel = { [weak self] in self?.cancelComposing() }
        planner.onComposeInterrupt = { [weak self] in self?.cancelComposing(offerRecovery: true, anyContent: true) }
        planner.onComposeTitle = { [weak self] text in self?.setComposeTitle(text) }
        planner.onComposeResize = { [weak self] end in self?.resizeCompose(to: end) }
        planner.onComposeStep = { [weak self] step, overlap in self?.stepComposeDuration(step: step, overlap: overlap) }
        planner.onComposeCommit = { [weak self] in self?.commitComposing() }
        planner.onComposeMore = { [weak self] in self?.openComposeInEditor() }
        planner.onDropTaskInCompose = { [weak self] id in self?.addComposeTask(id) }
        column.onPick = { [weak self] id in self?.toggleComposeTask(id) }
        column.onCancelFilling = { [weak self] in self?.cancelComposing() }
        column.onComposeDuration = { [weak self] minutes in self?.setComposeDuration(minutes: minutes) }
        column.onComposeCommit = { [weak self] in self?.commitComposing() }
    }

    /// Automatic name shared with iPhone (`BlockName.automatic`): shared project, or «Bloque de trabajo».
    func automaticBlockName(for taskIDs: [String]) -> String {
        let entries = taskIDs.compactMap { id -> (title: String, project: String)? in
            guard let item = tasks.item(id: id) else { return nil }
            let project = catalog.project(item) ?? item.project
            return (item.title, project)
        }
        return BlockName.automatic(entries)
    }

    func syncComposing() {
        if let comp = composing {
            screen.column.composing = TaskBlockComposition(start: comp.start, end: comp.end, limit: comp.limit, tasks: comp.tasks, starts: comp.starts)
            let titles = comp.tasks.compactMap { tasks.item(id: $0)?.title }
            screen.planner.composing = PlannerComposition(start: comp.start, end: comp.end, limit: comp.limit, title: comp.title,
                                                          placeholder: automaticBlockName(for: comp.tasks), tasks: titles, starts: comp.starts)
            screen.planner.picking = nil
            if screen.blockEditor == nil {
                if !comp.tasks.isEmpty || !comp.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    keepDraft(composeDraft(comp), of: nil)
                } else {
                    forgetDraft()
                }
            }
        } else {
            screen.column.composing = nil
            screen.planner.composing = nil
            screen.planner.picking = nil
            if screen.blockEditor == nil { forgetDraft() }
        }
        screen.needsLayout = true
    }

    private func composeDraft(_ comp: BlockComposition) -> PlannerBlockDraft {
        let taskList = comp.tasks.compactMap(linkedTask)
        var draft = newDraft(start: comp.start, end: comp.end, title: comp.title)
        draft.tasks = taskList; draft.task = taskList.first
        return draft
    }

    /// Maximum free end from `start` on its day without running into the next block or meeting.
    func composeLimit(from start: Date) -> Date {
        let day = calendar.startOfDay(for: start)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
        let items = calendar.isDate(day, inSameDayAs: anchor)
            ? screen.planner.state.items
            : OrganizerPlan.items(read(visibleRange(mode: .day, anchor: day)), now: now())
        let next = items.filter { $0.kind != .session && $0.start > start && $0.occupiedEnd > start }.map(\.start).min()
        return min(dayEnd, next ?? dayEnd)
    }

    /// Opens or repositions block composition inside `gap`, starting at the clicked half-hour (or `gap.start`).
    func startComposing(in gap: DateInterval, at clicked: Date? = nil, durationMinutes: Int? = nil, focusTitle: Bool = false) {
        guard canPlan else { calendarSetup(); return }
        showBoard(false)
        let start: Date
        if let clicked {
            let day = calendar.startOfDay(for: gap.start)
            let mins = Int(floor(clicked.timeIntervalSince(day) / 1800)) * 30
            let snapped = day.addingTimeInterval(TimeInterval(mins * 60))
            let latest = max(gap.start, gap.end.addingTimeInterval(-1800))
            start = min(latest, max(gap.start, snapped))
        } else {
            start = gap.start
        }
        let limit = max(start.addingTimeInterval(900), gap.end)
        if var existing = composing {
            let keptDuration = durationMinutes.map { TimeInterval($0 * 60) } ?? existing.end.timeIntervalSince(existing.start)
            let end = min(limit, start.addingTimeInterval(max(900, keptDuration)))
            existing.start = start; existing.end = end; existing.limit = limit; existing.starts = currentSlot(start)
            composing = existing
        } else {
            let duration = TimeInterval((durationMinutes ?? OrganizerDrop.blockMinutes) * 60)
            let end = min(limit, start.addingTimeInterval(max(900, duration)))
            composing = BlockComposition(start: start, end: end, limit: limit, title: "", tasks: [], starts: currentSlot(start))
        }
        if focusTitle { screen.planner.focusComposeTitle() }
    }

    /// Opens or updates composition at an explicit `[start, end)` span (drag, double-click, task drop, ▶, «Planificar», ⌘N).
    func startComposing(start: Date, end: Date, limit: Date? = nil, tasks initialTasks: [String] = [], starts: Bool = false, focusTitle: Bool = false) {
        guard canPlan else { calendarSetup(); return }
        showBoard(false)
        let maxEnd = max(end, limit ?? composeLimit(from: start))
        let safeEnd = max(start.addingTimeInterval(900), min(maxEnd, end))
        if var existing = composing {
            existing.start = start; existing.end = safeEnd; existing.limit = maxEnd; existing.starts = starts
            for id in initialTasks where !existing.tasks.contains(id) { existing.tasks.append(id) }
            composing = existing
        } else {
            var deduped: [String] = []
            for id in initialTasks where !deduped.contains(id) { deduped.append(id) }
            composing = BlockComposition(start: start, end: safeEnd, limit: maxEnd, title: "", tasks: deduped, starts: starts)
        }
        let hour = Double(calendar.component(.hour, from: start)) + Double(calendar.component(.minute, from: start)) / 60
        screen.planner.scroll(toHour: max(0, hour - 1))
        if focusTitle { screen.planner.focusComposeTitle() }
    }

    /// Compatibility entry point (used by tests that invoke gap picking directly).
    func startPicking(_ gap: DateInterval) { startComposing(in: gap) }
    func stopPicking() { cancelComposing(offerRecovery: false) }

    func toggleComposeTask(_ id: String) {
        guard var comp = composing, let item = tasks.item(id: id), !item.completed else { return }
        if let index = comp.tasks.firstIndex(of: id) { comp.tasks.remove(at: index) } else { comp.tasks.append(id) }
        composing = comp
    }

    func addComposeTask(_ id: String) {
        guard var comp = composing, let item = tasks.item(id: id), !item.completed else { return }
        if !comp.tasks.contains(id) { comp.tasks.append(id); composing = comp }
    }

    func setComposeTitle(_ text: String) {
        guard var comp = composing, comp.title != text else { return }
        comp.title = text
        composing = comp
    }

    func setComposeDuration(minutes: Int) {
        guard var comp = composing else { return }
        let wanted = comp.start.addingTimeInterval(TimeInterval(max(15, minutes) * 60))
        let clamped = max(comp.start.addingTimeInterval(900), min(comp.limit, wanted))
        guard clamped != comp.end else { return }
        comp.end = clamped
        composing = comp
    }

    func stepComposeDuration(step: Int, overlap: Bool = false) {
        guard var comp = composing else { return }
        let day = calendar.startOfDay(for: comp.start)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
        let maxEnd = overlap ? dayEnd : max(comp.end, comp.limit)
        let nextEnd = min(maxEnd, max(comp.start.addingTimeInterval(900), comp.end.addingTimeInterval(TimeInterval(step * 15 * 60))))
        guard nextEnd != comp.end else { return }
        comp.end = nextEnd
        if nextEnd > comp.limit { comp.limit = nextEnd }
        composing = comp
    }

    func resizeCompose(to end: Date) {
        guard var comp = composing else { return }
        let clamped = max(comp.start.addingTimeInterval(900), end)
        guard clamped != comp.end else { return }
        comp.end = clamped
        if clamped > comp.limit { comp.limit = clamped }
        composing = comp
    }

    /// Commits the composed block: creates ONE event with all chosen tasks (starting now if `starts == true`) and ends
    /// composition ONLY once the write is accepted (keeping the draft intact on disk if creation fails).
    func commitComposing() {
        guard let comp = composing else { return }
        let validTasks = comp.tasks.filter { tasks.item(id: $0)?.completed == false }
        guard comp.tasks.isEmpty || !validTasks.isEmpty else {
            shell?.notify("Ya no quedan tareas pendientes en el bloque. Elige otra tarea.")
            return
        }
        let typed = comp.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = typed.isEmpty ? automaticBlockName(for: validTasks) : typed
        let accepted = comp.starts
            ? focusDrop(tasks: validTasks, title: title, start: comp.start, end: comp.end)
            : createBlock(title: title, start: comp.start, end: comp.end, tasks: validTasks)
        if accepted { composing = nil }
    }

    /// Cancels composition; offers «Bloque descartado.» [Recuperar] when 2+ tasks are checked or a title was typed
    /// (and for any checked task when interrupted by another draft via `anyContent: true`).
    func cancelComposing(offerRecovery: Bool = true, anyContent: Bool = false) {
        guard let discarded = composing else { return }
        composing = nil
        let hasTyped = !discarded.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let shouldOffer = anyContent ? (!discarded.tasks.isEmpty || hasTyped) : (discarded.tasks.count >= 2 || hasTyped)
        if offerRecovery, shouldOffer {
            shell?.offer("Bloque descartado.", button: "Recuperar") { [weak self] in
                guard let self, screen.blockEditor == nil else { return }
                composing = discarded
            }
        }
    }

    /// Transfers everything composed so far into the full block editor (`⌘E`), preserving the draft on disk before
    /// clearing composition so closing the app never loses what was written or selected.
    func openComposeInEditor() {
        guard let comp = composing else { return }
        let draft = composeDraft(comp)
        let hasContent = !comp.tasks.isEmpty || !comp.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        openEditor(draft, written: hasContent)
        guard screen.blockEditor != nil else { return }
        composing = nil
    }

    /// Removes any task completed outside while composing so the counter stays accurate.
    func pruneComposingTasks() {
        guard var comp = composing else { return }
        let kept = comp.tasks.filter { tasks.item(id: $0)?.completed == false }
        if kept != comp.tasks { comp.tasks = kept; composing = comp }
    }

    /// Follows a day change in day view: cancels if untouched, moves to same hour or first free gap if tasks/title exist.
    func followComposingRangeChange(mode: PlannerMode, anchor: Date) {
        guard let comp = composing else { return }
        if mode != .day { cancelComposing(); return }
        if comp.tasks.isEmpty && comp.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            composing = nil; return
        }
        let targetDay = calendar.startOfDay(for: anchor)
        guard !calendar.isDate(comp.start, inSameDayAs: targetDay) else { return }
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: targetDay) ?? targetDay.addingTimeInterval(86400)
        let gaps = screen.planner.state.gaps(from: targetDay, to: dayEnd)
        let offset = comp.start.timeIntervalSince(calendar.startOfDay(for: comp.start))
        let wanted = targetDay.addingTimeInterval(offset)
        if let same = gaps.first(where: { $0.start <= wanted && wanted < $0.end }) {
            startComposing(in: same, at: wanted)
        } else if let first = gaps.first {
            startComposing(in: first)
        } else {
            cancelComposing()
        }
    }
}
