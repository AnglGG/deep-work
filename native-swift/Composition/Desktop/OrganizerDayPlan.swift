import AppKit
import Foundation
import CalendarDomain
import TasksDomain
import PlannerUI
import RoutinesDomain
import ActivityDomain

/// «Repaso del día» of one day ("yyyy-MM-dd"): it opens once per day and stays closed once answered («Listo» or ✕).
struct DayReviewState: Codable, Equatable {
    var day = ""
    var closed = false
}

/// A task inside a block worked on in parallel (with AI agents): no per-task time budget — the block owns the time
/// window on Google Calendar and its tasks are a live checklist. `minutes` stays 0 for new entries and decodes older
/// files cleanly. Local, keyed by the block's Google event id in `OrganizerState.blockTasks`.
struct BlockTask: Codable, Equatable {
    var taskID: String
    var minutes: Int = 0
    var outcome: String?
    init(taskID: String, minutes: Int = 0, outcome: String? = nil) {
        self.taskID = taskID; self.minutes = minutes; self.outcome = outcome
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        taskID = try values.decode(String.self, forKey: .taskID)
        minutes = try values.decodeIfPresent(Int.self, forKey: .minutes) ?? 0
        outcome = try values.decodeIfPresent(String.self, forKey: .outcome)
    }
}

/// The duration a task dropped on an empty calendar slot gets: its explicit estimate, or 1 h without one.
/// Deadlines keep the 25 % safety margin (`withMargin`).
enum OrganizerDrop {
    static let fallback = 60, margin = 1.25
    static func minutes(estimate: Int?) -> Int {
        max(5, estimate ?? fallback)
    }
    static func withMargin(estimate: Int) -> Int {
        let raw = Double(estimate) * margin
        return max(5, Int((raw / 5).rounded(.up)) * 5)
    }
}

/// Deadlines (entregas) are tasks of the origin marked as such — the Todoist list «📅 Fechas fijas del curso» (any
/// project whose name says «Fechas fijas») or the label «entrega» — so they stay where Ángel writes them and nothing
/// is copied. Deep Work shows them as a mark at their hour, never as a task of the column. Their estimate is what
/// they need; the review warns only when the free time before them no longer covers it.
enum OrganizerDeadlines {
    static let label = "entrega", list = "fechas fijas"
    /// How far ahead the review looks.
    static let horizonDays = 14

    static func folded(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES")) }
    /// «HH:mm» → minutes after midnight; nil for anything else.
    static func minutes(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }
    static func isDeadline(_ item: TaskItem) -> Bool {
        item.labels.contains { folded($0) == label } || folded(item.project).contains(list)
    }
    /// The deadline's moment: its day at its time, 23:59 without one.
    static func due(_ item: TaskItem, calendar: Calendar) -> Date? {
        guard let due = item.due, let day = RoutineDays.date(due.date, calendar) else { return nil }
        let time = due.time.flatMap(minutes) ?? (23 * 60 + 59)
        return calendar.date(bySettingHour: time / 60, minute: time % 60, second: 0, of: day)
    }

    struct Assessment: Equatable {
        var id: String, title: String, due: Date
        /// What it still needs outside its blocks before the deadline; nil without an estimate.
        var need: Int?
        /// Free minutes in the working hours from now to the deadline.
        var free: Int
        /// Only genuinely empty periods are offered. Shared attention is included in free, without inventing start times.
        var slots: [DateInterval] = []
        var distribution: String? {
            guard let longest = slots.map(\.duration).max() else { return free > 0 ? "Solo queda tiempo en bloques compartidos" : nil }
            let length = OrganizerText.duration(Int(longest / 60))
            return slots.count == 1 ? length + " sin interrupciones" : "\(slots.count) huecos · máximo " + length
        }
        /// What it needs with Ángel's 25 % margin: 4 h → 5 h.
        var needWithMargin: Int? { need.flatMap { $0 > 0 ? OrganizerDrop.withMargin(estimate: $0) : nil } }
        /// The free time no longer covers it with margin: 4 h needed and 5 h free warns, 10 h free stays silent.
        var risk: Bool { needWithMargin.map { free <= $0 } ?? false }
    }

    /// Free time from now to `due` over the days in between (the capacity rule, day by day) against the estimate
    /// minus the blocks already planned for it before then.
    static func assess(_ item: TaskItem, due: Date, items: [PlannerItem], blockTasks: [String: [BlockTask]], now: Date, calendar: Calendar) -> Assessment {
        var slots: [DateInterval] = []
        var free = 0, day = calendar.startOfDay(for: now)
        while day <= due {
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            let own = items.filter { $0.end > day && $0.start < next }
            let gaps = OrganizerCapacity.gaps(items: own, day: day, now: now, calendar: calendar, until: due)
            slots += gaps.filter { $0.duration >= 300 }
            if own.contains(where: { blockTasks[$0.id]?.isEmpty == false }) {
                free += OrganizerCapacity.freeMinutes(items: own, day: day, now: now, calendar: calendar, until: due, blockTasks: blockTasks)
            } else { free += Int(gaps.reduce(0) { $0 + $1.duration } / 60) }
            day = next
        }
        let planned = OrganizerCapacity.planned(item.id, items: items, blockTasks: blockTasks, now: now, until: due)
        return Assessment(id: item.id, title: item.title, due: due, need: item.estimateMinutes.map { max(0, $0 - planned) }, free: free, slots: slots)
    }
}

extension DesktopOrganizer {
    func connectDayPlan() {
        let planner = screen.planner
        planner.offersDayReview = true
        planner.onReviewSlot = { [weak self] in self?.showSlot($0) }
        planner.previewDrop = { [weak self] task, date, block in self?.dropPreview(task, at: date, block: block) }
        planner.onDropTaskInBlock = { [weak self] task, block in self?.dropTask(task, inBlock: block) }
        planner.onCreateTaskInBlock = { [weak self] block, title, minutes in self?.createTaskInBlock(block, title: title, minutes: minutes) }
        planner.onBlockTaskOutcome = { [weak self] block, task, outcome in self?.setOutcome(block: block, task: task, outcome) }
        planner.onToggleBlockTask = { [weak self] block, task in self?.toggleBlockTask(block, task: task) }
        planner.onFocusBlockTask = { [weak self] block, task in self?.focusBlockTask(block, task: task) }
        planner.onMoveBlockTask = { [weak self] block, task, delta in self?.moveBlockTask(block, task: task, by: delta) }
        planner.onRemoveBlockTask = { [weak self] block, task in self?.removeBlockTask(block, task: task) }
        planner.onPickBlockTasks = { [weak self] block in self?.pickBlockTasks(block) }
        planner.onOverdue = { [weak self] id, action in self?.answerOverdue(id, action) }
        planner.onDeadlineEstimate = { [weak self] id, minutes in self?.edit(id, [.setEstimate(minutes)]) }
        planner.onDayReviewClose = { [weak self] in self?.closeDayReview() }
        planner.onDayReviewOpen = { [weak self] in self?.dayReviewOpen = true; self?.render() }
    }

    /// The tasks Ángel works on: every task but the deadlines, which are marks on the calendar.
    var workTasks: [TaskItem] { tasks.items.filter { !OrganizerDeadlines.isDeadline($0) } }

    // MARK: Drop with a duration

    func proposedMinutes(_ item: TaskItem) -> Int {
        OrganizerDrop.minutes(estimate: screen.column.context.today?.estimates[item.id] ?? item.estimateMinutes)
    }

    func dropStart(_ date: Date) -> Date {
        currentSlot(date) ? (calendar.dateInterval(of: .minute, for: now())?.start ?? now()) : date
    }

    func alreadyAssigned(_ id: String, to event: CalendarEvent) -> Bool {
        state.blockTasks[event.eventID]?.contains { $0.taskID == id } ?? (OrganizerPlan.taskID(url: event.url) == id)
    }

    func dropPreview(_ id: String, at date: Date, block: String?) -> PlannerDropPreview? {
        guard let item = tasks.item(id: id) else { return nil }
        if let block, let event = event(block),
           let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) {
            let action: String
            if inProgress(event) { action = "Empezar ahora en el bloque" }
            else if alreadyAssigned(id, to: event) { action = "Ya está en el bloque" }
            else { action = "Añadir al bloque" }
            return PlannerDropPreview(start: start, end: end, action: action)
        }
        let minutes = proposedMinutes(item)
        let start = dropStart(date), end = start.addingTimeInterval(Double(minutes) * 60)
        let overlaps = screen.planner.state.items.contains { $0.kind != .session && $0.start < end && $0.end > start }
        let action = currentSlot(date) ? "Empezar ahora" : "Planificar"
        return PlannerDropPreview(start: start, end: end, action: action + (overlaps ? " · Se solapa" : ""))
    }

    /// A task dropped on a free slot (manipulación directa, sin diálogo): its block lasts its estimate (or 1 h without
    /// one) and its bottom edge adjusts it afterwards; «Deshacer» removes it. Read-only (stale) calendars refuse.
    func dropTask(_ id: String, at start: Date) {
        guard let item = tasks.item(id: id) else { return }
        guard !reading.stale, calendarQuery.status == "ready" else { calendarSetup(); return }
        // On the hour now: the block starts at once, no question.
        if currentSlot(start) { focusDrop(id, now: start); return }
        let minutes = proposedMinutes(item)
        let free = calendar.isDate(start, inSameDayAs: now())
            ? OrganizerCapacity(items: todayItems(now()), tasks: [], now: now(), calendar: calendar, blockTasks: state.blockTasks).free : nil
        createBlock(title: item.title, start: start, end: start.addingTimeInterval(TimeInterval(minutes * 60)), taskID: id)
        // The day is full: the block is written anyway, with the notice of what was left.
        if let free, minutes > free {
            shell?.notify("Te pasas de lo que te queda hoy: quedaban " + OrganizerText.duration(free) + " libres.")
        }
    }

    /// A task dropped on an own block: it always joins the block's parallel task list (sin diálogo, sin límite, sin
    /// tiempo por tarea y sin alargar el bloque); «Deshacer» takes it out again.
    func dropTask(_ id: String, inBlock blockID: String) {
        guard let item = tasks.item(id: id), let event = event(blockID) else { return }
        guard !reading.stale else { calendarSetup(); return }
        // The block in progress: the task joins it and starts now, no question.
        if inProgress(event) { focusDrop(id, inBlock: event); return }
        if alreadyAssigned(id, to: event) {
            shell?.notify("«\(item.title)» ya está en este bloque."); return
        }
        addBlockTask(blockID, task: id)
    }

    /// `undo` false when the caller offers its own «Deshacer» (a task created for the block).
    func addBlockTask(_ blockID: String, task id: String, undo: Bool = true) {
        guard let event = event(blockID) else { return }
        let before = state.blockTasks[blockID]
        var list = before ?? []
        // The block's own linked task becomes the first item of the list.
        if list.isEmpty, let linked = OrganizerPlan.taskID(url: event.url), linked != id {
            list.append(BlockTask(taskID: linked))
        }
        if !list.contains(where: { $0.taskID == id }) {
            list.append(BlockTask(taskID: id))
        }
        state.blockTasks[blockID] = list; noteBlockDay(blockID); saveState(); render()
        guard undo else { return }
        offerUndo("Tarea añadida al bloque.") { [weak self] in
            guard let self else { return }
            state.blockTasks[blockID] = before; saveState(); render()
        }
    }

    /// «Elegir…» on «Tareas» of an own block: opens the task picker to add open tasks straight into the block.
    func pickBlockTasks(_ blockID: String) {
        guard let event = event(blockID), event.ownedEditable, !reading.stale else { return }
        let present = Set((state.blockTasks[blockID] ?? []).map(\.taskID) + [OrganizerPlan.taskID(url: event.url)].compactMap { $0 })
        let open = workTasks.filter { !$0.completed && !present.contains($0.id) }.sorted { a, b in
            (a.due == nil ? 1 : 0, a.due?.date ?? "", a.title) < (b.due == nil ? 1 : 0, b.due?.date ?? "", b.title)
        }
        screen.planner.showTaskPicker(blockID, choices: open.compactMap { linkedTask($0.id) },
                                      title: "Añadir tareas al bloque", showsComplete: false) { [weak self] picks in
            self?.addBlockTasks(blockID, taskIDs: picks.map(\.id))
        }
    }

    /// Bulk-adds picked open tasks to the block in one undoable step and reopens its card.
    func addBlockTasks(_ blockID: String, taskIDs: [String]) {
        guard let event = event(blockID), !taskIDs.isEmpty else { return }
        let before = state.blockTasks[blockID]
        var list = before ?? []
        if list.isEmpty, let linked = OrganizerPlan.taskID(url: event.url), !taskIDs.contains(linked) {
            list.append(BlockTask(taskID: linked))
        }
        var added = 0
        for id in taskIDs where !list.contains(where: { $0.taskID == id }) {
            list.append(BlockTask(taskID: id)); added += 1
        }
        guard added > 0 else { return }
        state.blockTasks[blockID] = list; noteBlockDay(blockID); saveState(); render()
        screen.planner.showDetail(blockID)
        let notice = added == 1 ? "Tarea añadida al bloque." : "\(added) tareas añadidas al bloque."
        offerUndo(notice) { [weak self] in
            guard let self else { return }
            state.blockTasks[blockID] = before; saveState(); render()
        }
    }

    /// 1-click checkbox on a task inside a block (right on the calendar or in its card): completes or reopens the task
    /// in its origin (with Undo) and keeps its block outcome in sync.
    func toggleBlockTask(_ blockID: String, task id: String) {
        guard !reading.stale, let item = tasks.item(id: id) else { return }
        let reopenCard = screen.planner.detailShown && screen.planner.selectedID == blockID
        let willComplete = !item.completed
        if var list = state.blockTasks[blockID], let index = list.firstIndex(where: { $0.taskID == id }) {
            list[index].outcome = willComplete ? PlannerBlockTask.Outcome.complete.rawValue : nil
            state.blockTasks[blockID] = list; noteBlockDay(blockID); saveState()
        }
        complete(id) { [weak self] in
            guard let self else { return }
            self.render()
            if reopenCard, self.screen.planner.detailShown, self.screen.planner.selectedID == blockID {
                self.screen.planner.showDetail(blockID)
            }
        }
        render()
        if reopenCard { screen.planner.showDetail(blockID) }
    }

    /// ▶ on an open task in the card of a running or in-progress block: switches focus to it (or starts the block on it).
    func focusBlockTask(_ blockID: String, task id: String) {
        guard !reading.stale, let event = event(blockID), tasks.item(id: id)?.completed != true else { return }
        let reopenCard = screen.planner.detailShown && screen.planner.selectedID == blockID
        focusDrop(id, inBlock: event)
        if reopenCard { screen.planner.showDetail(blockID) }
    }

    /// ↑ / ↓ on a task of the block: reorders the block's task queue with «Deshacer».
    func moveBlockTask(_ blockID: String, task id: String, by delta: Int) {
        guard !reading.stale, var list = state.blockTasks[blockID],
              let from = list.firstIndex(where: { $0.taskID == id }) else { return }
        let to = from + delta
        guard list.indices.contains(to), to != from else { return }
        let before = list
        let entry = list.remove(at: from)
        list.insert(entry, at: to)
        state.blockTasks[blockID] = list; noteBlockDay(blockID); saveState(); render()
        if screen.planner.detailShown, screen.planner.selectedID == blockID { screen.planner.showDetail(blockID) }
        offerUndo("Orden cambiado.") { [weak self] in
            guard let self else { return }
            state.blockTasks[blockID] = before; saveState(); render()
            if self.screen.planner.detailShown, self.screen.planner.selectedID == blockID { self.screen.planner.showDetail(blockID) }
        }
    }

    /// × on a task of the block: it leaves the block (its task stays open in its origin); its focus stops if it had it.
    func removeBlockTask(_ blockID: String, task id: String) {
        guard !reading.stale, var list = state.blockTasks[blockID], let index = list.firstIndex(where: { $0.taskID == id }) else { return }
        let reopenCard = screen.planner.detailShown && screen.planner.selectedID == blockID
        let before = list, title = tasks.item(id: id)?.title ?? "Tarea"
        list.remove(at: index)
        state.blockTasks[blockID] = list
        if let session = openSession, sessionBlock(session) == blockID, focusTask(session.id) == id { switchFocus(to: nil) }
        noteBlockDay(blockID); saveState(); render()
        if reopenCard { screen.planner.showDetail(blockID) }
        offerUndo("«\(title)» quitada del bloque.") { [weak self] in
            guard let self else { return }
            state.blockTasks[blockID] = before; saveState(); render()
            if self.screen.planner.detailShown, self.screen.planner.selectedID == blockID { self.screen.planner.showDetail(blockID) }
        }
    }

    /// Closing a task of a shared block. «Completado» also completes the task in its origin (with its undo).
    func setOutcome(block blockID: String, task id: String, _ outcome: PlannerBlockTask.Outcome) {
        guard var list = state.blockTasks[blockID], let index = list.firstIndex(where: { $0.taskID == id }) else { return }
        list[index].outcome = outcome.rawValue
        state.blockTasks[blockID] = list; noteBlockDay(blockID); saveState(); render()
        if screen.planner.detailShown, screen.planner.selectedID == blockID { screen.planner.showDetail(blockID) }
        if outcome == .complete, tasks.item(id: id)?.completed == false { complete(id) }
        else if outcome == .complete { stopFocus(id) } else { scheduleLog() }
    }

    /// A task typed into an own block (double click/drag inside it, or inline «+ Añadir tarea…» in its card): created in
    /// the usual destination, due the block's day, and added to the block with no fake per-task time. One «Deshacer»
    /// takes both back. Nothing is written to Google: the block stays one event.
    func createTaskInBlock(_ blockID: String, title: String, minutes: Int) {
        guard let event = event(blockID), let start = CalendarDates.parse(event.start) else { return }
        guard let destination = services.createIn else { shell?.notify("Conecta Todoist o Notion en Ajustes para crear tareas."); return }
        let reopenCard = screen.planner.detailShown && screen.planner.selectedID == blockID
        let before = state.blockTasks[blockID]
        Task {
            let (result, steps, id) = await createTask(title: title, due: TaskDue(date: RoutineDays.key(start, calendar)), origin: destination.origin, minutes: nil)
            if !Self.reached(result), case let .failed(reason) = result { shell?.notify(reason) }
            guard Self.reached(result), tasks.item(id: id) != nil else { render(); return }
            addBlockTask(blockID, task: id, undo: false)
            if reopenCard { screen.planner.showDetail(blockID); screen.planner.focusCardAddTask() }
            offerUndo("Tarea creada en el bloque.") { [weak self] in
                guard let self else { return }
                state.blockTasks[blockID] = before; saveState(); render()
                if self.screen.planner.detailShown, self.screen.planner.selectedID == blockID { self.screen.planner.showDetail(blockID) }
                Task { await self.undoUnits(steps) }
            }
        }
    }

    /// A block holding tasks: one checklist row per task (real time when worked, distraction, done and the one in focus),
    /// with no per-task planned time; the second line stays the titles for short boxes.
    func sharedBlocks(_ items: [PlannerItem]) -> [PlannerItem] {
        let open = openSession
        return items.map { item in
            guard item.kind == .block, let list = state.blockTasks[item.id], !list.isEmpty else { return item }
            var item = item
            item.subtitle = list.map { tasks.item(id: $0.taskID)?.title ?? "Tarea" }.joined(separator: " · ")
            let times = taskTimes(in: DateInterval(start: .distantPast, end: .distantFuture), block: item.id).tasks
            let active = open.flatMap { sessionBlock($0) == item.id ? focusTask($0.id) : nil }, distraction = item.distraction
            let distractors = Set(item.apps.filter(\.distraction).map(\.name))
            item.parts = list.map { entry in
                let task = tasks.item(id: entry.taskID), time = times[entry.taskID]
                let lost = (time?.spans ?? []).reduce(0.0) { sum, span in
                    sum + distraction.reduce(0.0) { $0 + (span.intersection(with: $1)?.duration ?? 0) }
                }
                return PlannerBlockPart(id: entry.taskID, title: task?.title ?? "Tarea", minutes: 0,
                    realMinutes: Int((time?.seconds ?? 0) / 60), distractionMinutes: Int((lost / 60).rounded()),
                    done: entry.outcome == PlannerBlockTask.Outcome.complete.rawValue || task?.completed == true, active: entry.taskID == active,
                    distractionApp: lost > 0 ? lostApp(spans: time?.spans ?? [], distraction: distraction, apps: distractors) : nil)
            }
            return item
        }
    }

    /// The distraction app that took most of a task's distracted time in its block (its spans ∩ the block's
    /// distraction), named as the block's «Lo hecho» names it; with one distraction app in the block, that one.
    func lostApp(spans: [DateInterval], distraction: [DateInterval], apps: Set<String>) -> String? {
        if apps.count <= 1 { return apps.first }
        var seconds: [String: TimeInterval] = [:]
        for use in reading.usage where use.end > use.start {
            let name = UsageNames.name(bundleID: use.bundleID, appName: use.appName, list: reading.distractions)
            guard apps.contains(name) else { continue }
            let used = DateInterval(start: use.start, end: use.end)
            for span in spans { for lost in distraction {
                guard let both = span.intersection(with: lost), let shared = both.intersection(with: used) else { continue }
                seconds[name, default: 0] += shared.duration
            } }
        }
        return seconds.max { $0.value < $1.value }?.key
    }

    /// «Tareas» of the card: no per-task planned time; completion syncs with the origin.
    func blockTaskRows(_ id: String) -> [PlannerBlockTask] {
        (state.blockTasks[id] ?? []).map { entry in
            let task = tasks.item(id: entry.taskID)
            let outcome = entry.outcome.flatMap(PlannerBlockTask.Outcome.init(rawValue:))
            var row = PlannerBlockTask(id: entry.taskID, title: task?.title ?? "Tarea", attention: "",
                                       outcome: outcome, done: outcome == .complete || task?.completed == true)
            if let task { row.completionTitle = "Completar en " + (task.origin == .todoist ? "Todoist" : "Notion") }
            return row
        }
    }

    // MARK: Deadlines

    /// The deadlines from now to the review's horizon, assessed against the calendar of those days.
    func assessDeadlines(_ now: Date) -> [OrganizerDeadlines.Assessment] {
        let start = calendar.startOfDay(for: now), horizon = calendar.date(byAdding: .day, value: OrganizerDeadlines.horizonDays, to: now)!
        let pending = tasks.items.filter { !$0.completed && OrganizerDeadlines.isDeadline($0) }
            .compactMap { item in OrganizerDeadlines.due(item, calendar: calendar).flatMap { $0 > now && $0 <= horizon ? (item, $0) : nil } }
        guard let last = pending.map(\.1).max() else { return [] }
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last))!
        let items = OrganizerPlan.items(read(DateInterval(start: start, end: end)), now: now)
        return pending.map { OrganizerDeadlines.assess($0.0, due: $0.1, items: items, blockTasks: state.blockTasks, now: now, calendar: calendar) }
            .sorted { $0.due < $1.due }
    }

    /// The marks of the visible range; those at risk (last assessment) in the warning colour.
    func deadlineMarks(_ range: DateInterval) -> [PlannerDeadline] {
        tasks.items.filter { !$0.completed && OrganizerDeadlines.isDeadline($0) }.compactMap { item in
            guard let due = OrganizerDeadlines.due(item, calendar: calendar), range.contains(due) else { return nil }
            return PlannerDeadline(id: item.id, title: item.title, at: due, risk: deadlineRisk.contains(item.id))
        }
    }

    // MARK: Repaso del día

    /// Opens the review the first time the day is rendered (Ángel closes it with «Listo»).
    func followDayReview(_ now: Date) {
        guard stateLoaded, services.opensDayReview else { return }
        let key = RoutineDays.key(now, calendar)
        guard state.dayReview.day != key else { return }
        state.dayReview = DayReviewState(day: key); saveState(); dayReviewOpen = true
    }

    func closeDayReview() {
        dayReviewOpen = false
        state.dayReview = DayReviewState(day: RoutineDays.key(now(), calendar), closed: true); saveState(); render()
    }

    /// Overdue tasks first, then the deadlines that do not fit (and those still without an estimate), then the load.
    func dayReview(_ now: Date, capacity: OrganizerCapacity) -> PlannerDayReview {
        let today = RoutineDays.key(now, calendar)
        let overdue = workTasks.filter { !$0.completed && ($0.due?.date ?? "9999") < today }
            .sorted { ($0.due?.date ?? "", $0.title) < ($1.due?.date ?? "", $1.title) }
            .map { item in
                let days = item.due.flatMap { RoutineDays.date($0.date, calendar) }
                    .map { calendar.dateComponents([.day], from: $0, to: calendar.startOfDay(for: now)).day ?? 0 } ?? 0
                let late = days == 1 ? "vencida ayer" : "vencida hace \(days) días"
                return PlannerDayReview.Overdue(id: item.id, title: item.title, meta: [item.project.isEmpty ? nil : item.project, late].compactMap { $0 }.joined(separator: " · "))
            }
        let assessments = assessDeadlines(now)
        deadlineRisk = Set(assessments.filter(\.risk).map(\.id))
        let deadlines = assessments.filter { $0.risk || $0.need == nil }.sorted { ($0.risk ? 0 : 1, $0.due) < ($1.risk ? 0 : 1, $1.due) }.map { value in
            PlannerDayReview.Deadline(id: value.id, title: value.title, when: Self.deadlineWhen(value.due, calendar: calendar),
                note: value.need.map { "Necesita \(OrganizerText.duration($0)) (\(OrganizerText.duration(value.needWithMargin ?? $0)) con margen) y quedan \(OrganizerText.duration(value.free)) libres hasta entonces." }
                    ?? "Sin estimación: ¿cuánto necesita?",
                risk: value.risk, needsEstimate: value.need == nil, slots: value.slots, distribution: value.distribution)
        }
        let blocks = todayItems(now).filter { $0.kind == .block && $0.end > now }
            .reduce(0) { $0 + Int($1.end.timeIntervalSince(max($1.start, now)) / 60) }
        let load = OrganizerText.duration(blocks) + " en bloques · " + OrganizerText.duration(capacity.free) + (capacity.free == 60 || capacity.free == 1 ? " libre" : " libres")
        let over = capacity.unplaced > capacity.free
            ? "Te pasas " + OrganizerText.duration(capacity.unplaced - capacity.free) + ": lo que queda por colocar hoy no cabe. Mueve o suelta algo." : nil
        return PlannerDayReview(overdue: overdue, deadlines: deadlines, load: load, over: over)
    }

    static func deadlineWhen(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es_ES"); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEE d · HH:mm"
        return formatter.string(from: date)
    }

    /// An overdue task's answer, written to its origin with the usual undo.
    func answerOverdue(_ id: String, _ action: PlannerOverdueAction) {
        let today = calendar.startOfDay(for: now())
        func day(_ date: Date) -> TaskChange { .setDue(TaskDue(date: RoutineDays.key(date, calendar))) }
        switch action {
        case .today: edit(id, [day(today)])
        case .tomorrow: edit(id, [day(calendar.date(byAdding: .day, value: 1, to: today)!)])
        case .nextWeek:
            let monday = calendar.nextDate(after: today, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime) ?? calendar.date(byAdding: .day, value: 7, to: today)!
            edit(id, [day(monday)])
        case .inbox: edit(id, [.setDue(nil)])
        case .delete: edit(id, [.delete])
        }
    }
}
