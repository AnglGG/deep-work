import AppKit
import TasksDomain
import TasksUI
import ActivityDomain
import AppShell

/// The notch's tabs fed by the organizer: today's tasks (complete and create write to Todoist/Notion through the
/// organizer), «Ritmo» (tasks, focus and iPhone) and what plays in any app.
/// Everything heavy runs off the main thread and only when it is needed: the player stream only while the app runs,
/// the task feed on the organizer's own renders.
@MainActor final class OrganizerNotch {
    let notch: SystemNotchSurface
    weak var organizer: DesktopOrganizer?
    let nowPlaying: NowPlayingAdapter?
    let now: () -> Date
    private var feed = ShellNotchFeed()
    /// Completed from the notch and still being written: shown as done until the write ends (a failure reopens it).
    private var completing: Set<String> = []
    /// Deleted from the notch and still being written: left out of the list; a refusal brings it back with its reason.
    private var deleting: Set<String> = []
    private var refusals: [String: String] = [:]
    /// The last delete's «Deshacer», shown over Tareas until it runs or `undoVisible` passes.
    private var pendingUndo: (token: Int, run: () -> Void)?
    private var undoCount = 0
    var undoVisible: TimeInterval = 8

    init(notch: SystemNotchSurface, organizer: DesktopOrganizer, nowPlaying: NowPlayingAdapter?,
         now: @escaping () -> Date = Date.init) {
        self.notch = notch; self.organizer = organizer; self.nowPlaying = nowPlaying; self.now = now
        var events = ShellNotchEvents()
        events.complete = { [weak self, weak organizer] id in
            guard let self, let organizer else { return }
            self.completing.insert(id); self.refreshTasks()
            organizer.complete(id) { [weak self] in self?.completing.remove(id); self?.refreshTasks() }
        }
        events.switchTask = { [weak organizer] id in
            guard let organizer, organizer.activeTask != id, organizer.tasks.item(id: id)?.completed == false else { return }
            _ = organizer.switchToTask(id)
        }
        events.create = { [weak organizer] title in
            guard let organizer else { return }
            organizer.createFromColumn(title: title, due: TaskDue(date: Self.day(now(), organizer.calendar)))
        }
        events.media = { [weak nowPlaying] command in nowPlaying?.send(command) }
        events.discard = { [weak organizer] in organizer?.discardSession() }
        events.delete = { [weak self, weak organizer] id in
            guard let self, let organizer else { return }
            let title = organizer.tasks.item(id: id)?.title ?? ""
            self.deleting.insert(id); self.refusals[id] = nil; self.refreshTasks()
            organizer.deleteFromNotch(id) { [weak self] refusal, undo in
                guard let self else { return }
                self.deleting.remove(id); self.refusals[id] = refusal
                if let undo { self.offerUndo(title: title, undo) }
                self.refreshTasks()
            }
        }
        events.undoDelete = { [weak self] in self?.runUndo() }
        notch.events = events
        notch.tabsEnabled = true
        nowPlaying?.changed = { [weak self] value in self?.feed.nowPlaying = value; self?.push() }
        nowPlaying?.start()
        organizer.rendered = { [weak self] in self?.refreshTasks() }
        refreshTasks()
    }
    func stop() { nowPlaying?.stop() }

    /// «title · borrada · Deshacer» in the list's footer, right after the bin. A newer delete replaces it.
    private func offerUndo(title: String, _ undo: @escaping () -> Void) {
        undoCount += 1
        let token = undoCount
        pendingUndo = (token, undo)
        feed.tasksUndo = ShellNotchUndoNotice(text: "borrada", detail: title)
        DispatchQueue.main.asyncAfter(deadline: .now() + undoVisible) { [weak self] in
            guard let self, self.pendingUndo?.token == token else { return }
            self.pendingUndo = nil; self.feed.tasksUndo = nil; self.push()
        }
    }
    /// Runs once: the notice goes at once and the task comes back with the next render.
    private func runUndo() {
        guard let undo = pendingUndo else { return }
        pendingUndo = nil; feed.tasksUndo = nil; push()
        undo.run()
    }

    /// After each organizer render: cheap (a filter over the cached tasks); the view ignores an equal feed.
    func refreshTasks() {
        guard let organizer else { return }
        let date = now(), calendar = organizer.calendar
        let column = organizer.screen.column
        let blockTaskIDs = organizer.runningBlock.flatMap { organizer.state.blockTasks[$0.eventID]?.map(\.taskID) } ?? []
        let listed = Self.tasks(column.items, now: date, calendar: calendar, active: organizer.activeTask,
            blockTaskIDs: blockTaskIDs, context: column.context, first: { column.projects.isFirst($0.id) },
            project: { organizer.catalog.project($0) ?? ($0.project.isEmpty ? nil : $0.project) })
        feed.tasks = listed.tasks.filter { !deleting.contains($0.id) }.map { task in
            var task = task; if completing.contains(task.id) { task.done = true }; task.error = refusals[task.id]; return task
        }
        refusals = refusals.filter { id, _ in listed.tasks.contains { $0.id == id } }
        let focus = organizer.activeTask.flatMap { organizer.tasks.item(id: $0)?.title }
        feed.blockTask = focus == organizer.runtime.sessions.snapshot().active?.objective ? nil : focus
        feed.activeTaskID = organizer.activeTask
        feed.switchTitle = organizer.runningBlock == nil ? nil
            : (organizer.openSession?.phase == "paused" ? "Reanudar y cambiar" : "Cambiar a esta tarea")
        feed.moreTasks = listed.more
        feed.canCreate = false // Diseño B: capturar es ⌥Espacio o ⌘K; el notch es un vistazo
        let day = calendar.dateInterval(of: .day, for: date) ?? DateInterval(start: date, duration: 86_400)
        let phone = organizer.usage.filter { $0.device == .iphone && $0.end > day.start && $0.start < day.end }
        let usageCovers = organizer.visibleRange().contains(date)
        feed.rhythm = ShellNotchRhythm(tasksDone: listed.done, tasksTotal: listed.total,
            phoneMinutes: usageCovers && organizer.iPhoneMessage == nil
                ? Int((UsageTotals(intervals: phone, range: day).devices[.iphone] ?? 0) / 60) : nil)
        push()
    }
    private func push() { notch.updateFeed(feed) }

    nonisolated static let palette: [NSColor] = [0x5ED6A0, 0x9B8CFF, 0xFFB340, 0x6AA8FF, 0xF3A6C6, 0x4FD1C5].map {
        NSColor(srgbRed: CGFloat($0 >> 16 & 0xFF) / 255, green: CGFloat($0 >> 8 & 0xFF) / 255, blue: CGFloat($0 & 0xFF) / 255, alpha: 1)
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

    /// Today's tasks as the column's «Hoy» lists them: when a block is running, its open tasks lead the list in block
    /// order (even if undated or from another day) so switching and completing from fullscreen stays effortless; then
    /// overdue and today's open ones, then today's done ones. At most `limit` open and `limit` done rows.
    nonisolated static func tasks(_ items: [TaskItem], now: Date, calendar: Calendar, limit: Int = 12, active: String? = nil,
                                  blockTaskIDs: [String] = [],
                                  context: TaskColumnContext = TaskColumnContext(), first: (TaskItem) -> Bool = { _ in false },
                                  project: (TaskItem) -> String?)
        -> (tasks: [ShellNotchTask], more: Int, done: Int, total: Int) {
        let ordered = context.agenda(items, today: now, calendar: calendar, first: first)
        var open = ordered.filter { !$0.completed }
        let done = ordered.filter(\.completed)
        let blockSet = Set(blockTaskIDs)
        if !blockTaskIDs.isEmpty {
            let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let blockOpen = blockTaskIDs.compactMap { byID[$0] }.filter { !$0.completed }
            let activeFirst = blockOpen.filter { $0.id == active } + blockOpen.filter { $0.id != active }
            let rest = open.filter { !blockSet.contains($0.id) }
            open = activeFirst + rest
        }
        // The task being worked on keeps a place: past the limit it takes the last one.
        if limit > 0, let index = open.firstIndex(where: { $0.id == active }), index >= limit { open.insert(open.remove(at: index), at: limit - 1) }
        func row(_ item: TaskItem) -> ShellNotchTask {
            let name = project(item)
            var parts = [name, OrganizerText.source(item)].compactMap { $0 }
            if !item.completed, blockSet.contains(item.id) { parts.append("en este bloque") }
            if let minutes = item.estimateMinutes, !item.completed { parts.append("\(minutes) min") }
            if !item.completed, let date = item.due?.date, date < day(now, calendar) { parts.append("atrasada") }
            return ShellNotchTask(id: item.id, title: item.title, detail: parts.joined(separator: " · "), done: item.completed, tint: tint(name))
        }
        let shown = open.prefix(limit).map(row) + done.prefix(limit).map(row)
        return (shown, max(0, open.count - limit), done.count, open.count + done.count)
    }
}
