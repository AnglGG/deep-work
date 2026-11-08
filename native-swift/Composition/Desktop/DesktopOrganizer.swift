import AppKit
import NativeApp
import Sessions
import CalendarDomain
import TasksDomain
import TasksUI
import PlannerUI
import RoutinesDomain
import ActivityDomain
import AppShell
import SessionUI
import AssistantDomain
import AssistantUI
import CaptureDomain
import CaptureUI

/// Organizer state that is neither a task, a routine nor a session: lives in `Organizer/organizer-state.json`.
struct OrganizerState: Codable, Equatable {
    /// Session id → task id for sessions started from a task row or a task block.
    var sessionTasks: [String: String] = [:]
    var closeDay = CloseDay()
    init() {}
    /// Fields added later decode to their defaults, so an older file keeps its session links.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        sessionTasks = try values.decodeIfPresent([String: String].self, forKey: .sessionTasks) ?? [:]
        closeDay = try values.decodeIfPresent(CloseDay.self, forKey: .closeDay) ?? CloseDay()
    }
}

/// Composes the organizer window: tasks (engine), planner (calendar runtime, session ledger, routines, usage) and
/// their actions. Owns only presentation state and the small organizer state file.
@MainActor final class DesktopOrganizer {
    var services: OrganizerServices
    let screen: OrganizerScreen
    let tasks: OrganizerTasks
    let routines: RoutineStore
    let runtime: NativeRuntime
    let now: () -> Date
    weak var shell: ShellHost?
    weak var session: SessionScreen?
    var mode: PlannerMode = .day
    var anchor: Date
    var state = OrganizerState()
    private(set) var usage: [UsageInterval] = []
    private(set) var iPhoneMessage: String?
    private(set) var refreshing = false
    private(set) var reading = OrganizerReading()
    /// Google status of the last planner read (the calendar screen's own schedule is not refreshed here).
    private(set) var calendarQuery = CalendarQuery()
    /// The AI panel (conversation and proposals), inside `screen.aiPanel`.
    let composer = AIComposer(frame: NSRect(x: 0, y: 0, width: 380, height: 600))
    var aiTurn: Task<Void, Never>?
    var aiPlaces: ProposalPlaces?
    /// What «Deshacer» reverts after the last saved proposal.
    var proposalUndo: [OrganizerUndoStep] = []
    var dayChangeSteps: [String: [OrganizerUndoStep]] = [:]
    var waitingDayChanges: Set<String> = []
    /// Context of the proposals on screen (an AI flow's, or the inbox-shaped one of an MCP proposal).
    var aiContext: AssistantContext?
    /// Google versions (`CalendarEvent.fingerprint`) of the events that context was built from: a proposal only
    /// writes a block still in the version it saw.
    var proposalVersions: [String: String] = [:]
    /// Origin of each «Crear tarea» item of an MCP proposal (its project's origin, or the default one).
    var proposalOrigins: [String: TaskOrigin] = [:]
    /// ⌘K / ⌥Space content. `presentCapture` shows it; only the installed app sets a presenting closure.
    let capture: CapturePanelView
    var presentCapture: (CapturePanelView) -> Void = { _ in }
    /// Brings the window forward after an explicit request (notch notice, ⌘K result). No-op in fixtures.
    var showWindow: () -> Void = {}
    /// Copies the MCP command; the installed app writes the general pasteboard.
    var copyText: (String) -> Void = { _ in }
    /// The MCP command for Claude Code once the local server listens, or why it does not.
    var mcp: (command: String, token: String)?
    var mcpProblem: String?
    /// The session being watched to offer «Marcar hecha» when it ends.
    var watchedSession: String?
    /// What ⌥+▶ prepared in the session panel; the next start consumes it (task link and the block's plan).
    var pendingStart: OrganizerPendingStart?
    /// Re-applies the session panel's preparation (the app's calendar refresh), after `pendingStart` changes.
    var onPreparationChange: () -> Void = {}
    /// The organizer state file has been read: nothing writes it before (it would overwrite the saved links).
    private(set) var stateLoaded = false
    private var timer: Timer?
    private var closeTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var stateURL: URL { services.directory.appendingPathComponent("organizer-state.json") }
    var calendar: Calendar { services.calendar }

    init(services: OrganizerServices, runtime: NativeRuntime, now: @escaping () -> Date, dark: Bool = false) {
        self.services = services; self.runtime = runtime; self.now = now
        anchor = now()
        let engine = TaskSyncEngine(store: TaskStore(directory: services.directory), sources: services.sources, now: now, calendar: services.calendar)
        tasks = OrganizerTasks(engine: engine)
        routines = RoutineStore(directory: services.directory, calendar: services.calendar)
        let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: 300, height: 600), today: anchor, calendar: services.calendar, dark: dark)
        let planner = PlannerView(state: PlannerState(mode: .day, anchor: anchor, now: anchor, calendar: services.calendar), dark: dark)
        screen = OrganizerScreen(column: column, planner: planner, dark: dark)
        capture = CapturePanelView(context: CaptureContext(now: anchor, calendar: services.calendar, projects: [],
            defaultDestination: CaptureDestination(id: "", label: "")))
        tasks.onChange = { [weak self] in self?.reconcileDayChanges(); self?.render() }
        connectActions()
        connectAssistant()
        connectCapture()
        screen.onSkip = { [weak self] in self?.skipCloseDay() }
    }

    // MARK: Lifecycle

    /// Loads local files and the first refresh off the main thread; the window shows cached data meanwhile.
    func start() async {
        if let load = services.configure {
            configure(await withCheckedContinuation { done in Self.configuration.async { done.resume(returning: load()) } })
        }
        let directory = services.directory, stateURL = stateURL, routines = routines
        let loaded = await Task.detached { () -> (OrganizerState, String?) in
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let state = (try? Data(contentsOf: stateURL)).flatMap { try? JSONDecoder().decode(OrganizerState.self, from: $0) } ?? OrganizerState()
            do { try routines.load(); return (state, nil) } catch { return (state, String(describing: error)) }
        }.value
        state = loaded.0; stateLoaded = true
        if let error = loaded.1 { shell?.notify("No se pudieron leer las rutinas: " + error) }
        sessionChanged()
        render()
        await refresh()
        timer = Timer.scheduledTimer(withTimeInterval: services.refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        closeTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.advanceCloseDay() }
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        })
    }

    private static let configuration = DispatchQueue(label: "deepwork.organizer.configuration", qos: .userInitiated)

    /// Origins read at start: the engine keeps its store and the order of its chain.
    func configure(_ value: OrganizerConfigured) {
        services.sources = value.sources; services.origins = value.origins
        services.createIn = value.createIn; services.notionWorkspaces = value.notionWorkspaces
        tasks.replace(TaskSyncEngine(store: tasks.store, sources: value.sources, now: now, calendar: services.calendar))
        renderStatus()
    }

    func stop() {
        timer?.invalidate(); timer = nil; closeTimer?.invalidate(); closeTimer = nil
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
    }

    /// Tasks from every origin, then usage of the visible range. Never blocks the main thread.
    func refresh() async {
        guard !refreshing else { return }
        refreshing = true; render()
        await tasks.refresh(now: now())
        await readUsage()
        refreshing = false; render()
    }

    func readUsage() async {
        let range = visibleRange(), mac = services.macUsage, phone = services.iPhoneUsage
        let start = mode == .week ? (calendar.dateInterval(of: .month, for: anchor)?.start ?? range.start) : range.start
        let end = max(range.end, mode == .week ? (calendar.dateInterval(of: .month, for: anchor)?.end ?? range.end) : range.end)
        let (intervals, message) = await Task.detached { () -> ([UsageInterval], String?) in
            var all = mac(start, end), message: String?
            switch phone(start) {
            case let .success(values): all += values.filter { $0.end > start && $0.start < end }
            case let .failure(error): message = error.message
            }
            return (all, message)
        }.value
        usage = intervals; iPhoneMessage = message
    }

    func saveState() {
        do {
            try FileManager.default.createDirectory(at: services.directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
        } catch { shell?.notify("No se pudo guardar el estado del organizador.") }
    }

    // MARK: Rendering

    func visibleRange(mode: PlannerMode? = nil, anchor: Date? = nil) -> DateInterval {
        let mode = mode ?? self.mode, anchor = anchor ?? self.anchor
        let first = mode == .week ? (calendar.dateInterval(of: .weekOfYear, for: anchor)?.start ?? anchor) : calendar.startOfDay(for: anchor)
        return DateInterval(start: first, end: calendar.date(byAdding: .day, value: mode.days, to: first)!)
    }

    func read(_ range: DateInterval) -> OrganizerReading {
        let controller = runtime.calendar
        let query = controller.events(in: CalendarRange(start: range.start, end: range.end)), events = query.events
        if range == visibleRange() { calendarQuery = query }
        var reading = OrganizerReading()
        reading.events = events
        reading.kinds = Dictionary(events.map { ($0.eventID, controller.workKind($0)) }, uniquingKeysWith: { a, _ in a })
        reading.records = runtime.sessions.records() + (runtime.sessions.snapshot().active.map { [$0] } ?? [])
        reading.routines = routines.occurrences(from: range.start, to: range.end)
        reading.streaks = Dictionary(routines.routines.map { ($0.id, routines.streak(id: $0.id, today: now())) }, uniquingKeysWith: { a, _ in a })
        reading.usage = usage.filter { $0.end > range.start && $0.start < range.end }
        reading.tasks = tasks.items
        reading.sessionTasks = state.sessionTasks
        return reading
    }

    func render() {
        let now = now(), range = visibleRange()
        reading = read(range)
        var planner = PlannerState(mode: mode, anchor: anchor, now: now, items: OrganizerPlan.items(reading, now: now) + proposalItems(), calendar: calendar)
        if mode == .week {
            let month = calendar.dateInterval(of: .month, for: anchor) ?? range
            let monthReading = read(month)
            planner.review = PlannerReview(week: OrganizerPlan.figures(reading, range: range, now: now, completed: completed(in: range)),
                month: OrganizerPlan.figures(monthReading, range: month, now: now, completed: completed(in: month)))
        }
        let today = todayItems(now)
        let capacity = OrganizerCapacity(items: today, tasks: tasks.items, now: now, calendar: calendar)
        if !capacity.risk.isEmpty { planner.risk = PlannerRisk(tasks: capacity.risk) }
        screen.planner.update(planner)
        screen.column.update(items: tasks.items, today: now, states: tasks.rowStates(since: calendar.startOfDay(for: now)),
            aiMode: screen.aiOpen, capacity: TaskCapacity(committedMinutes: capacity.committed, freeMinutes: capacity.free))
        renderStatus()
        screen.refreshOverlay()
    }

    /// Today's planner items, whatever range is visible (capacity and risk are about today).
    func todayItems(_ now: Date) -> [PlannerItem] {
        let today = visibleRange(mode: .day, anchor: now)
        if visibleRange().contains(now) { return OrganizerPlan.items(reading, now: now).filter { $0.end > today.start && $0.start < today.end } }
        return OrganizerPlan.items(read(today), now: now)
    }

    func completed(in range: DateInterval) -> Int {
        tasks.units.filter { unit in
            guard let at = unit.confirmedAt, range.contains(at), unit.status == .applied else { return false }
            return unit.writes.contains { $0.change == .complete }
        }.count
    }

    func renderStatus() {
        var lines: [String] = [], warning = false
        let errors = tasks.sourceErrors
        for origin in services.origins {
            if let off = origin.off { lines.append("\(origin.name): \(off)"); continue }
            if let key = origin.cursorKey, errors[key] != nil { lines.append("\(origin.name): no se pudo actualizar"); warning = true; continue }
            lines.append("\(origin.name): " + (tasks.refreshedAt == nil ? "actualizando…" : "al día"))
        }
        lines.append("Google Calendar: " + runtime.calendar.queryText(calendarQuery))
        if calendarQuery.status == "error" { warning = true }
        if let iPhoneMessage { lines.append("iPhone: " + iPhoneMessage) }
        if let mcpProblem { lines.append("MCP: " + mcpProblem); warning = true }
        if let error = tasks.persistError ?? tasks.loadError { lines.append("Registro local de tareas: " + error); warning = true }
        let pending = tasks.units.filter(\.status.isPending).count
        if pending > 0 { lines.append(pending == 1 ? "1 cambio sin guardar todavía" : "\(pending) cambios sin guardar todavía") }
        let title = refreshing ? "Actualizando…" : pending > 0 ? (pending == 1 ? "1 sin guardar" : "\(pending) sin guardar") : warning ? "Revisar" : "Al día"
        screen.setStatus(title, warning: warning && !refreshing, detail: lines)
    }

    // MARK: Actions

    func connectActions() {
        let column = screen.column, planner = screen.planner
        column.onComplete = { [weak self] id in self?.complete(id) }
        column.onEdit = { [weak self] id, changes in self?.edit(id, changes) }
        column.onKeepMine = { [weak self] id in self?.keepMine(id) }
        column.onStart = { [weak self] id, minutes, option in self?.startTask(id, minutes: minutes, option: option) }
        planner.onRangeChange = { [weak self] mode, anchor in
            guard let self else { return }
            self.mode = mode; self.anchor = anchor; render()
            Task { await self.readUsage(); self.render() }
        }
        planner.onStart = { [weak self] id in self?.startBlock(id, option: false) }
        planner.onOpenSession = { [weak self] id in self?.startBlock(id, option: true) }
        planner.onToggleRoutine = { [weak self] id in self?.toggleRoutine(id) }
        planner.onCreateBlock = { [weak self] start, end in self?.createBlock(title: "Nuevo bloque", start: start, end: end, taskID: nil) }
        planner.onDropTask = { [weak self] id, start in self?.dropTask(id, at: start) }
        planner.onChangeBlock = { [weak self] id, start, end in self?.changeBlock(id, start: start, end: end) }
    }

    /// Confirms one unit through the engine and offers its undo with the shell's notice.
    func write(_ unit: TaskWriteUnit, notice: String, after: (() -> Void)? = nil) {
        Task {
            guard let stored = await tasks.confirm(unit) else { return }
            after?()
            guard stored.writes.contains(where: { $0.state == .applied || $0.state == .pending }) else { return }
            shell?.offerUndo(notice) { [weak self] in
                Task { _ = await self?.tasks.undo(unitID: stored.id) }
            }
        }
    }

    func complete(_ id: String) {
        guard let item = tasks.item(id: id) else { return }
        let change: TaskChange = item.completed ? .uncomplete : .complete
        write(TaskWriteUnit(title: item.title, writes: [TaskWrite(change, taskID: id)]),
            notice: item.completed ? "Reabierta en \(OrganizerText.source(item))." : "Hecha en \(OrganizerText.source(item)).")
    }

    func edit(_ id: String, _ changes: [TaskChange]) {
        guard let item = tasks.item(id: id), !changes.isEmpty else { return }
        write(TaskWriteUnit(title: item.title, writes: changes.map { TaskWrite($0, taskID: id) }), notice: "Guardada en \(OrganizerText.source(item)).")
    }

    /// «Quedarme con esta»: sends Deep Work's value again over the one changed in the origin.
    func keepMine(_ id: String) {
        guard let item = tasks.item(id: id),
              let unit = tasks.units.last(where: { $0.writes.contains { $0.taskID == id && { if case .conflict = $0.state { true } else { false } }($0) } }) else { return }
        let changes = unit.writes.filter { $0.taskID == id }.filter { if case .conflict = $0.state { true } else { false } }.map(\.change)
        write(TaskWriteUnit(title: item.title, writes: changes.map { TaskWrite($0, taskID: id) }), notice: "Guardada tu versión en \(OrganizerText.source(item)).")
    }

    /// ▶ on a row: the existing timer with the task's minutes; ⌥ opens the session panel prepared instead.
    func startTask(_ id: String, minutes: Int?, option: Bool) {
        guard let item = tasks.item(id: id) else { return }
        let block = reading.events.first { OrganizerPlan.taskID(url: $0.url) == id && CalendarDates.parse($0.end).map { $0 > now() } == true }
        let kind = block.map { runtime.calendar.workKind($0) == "shallow" ? "shallow" : "deep" } ?? "deep"
        let duration = minutes ?? item.estimateMinutes ?? block.flatMap(blockMinutes) ?? 45
        startSession(title: item.title, minutes: duration, kind: kind, taskID: id, option: option)
    }

    func startSession(title: String, minutes: Int, kind: String, taskID: String?, option: Bool, block: CalendarEvent? = nil) {
        do {
            guard runtime.sessions.snapshot().active == nil else { shell?.notify("Termina la sesión actual antes de empezar otra."); return }
            try runtime.commands.configure(SessionConfiguration(minutes: max(1, min(minutes, 480)), mode: "timer", kind: kind))
            setPendingStart(option ? OrganizerPendingStart(taskID: taskID, block: block, title: title, calendar: runtime.calendar) : nil)
            if option { session?.setObjective(title); shell?.navigate(.session); return }
            try runtime.commands.start(objective: title)
            linkActiveSession(taskID)
        } catch { shell?.notify(error.localizedDescription) }
    }

    func setPendingStart(_ pending: OrganizerPendingStart?) {
        guard pending != nil || pendingStart != nil else { return }
        pendingStart = pending; onPreparationChange()
    }

    /// A session started from the panel after ⌥+▶ takes the prepared task link.
    func consumePendingStart() {
        guard let pending = pendingStart, let active = runtime.sessions.snapshot().active, active.phase != "finished" else { return }
        if let taskID = pending.taskID, state.sessionTasks[active.id] == nil { state.sessionTasks[active.id] = taskID; saveState() }
        setPendingStart(nil)
    }

    func linkActiveSession(_ taskID: String?) {
        guard let taskID, let id = runtime.sessions.snapshot().active?.id else { return }
        state.sessionTasks[id] = taskID; saveState()
    }

    func blockMinutes(_ event: CalendarEvent) -> Int? {
        guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return nil }
        return Int(end.timeIntervalSince(start) / 60)
    }

    /// ▶ on a block: the prepared session of that block (its duration and type); ⌥ opens the session panel.
    func startBlock(_ id: String, option: Bool) {
        guard let event = reading.events.first(where: { $0.eventID == id }) else { return }
        let taskID = OrganizerPlan.taskID(url: event.url), title = taskID.flatMap { tasks.item(id: $0)?.title } ?? event.title
        let kind = runtime.calendar.workKind(event) == "shallow" ? "shallow" : "deep"
        guard !option else { startSession(title: title, minutes: blockMinutes(event) ?? 45, kind: kind, taskID: taskID, option: true, block: event); return }
        do {
            guard runtime.sessions.snapshot().active == nil else { shell?.notify("Termina la sesión actual antes de empezar otra."); return }
            setPendingStart(nil)
            try runtime.commands.startPrepared(runtime.calendar.preparedSession(event, fromSchedule: true, objective: title))
            linkActiveSession(taskID)
        } catch { shell?.notify(error.localizedDescription) }
    }

    func toggleRoutine(_ id: String) {
        guard let routine = OrganizerPlan.routine(itemID: id) else { return }
        do {
            let undo = try routines.toggle(id: routine.id, day: routine.day)
            render()
            shell?.offerUndo("Rutina actualizada.") { [weak self] in try self?.routines.undo(undo); self?.render() }
        } catch { shell?.notify("No se pudo guardar la rutina.") }
    }

    func dropTask(_ id: String, at start: Date) {
        guard let item = tasks.item(id: id) else { return }
        let minutes = item.estimateMinutes ?? 60
        createBlock(title: item.title, start: start, end: start.addingTimeInterval(TimeInterval(minutes * 60)), taskID: id)
    }

    func createBlock(title: String, start: Date, end: Date, taskID: String?) {
        do {
            try runtime.calendar.create(title: title, start: CalendarDates.text(start), end: CalendarDates.text(end), kind: "deep",
                url: taskID.map(OrganizerPlan.blockURL) ?? "")
            render()
            shell?.offerUndo("Bloque creado en Google Calendar.") { [weak self] in try self?.runtime.calendar.undo(); self?.render() }
        } catch { shell?.notify(error.localizedDescription) }
    }

    /// Moves or resizes an own block. Moving a task's block to another day also moves the task's day in its origin.
    func changeBlock(_ id: String, start: Date, end: Date) {
        guard let event = reading.events.first(where: { $0.eventID == id }) else { return }
        do {
            try runtime.calendar.edit(event, title: event.title, start: CalendarDates.text(start), end: CalendarDates.text(end))
            render()
            let oldDay = CalendarDates.parse(event.start).map { calendar.startOfDay(for: $0) }
            if let taskID = OrganizerPlan.taskID(url: event.url), let item = tasks.item(id: taskID), let oldDay,
               oldDay != calendar.startOfDay(for: start), item.due?.date == RoutineDays.key(oldDay, calendar) {
                let due = TaskDue(date: RoutineDays.key(start, calendar), time: item.due?.time)
                Task {
                    let unit = await tasks.confirm(TaskWriteUnit(title: item.title, writes: [TaskWrite(.setDue(due), taskID: taskID)]))
                    shell?.offerUndo("Bloque y tarea movidos.") { [weak self] in
                        try self?.runtime.calendar.undo(); self?.render()
                        if let unit { Task { _ = await self?.tasks.undo(unitID: unit.id) } }
                    }
                }
            } else {
                shell?.offerUndo("Bloque movido.") { [weak self] in try self?.runtime.calendar.undo(); self?.render() }
            }
        } catch { shell?.notify(error.localizedDescription); render() }
    }
}

/// ⌥+▶'s preparation of the session panel: the task to link and, from a block, the block's plan, revalidated at
/// start like the calendar's own preparation.
final class OrganizerPendingStart: SessionPreparationSource {
    let taskID: String?, block: CalendarEvent?, title: String
    let calendar: CalendarController
    init(taskID: String?, block: CalendarEvent?, title: String, calendar: CalendarController) {
        self.taskID = taskID; self.block = block; self.title = title; self.calendar = calendar
    }
    func revalidate() throws -> PreparedSession? {
        try block.map { try calendar.preparedSession($0, fromSchedule: true, objective: title) }
    }
}

/// Day capacity and tasks at risk, with the free-time rule of ORGANIZER-VERIFICATION («Tiempo libre»): gaps of at
/// least 30 min in the working hours (8:00–20:00), from now, minus events, routines and blocks.
struct OrganizerCapacity {
    static let workStart = 8, workEnd = 20, minimumGap: TimeInterval = 30 * 60
    var committed = 0, free = 0
    var risk: [String] = []

    /// Free gaps of `day` from now: working hours minus events, routines and blocks, each at least 30 min.
    static func gaps(items: [PlannerItem], day: Date, now: Date, calendar: Calendar) -> [DateInterval] {
        // Wall-clock hours (by setting, not adding): days with a DST change have 23 or 25 hours.
        let open = calendar.date(bySettingHour: workStart, minute: 0, second: 0, of: day)!, close = calendar.date(bySettingHour: workEnd, minute: 0, second: 0, of: day)!
        let busy = items.filter { $0.kind != .session && $0.kind != .proposal }
            .map { DateInterval(start: max($0.start, open), end: max(max($0.start, open), min($0.end, close))) }
            .sorted { $0.start < $1.start }
        var cursor = max(now, open), gaps: [DateInterval] = []
        for interval in busy where interval.end > cursor {
            if interval.start > cursor { gaps.append(DateInterval(start: cursor, end: interval.start)) }
            cursor = max(cursor, interval.end)
        }
        if close > cursor { gaps.append(DateInterval(start: cursor, end: close)) }
        return gaps.filter { $0.duration >= minimumGap }
    }

    init(items: [PlannerItem], tasks: [TaskItem], now: Date, calendar: Calendar) {
        free = Int(Self.gaps(items: items, day: calendar.startOfDay(for: now), now: now, calendar: calendar).reduce(0) { $0 + $1.duration } / 60)
        let todayKey = RoutineDays.key(now, calendar)
        let due = tasks.filter { !$0.completed && ($0.due?.date ?? "9999") <= todayKey }
        committed = due.compactMap(\.estimateMinutes).reduce(0, +)
        for task in due where task.due?.date == todayKey {
            guard let estimate = task.estimateMinutes else { continue }
            let planned = items.filter { $0.kind == .block && $0.taskID == task.id && $0.start >= now }.reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start) / 60) }
            if estimate - planned > free { risk.append(task.title) }
        }
    }
}
