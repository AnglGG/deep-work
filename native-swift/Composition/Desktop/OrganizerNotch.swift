import AppKit
import TasksDomain
import TasksUI
import AppShell
import CalendarDomain
import DayDomain

/// The notch's tabs fed by the organizer: today's tasks (complete writes to Todoist/Notion through the organizer).
/// The task feed is rebuilt on the organizer's own renders.
@MainActor final class OrganizerNotch {
    let notch: SystemNotchSurface
    weak var organizer: DesktopOrganizer?
    let now: () -> Date
    private var feed = ShellNotchFeed()
    /// Completed from the notch and still being written: shown as done until the write ends (a failure reopens it).
    private var completing: Set<String> = []
    /// Rows answered «pendiente de sincronizar»: the state asked for, until the write reaches the origin.
    private(set) var queuedSync: [String: Bool] = [:]
    /// The «Bloque terminado · Deshacer» notice on screen (a newer one, or its «Deshacer», retires the timer).
    private var finishNotices = 0
    /// Deleted from the notch and still being written: left out of the list; a refusal brings it back with its reason.
    private var deleting: Set<String> = []
    private var refusals: [String: String] = [:]
    /// The last delete's «Deshacer», shown over Tareas until it runs or `undoVisible` passes.
    private var pendingUndo: (token: Int, run: () -> Void)?
    private var undoCount = 0
    var undoVisible: TimeInterval = 8

    /// «Mantener despierto»'s cup; nil (checks) shows none.
    let keepAwake: OrganizerKeepAwake?

    init(notch: SystemNotchSurface, organizer: DesktopOrganizer, keepAwake: OrganizerKeepAwake? = nil,
         now: @escaping () -> Date = Date.init) {
        self.notch = notch; self.organizer = organizer; self.keepAwake = keepAwake; self.now = now
        var events = ShellNotchEvents()
        if let keepAwake {
            events.keepAwakeSwitch = { [weak keepAwake] on in keepAwake?.setOn(on) }
            events.keepAwakeDuration = { [weak keepAwake] index in keepAwake?.choose(index) }
            events.keepAwakeDisplaySleeps = { [weak keepAwake] sleeps in keepAwake?.setDisplaySleeps(sleeps) }
            keepAwake.blockRunning(organizer.openSession != nil)
            feed.keepAwake = keepAwake.content
            keepAwake.changed = { [weak self] in
                guard let self, let content = self.keepAwake?.content, self.feed.keepAwake != content else { return }
                self.feed.keepAwake = content; self.push()
            }
        }
        events.complete = { [weak self, weak organizer] id in
            guard let self, let organizer else { return }
            let title = organizer.tasks.item(id: id)?.title ?? ""
            // A done task's circle reopens it: the same operation, the other way.
            // From the same effective state the row shows (a block's saved «hecha» counts), so the press does what it says.
            let reopening = organizer.tasks.item(id: id)?.completed == true || self.feed.blockTasks.contains { $0.id == id && $0.done }
            // Shown done only by a block's saved mark (the origin has it open): reopening is just clearing that mark.
            if reopening, organizer.tasks.item(id: id)?.completed == false {
                organizer.clearOutcome(id); organizer.render()
                self.notch.settleTask(id, done: false); self.refreshTasks(); return
            }
            if !reopening { self.completing.insert(id); self.refreshTasks() }
            organizer.complete(id, settled: { [weak self] refusal, queued in
                guard let self else { return }
                self.completing.remove(id); self.refreshTasks()
                // The notch's own answer for this row, from the write itself: released whatever happened; done as asked
                // when it got there (or is queued), as it was with the engine's reason when refused.
                let done = refusal == nil ? !reopening : reopening
                self.queuedSync[id] = queued ? done : nil
                self.notch.settleTask(id, done: done, refusal: refusal, queued: queued)
            }, undo: { [weak self] undo in
                // «título · hecha|reabierta · Deshacer» in the notch: the window's own undo, used once from either place.
                self?.offerUndo(text: reopening ? "reabierta" : "hecha", title: title, undo)
                self?.push()
            })
        }
        events.switchTask = { [weak organizer] id in
            guard let organizer, organizer.activeTask != id, organizer.tasks.item(id: id)?.completed == false else { return }
            _ = organizer.switchToTask(id)
        }
        events.create = { [weak organizer] title in
            guard let organizer else { return }
            organizer.createFromColumn(title: title, due: TaskDue(date: Self.day(now(), organizer.calendar)))
        }
        events.discard = { [weak organizer] in organizer?.discardSession() }
        events.extend = { [weak organizer] in organizer?.extendRunningBlock() }
        events.delete = { [weak self, weak organizer] id in
            guard let self, let organizer else { return }
            let title = organizer.tasks.item(id: id)?.title ?? ""
            self.deleting.insert(id); self.refusals[id] = nil; self.refreshTasks()
            organizer.deleteFromNotch(id) { [weak self] refusal, undo in
                guard let self else { return }
                self.deleting.remove(id); self.refusals[id] = refusal
                if let undo { self.offerUndo(text: "borrada", title: title, undo) }
                self.refreshTasks()
            }
        }
        events.undo = { [weak self] in self?.runUndo() }
        events.join = { [weak organizer] in organizer?.joinMeeting() }
        notch.events = events
        notch.tabsEnabled = true
        organizer.rendered = { [weak self] in self?.refreshTasks() }
        // «Terminar» in the notch: the organizer's own finish (same «Deshacer»), answered in the notch itself; the
        // window stays where it is.
        notch.finishOverride = { [weak self, weak organizer] in
            guard let self, let organizer, let undo = organizer.finishOpen() else { return }
            self.finishNotices += 1
            let token = self.finishNotices
            self.notch.showNotice(ShellNotchNotice(text: "Bloque terminado", fold: "Deshacer", overSession: true,
                onOpen: { [weak organizer] in organizer?.showWindow() },
                onFold: { [weak self] in undo(); self?.finishNotices += 1; self?.notch.showNotice(nil) }))
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                guard let self, self.finishNotices == token else { return }
                self.notch.showNotice(nil)
            }
        }
        refreshTasks()
    }
    func stop() {}

    /// «título · borrada|hecha · Deshacer» in the notch (Bloque and Tareas) for `undoVisible`. A newer one replaces it.
    private func offerUndo(text: String, title: String, _ undo: @escaping () -> Void) {
        undoCount += 1
        let token = undoCount
        pendingUndo = (token, undo)
        feed.undo = ShellNotchUndoNotice(text: text, detail: title)
        DispatchQueue.main.asyncAfter(deadline: .now() + undoVisible) { [weak self] in
            guard let self, self.pendingUndo?.token == token else { return }
            self.pendingUndo = nil; self.feed.undo = nil; self.push()
        }
    }
    /// Runs once: the notice goes at once and the task comes back with the next render.
    private func runUndo() {
        guard let undo = pendingUndo else { return }
        pendingUndo = nil; feed.undo = nil; push()
        undo.run()
    }

    /// After each organizer render: cheap (a filter over the cached tasks); the view ignores an equal feed.
    func refreshTasks() {
        guard let organizer else { return }
        // After the rows are published (below), so a refusal it reports is not cleared by the same update.
        defer { confirmSynced(organizer) }
        let date = now(), calendar = organizer.calendar
        let column = organizer.screen.column
        let listed = Self.tasks(column.items, now: date, calendar: calendar, active: organizer.activeTask,
            context: column.context, first: { column.projects.isFirst($0.id) },
            project: { organizer.catalog.project($0) ?? ($0.project.isEmpty ? nil : $0.project) },
            configured: { organizer.catalog.project($0) })
        feed.tasks = listed.tasks.filter { !deleting.contains($0.id) }.map { task in
            var task = task; if completing.contains(task.id) { task.done = true }; task.error = refusals[task.id]; return task
        }
        let nothing = column.list.nothing(ShellNotchFeed.nothingToday)
        // Gestor's tasks for today that are not loaded are left out here: there is something, only not shown.
        feed.nothing = nothing == ShellNotchFeed.nothingToday && column.context.today?.missing.isEmpty == false ? nil : nothing
        refusals = refusals.filter { id, _ in listed.tasks.contains { $0.id == id } }
        let focus = organizer.activeTask.flatMap { organizer.tasks.item(id: $0)?.title }
        feed.blockTask = focus == organizer.runtime.sessions.snapshot().active?.objective ? nil : focus
        let checklist = organizer.runningBlock.map { organizer.checklist($0) } ?? []
        // The whole checklist: the view shows the active task first, then the pending, then the done ones.
        let entries = organizer.runningBlock.flatMap { organizer.state.blockTasks[$0.eventID] } ?? []
        feed.blockTasks = checklist.compactMap { id in
            organizer.tasks.item(id: id).map { item in
                // The same effective state as the grid and the card (DesktopOrganizer.effectiveOutcome).
                let entry = entries.first { $0.taskID == id } ?? BlockTask(taskID: id, minutes: 0)
                let done = DesktopOrganizer.effectiveOutcome(entry, item) == .complete || completing.contains(id)
                let name = organizer.catalog.project(item) ?? (item.project.isEmpty ? nil : item.project)
                let detail = OrganizerText.place(item, project: organizer.catalog.project(item))
                return ShellNotchTask(id: id, title: item.title, detail: detail, done: done, tint: Self.tint(name))
            }
        }
        feed.moreBlockTasks = 0
        feed.nextBlock = organizer.openSession == nil ? nil : organizer.nextBlockText()
        feed.activeTaskID = organizer.activeTask
        feed.switchTitle = organizer.runningBlock == nil ? nil
            : (organizer.openSession?.phase == "paused" ? "Reanudar y cambiar" : "Cambiar a esta tarea")
        feed.moreTasks = listed.more
        feed.join = organizer.joining.first.map { $0.event.title.nilIfEmpty ?? "la reunión" }
        feed.sky = Self.sky(organizer.runningBlock, now: date, calendar: calendar)
        keepAwake?.blockRunning(organizer.openSession != nil)
        if let keepAwake { feed.keepAwake = keepAwake.content }
        feed.canCreate = false // Diseño B: capturar es ⌥Espacio o ⌘K; el notch es un vistazo
        push()
    }
    private func push() { notch.updateFeed(feed) }

    /// A queued row whose write has now reached its origin (no write of it still pending, the origin agreeing): the
    /// notch hears it, so «pendiente de sincronizar» goes.
    private func confirmSynced(_ organizer: DesktopOrganizer) {
        guard !queuedSync.isEmpty else { return }
        let waiting = Set(organizer.tasks.units.flatMap { $0.writes.filter { $0.state == .pending }.map(\.taskID) })
        for (id, done) in queuedSync where !waiting.contains(id) {
            queuedSync[id] = nil
            guard let item = organizer.tasks.item(id: id) else { continue }
            if item.completed == done { notch.settleTask(id, done: done); continue }
            let unit = organizer.tasks.units.last { $0.writes.contains { $0.taskID == id } }
            // Undone before it was sent («Deshacer»): a cancellation, not a refusal — the row just shows the origin's state.
            // One that repeats is open again, on its next date: done, not refused.
            if unit?.status == .undone || unit?.status == .applied { notch.settleTask(id, done: item.completed); continue }
            // It left the queue refused: the row says why, from the write itself, and shows what the origin has.
            let reason = DesktopOrganizer.refusal(unit, source: OrganizerText.source(item)) ?? "\(OrganizerText.source(item)) no aceptó el cambio"
            notch.settleTask(id, done: item.completed, refusal: reason)
        }
    }

    nonisolated static let palette: [NSColor] = [0x5ED6A0, 0x9B8CFF, 0xFFB340, 0x6AA8FF, 0xF3A6C6, 0x4FD1C5].map {
        NSColor(srgbRed: CGFloat($0 >> 16 & 0xFF) / 255, green: CGFloat($0 >> 8 & 0xFF) / 255, blue: CGFloat($0 & 0xFF) / 255, alpha: 1)
    }
    /// «El color es la hora» from the block's start to now, on black: it stops at the evening's violet, which still reads.
    nonisolated static func sky(_ block: CalendarEvent?, now: Date, calendar: Calendar) -> [NSColor] {
        guard let block, let start = CalendarDates.parse(block.start), start < now else { return [] }
        let from = DayColor.hour(of: start, calendar: calendar), to = from + now.timeIntervalSince(start) / 3600
        return (0..<7).map { step in
            let color = DayColor.at(hour: min(21.3, from + (to - from) * Double(step) / 6))
            return NSColor(srgbRed: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: 1)
        }
    }
    /// A project's circle color: stable for its name (projects carry no color of their own).
    nonisolated static func tint(_ project: String?) -> NSColor? {
        guard let project, !project.isEmpty else { return nil }
        let hash = project.unicodeScalars.reduce(UInt32(5381)) { ($0 << 5) &+ $0 &+ $1.value }
        return palette[Int(hash % UInt32(palette.count))]
    }
    nonisolated static func day(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Today's tasks as the column's «Hoy» lists them: overdue and today's open ones (by time, then priority), then
    /// today's done ones. Subtasks whose parent is listed stay out. At most `limit` open and `limit` done rows.
    nonisolated static func tasks(_ items: [TaskItem], now: Date, calendar: Calendar, limit: Int = 12, active: String? = nil,
                                  context: TaskColumnContext = TaskColumnContext(), first: @escaping (TaskItem) -> Bool = { _ in false },
                                  project: (TaskItem) -> String?, configured: (TaskItem) -> String? = { _ in nil })
        -> (tasks: [ShellNotchTask], more: Int, done: Int, total: Int) {
        // Gestor's tasks not loaded yet are placeholders in the window; the notch has nothing to act on for them.
        let placeholders = Set(context.today?.missing.map(\.id) ?? [])
        let ordered = context.agenda(items, today: now, calendar: calendar, first: first).filter { !placeholders.contains($0.id) }
        var open = ordered.filter { !$0.completed }
        let done = ordered.filter(\.completed)
        // The task being worked on keeps a place: past the limit it takes the last one.
        if limit > 0, let index = open.firstIndex(where: { $0.id == active }), index >= limit { open.insert(open.remove(at: index), at: limit - 1) }
        func row(_ item: TaskItem) -> ShellNotchTask {
            let name = project(item)
            var parts = [OrganizerText.place(item, project: configured(item))]
            if !item.completed, let date = item.due?.date, date < day(now, calendar) { parts.append("atrasada") }
            return ShellNotchTask(id: item.id, title: item.title, detail: parts.joined(separator: " · "), done: item.completed, tint: tint(name))
        }
        let shown = open.prefix(limit).map(row) + done.prefix(limit).map(row)
        return (shown, max(0, open.count - limit), done.count, open.count + done.count)
    }
}
