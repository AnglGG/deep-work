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
import CaptureDomain
import MotionSystem
import CaptureUI

/// Organizer state that is neither a task, a routine nor a session: lives in `Organizer/organizer-state.json`.
/// Keys of retired features in an older file (`closeDay`, `gestorPlans`) are ignored when it is read.
struct OrganizerState: Codable, Equatable {
    /// Session id → task id for sessions started from a task row or a task block.
    var sessionTasks: [String: String] = [:]
    /// The column's project filter (empty: every project) and «Agrupar por proyecto», remembered between launches.
    var projectFilter: [String] = []
    var groupByProject = false
    /// Apps that are not a distraction in one block or session («Permitir aquí»): its id → bundle IDs.
    var distractionAllowed: [String: [String]] = [:]
    /// The distraction list as edited in Ajustes; nil: the standard list.
    var distractions: DistractionList?
    /// «Repaso del día»: the day it last opened and whether it was answered.
    var dayReview = DayReviewState()
    /// Tasks worked on in parallel inside a block: Google event id → each task's attention and outcome.
    var blockTasks: [String: [BlockTask]] = [:]
    /// Session id → the task Ángel was on from each moment (nil: none), for real time per task.
    var focusSwitches: [String: [FocusSwitch]] = [:]
    /// Task id → when Deep Work saw it done (checkbox, «Completado», or done/«En revisión» on a refresh).
    var tasksDone: [String: Date] = [:]
    /// Block (event id) holding tasks → its local day, for the day log.
    var blockDays: [String: String] = [:]
    /// The usage strip beside the blocks («Mostrar la franja de uso en la cuadrícula»); off by default.
    var usageStrip = false
    /// Mobile captures already created in their origin (bandeja/ in the plan folder), newest last, at most 500.
    var importedCaptures: [String] = []
    init() {}
    /// Fields added later decode to their defaults, so an older file keeps its session links.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        sessionTasks = try values.decodeIfPresent([String: String].self, forKey: .sessionTasks) ?? [:]
        projectFilter = try values.decodeIfPresent([String].self, forKey: .projectFilter) ?? []
        groupByProject = try values.decodeIfPresent(Bool.self, forKey: .groupByProject) ?? false
        distractionAllowed = try values.decodeIfPresent([String: [String]].self, forKey: .distractionAllowed) ?? [:]
        distractions = try values.decodeIfPresent(DistractionList.self, forKey: .distractions)
        dayReview = try values.decodeIfPresent(DayReviewState.self, forKey: .dayReview) ?? DayReviewState()
        blockTasks = try values.decodeIfPresent([String: [BlockTask]].self, forKey: .blockTasks) ?? [:]
        focusSwitches = (try? values.decodeIfPresent([String: [FocusSwitch]].self, forKey: .focusSwitches)) ?? [:]
        tasksDone = (try? values.decodeIfPresent([String: Date].self, forKey: .tasksDone)) ?? [:]
        blockDays = (try? values.decodeIfPresent([String: String].self, forKey: .blockDays)) ?? [:]
        usageStrip = (try? values.decodeIfPresent(Bool.self, forKey: .usageStrip)) ?? false
        importedCaptures = (try? values.decodeIfPresent([String].self, forKey: .importedCaptures)) ?? []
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
    /// The shell routes keys to the block editor and the planner (⌘E, ⌘D, ⌘C, ⌘V, ⌫, esc) before its own shortcuts.
    weak var shell: ShellHost? { didSet { connectKeys() } }
    weak var session: SessionScreen?
    /// «3 días» by default (Main).
    /// Diseño B: the day (⌘2 and ⌘3 show three days and the week).
    var mode: PlannerMode = .day
    /// Tasks whose risk notice was answered with «Ignorar» (until the app restarts).
    var riskIgnored: Set<String> = []
    private var riskDay: Date?
    /// «Repaso del día» is docked beside the calendar.
    var dayReviewOpen = false
    /// Deadlines whose free time no longer covers them, as last assessed (their marks take the warning colour).
    var deadlineRisk: Set<String> = []
    var anchor: Date
    var state = OrganizerState()
    /// Projects and their lists (`organizer.json`); written back by Ajustes to `projectsFile` (nil: memory only).
    var catalog = ProjectCatalog()
    var projectsFile: URL?
    private(set) var usage: [UsageInterval] = []
    private(set) var iPhoneMessage: String?
    private(set) var refreshing = false
    private(set) var reading = OrganizerReading()
    /// The Google pill of the bar («Reconectar Google», «Abriendo Google…»), when Google needs Ángel.
    var googleNotice: OrganizerNotice?
    var retryMoves: [String: (original: CalendarEvent, start: Date, end: Date)] = [:]
    var blockWrites: [String: (token: UUID, status: PlannerItem.WriteStatus)] = [:]
    /// The last events Google gave (any range read since start) and when: shown «sin actualizar» while Google
    /// needs signing in again (Reconectar).
    var googleCache: [CalendarEvent] = []
    var googleUpdated: Date?
    /// Google status of the last planner read (the calendar screen's own schedule is not refreshed here).
    private(set) var calendarQuery = CalendarQuery()
    /// ⌘K / ⌥Space content. `presentCapture` shows it; only the installed app sets a presenting closure.
    let capture: CapturePanelView
    var presentCapture: (CapturePanelView) -> Void = { _ in }
    /// Brings the window forward after an explicit request (notch notice, ⌘K result). No-op in fixtures.
    var showWindow: () -> Void = {}
    /// After every render: the notch refreshes its «Tareas» and «Ritmo» from the same data. No-op in fixtures.
    var rendered: () -> Void = {}
    /// «Unirse con Google Meet», «Abrir ↗»: the installed app opens the link in the browser. No-op in fixtures.
    var openURL: (URL) -> Void = { _ in }
    /// ⌘C on a block: the event ⌘V pastes (in memory, never the general pasteboard).
    var blockClipboard: CalendarEvent?
    var planReturnID: String?
    var resultReturn: (tab: TaskTab, mode: PlannerMode, anchor: Date, column: CGFloat, planner: CGFloat)?
    /// The last «Deshacer» offered (`offerUndo`) while its toast lasts: a new drag folds the toast and keeps it on ⌘Z.
    var liveUndo: (token: UUID, action: () throws -> Void, deadline: Date)?
    /// «Cambiar logo… · Imagen…»: the installed app shows an open panel; fixtures answer nil.
    var projectImageChooser: (@escaping (String?) -> Void) -> Void = { $0(nil) }
    /// The Ajustes tab the next opening shows (back to General once shown).
    var settingsTab: OrganizerSettingsTab = .calendars
    /// The session being watched to offer «Marcar hecha» when it ends.
    var watchedSession: String?
    /// Called once when the watched session ends, wherever it was finished (app, notch, T3). Production opens its
    /// closing in T3 (`T3CloseTrigger`); a no-op otherwise.
    var onSessionFinished: (String) -> Void = { _ in }
    /// Today's list from Gestor (`propuestas/dia-*.json`), read after each task refresh; nil when there is none.
    var gestorToday: GestorDay?
    /// Why today's file was refused, shown only in the sync detail.
    var gestorProblem: String?
    /// What the mobile inbox could not import yet (sync detail only).
    var inboxNote: String?
    /// The day log (`registro/`): a write is pending, how long events gather before it, writes sent, last bodies.
    var logPending = false
    /// Days touched by the events waiting for that write.
    var logDays = Set<Date>()
    var logDelay: TimeInterval = 2
    var logWrites = 0
    var lastLog: [String: Data] = [:]
    /// Distraction alerts during the deep session and its summary at the end (OrganizerDistractions).
    let distractionWatch = OrganizerDistractionWatch()
    /// The organizer state file has been read: nothing writes it before (it would overwrite the saved links).
    private(set) var stateLoaded = false
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var stateURL: URL { services.directory.appendingPathComponent("organizer-state.json") }
    var calendar: Calendar { services.calendar }

    init(services: OrganizerServices, runtime: NativeRuntime, now: @escaping () -> Date) {
        self.services = services; self.runtime = runtime; self.now = now
        anchor = now()
        let engine = TaskSyncEngine(store: TaskStore(directory: services.directory), sources: services.sources, now: now, calendar: services.calendar)
        tasks = OrganizerTasks(engine: engine)
        routines = RoutineStore(directory: services.directory, calendar: services.calendar)
        let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: OrganizerScreen.columnWidth, height: 600), today: anchor, calendar: services.calendar)
        let planner = PlannerView(state: PlannerState(mode: .day, anchor: anchor, now: anchor, calendar: services.calendar))
        screen = OrganizerScreen(column: column, planner: planner)
        capture = CapturePanelView(context: CaptureContext(now: anchor, calendar: services.calendar, projects: [],
            defaultDestination: CaptureDestination(id: "", label: "")))
        tasks.onChange = { [weak self] in self?.render() }
        connectActions()
        connectProjects()
        connectCapture()
        screen.onRetry = { [weak self] in Task { await self?.refresh() } }
        screen.onTheme = { [weak self] in self?.toggleTheme() }
        screen.onSettings = { [weak self] in self?.settingsTab = .calendars; self?.shell?.showCalendarSettings() }
        screen.themeMenu = { [weak self] in self?.themeMenu() ?? NSMenu() }
        planner.showsLegend = false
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
        Theme.watchContrast()
        render()
        await refresh()
        await rewriteYesterday()
        timer = Timer.scheduledTimer(withTimeInterval: services.refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshOnSchedule() }
        }
        // The system may group it with other wake-ups: nothing here needs the exact second.
        timer?.tolerance = services.refreshInterval / 10
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.runtime.calendar.setForeground(true)
                await self?.refresh()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.runtime.calendar.setForeground(false) }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.runtime.calendar.syncNow(force: true) }
        })
    }

    private static let configuration = DispatchQueue(label: "deepwork.organizer.configuration", qos: .userInitiated)

    /// Origins read at start: the engine keeps its store and the order of its chain.
    func configure(_ value: OrganizerConfigured) {
        services.sources = value.sources; services.origins = value.origins
        services.createIn = value.createIn; services.notionWorkspaces = value.notionWorkspaces
        catalog = value.catalog; projectsFile = value.projectsFile
        tasks.replace(TaskSyncEngine(store: tasks.store, sources: value.sources, now: now, calendar: services.calendar))
        renderStatus()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        observers.forEach {
            NotificationCenter.default.removeObserver($0)
            NSWorkspace.shared.notificationCenter.removeObserver($0)
        }
        observers = []
    }

    /// Scheduled refreshes skipped since the last one that ran.
    private(set) var skippedRefreshes = 0
    static let restingTicks = 5
    /// With the window out of sight and no session running nobody is looking at this data: it is read one tick
    /// in five. Coming back to the app refreshes at once.
    func refreshOnSchedule() async {
        if shell?.windowVisible != true, watchedSession == nil, skippedRefreshes < Self.restingTicks - 1 {
            skippedRefreshes += 1; return
        }
        await refresh()
    }
    func refreshIfResting() async { if skippedRefreshes > 0 { await refresh() } }

    /// Tasks from every origin, then usage of the visible range. Never blocks the main thread.
    func refresh() async {
        guard !refreshing else { return }
        skippedRefreshes = 0
        refreshing = true; render()
        await tasks.refresh(now: now())
        await readToday()
        await importInbox()
        followFinished()
        await readUsage()
        deadlineRisk = Set(assessDeadlines(now()).filter(\.risk).map(\.id))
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
        usage = UsageNames.named(intervals); iPhoneMessage = message
    }

    /// A block its session rewrote in Google (its first stretch, marked as the session's) is shown as it was planned:
    /// the plan's hours, title and notes on the same event id, so the planner, ↻ and the block's tasks keep it.
    static func planned(_ events: [CalendarEvent], records: [SessionRecord]) -> ([CalendarEvent], [String: CalendarEvent]) {
        // Matched as the drawing matches a session to its block: by calendar key, or by event id (the session may keep
        // the event under another calendar key).
        var plans: [String: CalendarEvent] = [:], ids: [String: CalendarEvent] = [:], worked: [String: CalendarEvent] = [:]
        for record in records { if let plan = PlannedEvents.event(record) { plans[plan.planKey] = plan; ids[plan.eventID] = plan } }
        let shown = events.map { event -> CalendarEvent in
            guard event.isSegment, !event.url.hasPrefix("deepwork://session/"),
                  let plan = plans[event.planKey] ?? ids[event.eventID] else { return event }
            worked[event.eventID] = event
            var view = event
            view.start = plan.start; view.end = plan.end; view.title = plan.title; view.notes = plan.notes
            return view
        }
        return (shown, worked)
    }

    /// A block that holds worked time in Google: it changes only through its session (History brings the plan back).
    func refusesWorked(_ id: String) -> Bool {
        guard reading.worked[id] != nil else { return false }
        shell?.notify("Este bloque ya guarda en Google lo trabajado. Para recuperar el plan, borra su sesión en Historial.")
        return true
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
        let query = controller.events(in: CalendarRange(start: range.start, end: range.end))
        var events = query.events, stale = false
        let inRange: (CalendarEvent) -> Bool = { event in
            guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return false }
            return end > range.start && start < range.end
        }
        switch query.status {
        case "ready":
            // What Google just gave replaces every copy kept of it, also one kept under the hours it had before.
            let fresh = Set(events.map(\.occurrenceKey))
            googleCache = googleCache.filter { !inRange($0) && !fresh.contains($0.occurrenceKey) } + events; googleUpdated = query.updatedAt
        case "signin":
            events = googleCache.filter(inRange); stale = true
        case "loading":
            // The read is on its way (first one after launch, or a calendar just added): keep what was on screen.
            events = googleCache.filter(inRange)
        default: break
        }
        if range == visibleRange() {
            calendarQuery = query
            if query.status == "signin", googleNotice != .opening { googleNotice = .reconnect }
            if query.status == "ready", googleNotice == .reconnect { googleNotice = nil }
        }
        var reading = OrganizerReading()
        reading.records = runtime.sessions.records() + (runtime.sessions.snapshot().active.map { [$0] } ?? [])
        (events, reading.worked) = Self.planned(events, records: reading.records)
        reading.events = events; reading.stale = stale
        reading.kinds = Dictionary(events.map { ($0.eventID, controller.workKind($0)) }, uniquingKeysWith: { a, _ in a })
        reading.routines = routines.occurrences(from: range.start, to: range.end)
        reading.streaks = Dictionary(routines.routines.map { ($0.id, routines.streak(id: $0.id, today: now())) }, uniquingKeysWith: { a, _ in a })
        reading.usage = usage.filter { $0.end > range.start && $0.start < range.end }
        reading.tasks = tasks.items
        reading.sessionTasks = state.sessionTasks
        reading.distractions = state.distractions ?? .standard
        reading.allowed = state.distractionAllowed
        return reading
    }

    /// While a block is written, the calendar's change notices and the caller each asked for a full render (two or
    /// three per drop); they now wait and the planner renders once when the write ends.
    private var renderHeld = 0, renderPending = false
    func coalescingRenders(_ body: () throws -> Void) rethrows {
        renderHeld += 1
        defer { renderHeld -= 1; if renderHeld == 0, renderPending { renderPending = false; render() } }
        try body()
    }

    /// The day the planner showed as today in the last render.
    private var shownToday: Date?
    /// After midnight a planner that was showing today moves on to the new day; one moved elsewhere stays there.
    func followToday(_ now: Date) {
        let today = calendar.startOfDay(for: now)
        // The range's end is the next day's midnight, so it does not count: a view of yesterday stays there.
        if let shown = shownToday, shown != today, case let range = visibleRange(), shown >= range.start, shown < range.end { anchor = now }
        shownToday = today
    }

    /// The minute of the last full render: the planner, the column and the bar show minutes, never seconds.
    private var renderedMinute: Int?
    /// The shell's pulse (every second while the window is in front): a full render only when the minute changed.
    /// Real changes (tasks, calendar, sessions, actions) call `render()` themselves.
    func renderIfMinuteChanged() {
        if Self.minute(now()) != renderedMinute { render() }
    }
    static func minute(_ date: Date) -> Int { Int((date.timeIntervalSince1970 / 60).rounded(.down)) }

    func render() {
        if renderHeld > 0 { renderPending = true; return }
        // «+ Añadir tarea» shows only with somewhere to create (configuration can arrive after start).
        screen.column.createIn = services.createIn?.label
        let now = now()
        followToday(now)
        followDayReview(now)
        let range = visibleRange()
        renderedMinute = Self.minute(now)
        reading = read(range)
        // One attribution per render: the planner, the week figures and today's capacity share these items.
        let planned = OrganizerPlan.items(reading, now: now)
        var planner = PlannerState(mode: mode, anchor: anchor, now: now, items: sharedBlocks(dimOtherProjects(planned)), calendar: calendar)
        planner.allDay = OrganizerPlan.allDayItems(reading)
        if !blockWrites.isEmpty {
            for index in planner.items.indices {
                planner.items[index].writeStatus = blockWrites[planner.items[index].id]?.status
            }
        }
        planner.showsUsageStrip = state.usageStrip
        // The planner draws it only in columns wide enough (the day view, 3 days in a wide window).
        if mode != .week { planner.activity = OrganizerPlan.activity(reading, range: range, calendar: calendar) }
        if mode == .week {
            let month = calendar.dateInterval(of: .month, for: anchor) ?? range
            let monthReading = read(month)
            planner.review = PlannerReview(
                week: withOwnTime(OrganizerPlan.figures(reading, range: range, now: now, completed: completed(in: range), planned: planned),
                                  items: planned, range: range, strip: true),
                month: withOwnTime(OrganizerPlan.figures(monthReading, range: month, now: now, completed: completed(in: month)),
                                   items: OrganizerPlan.items(monthReading, now: now), range: month, strip: false))
        }
        let today = todayItems(now, planned: planned)
        let capacity = OrganizerCapacity(items: today, tasks: workTasks, now: now, calendar: calendar, blockTasks: state.blockTasks)
        if !capacity.risk.isEmpty { planner.risk = PlannerRisk(tasks: capacity.risk.map(\.title)) }
        // «Repaso» only when there is something to review (diseño B: no chrome without a reason).
        let review = dayReview(now, capacity: capacity)
        screen.planner.offersDayReview = dayReviewOpen || !review.overdue.isEmpty || review.deadlines.contains(where: \.risk)
        if dayReviewOpen, mode != .week { planner.dayReview = review }
        planner.deadlines = deadlineMarks(range)
        planner.deadlineFlags = OrganizerPlan.deadlines(tasks.items, range: range, atRisk: Set(capacity.risk.map(\.id)), calendar: calendar)
        // A task already flagged by its Todoist deadline is not marked a second time as an «entrega» line.
        let flagged = Set(planner.deadlineFlags.map(\.id))
        planner.deadlines.removeAll { flagged.contains($0.id) }
        screen.planner.emptyAction = Self.firstAction(calendarQuery.status)
        screen.planner.update(planner)
        screen.syncBar()
        screen.column.emptyHint = services.origins.contains { $0.off == nil } ? nil : "Conecta Todoist o Notion para ver tus tareas"
        screen.column.projects = columnProjects()
        screen.column.update(items: workTasks, today: now, states: tasks.rowStates(since: calendar.startOfDay(for: now)),
            context: columnContext(capacity, now: now, today: today))
        renderStatus()
        screen.refreshOverlay()
        rendered()
    }

    /// Today's planner items, whatever range is visible (capacity and risk are about today). `planned`: the items of
    /// `reading` when the caller already has them.
    func todayItems(_ now: Date, planned: [PlannerItem]? = nil) -> [PlannerItem] {
        let today = visibleRange(mode: .day, anchor: now)
        if visibleRange().contains(now) { return (planned ?? OrganizerPlan.items(reading, now: now)).filter { $0.end > today.start && $0.start < today.end } }
        return OrganizerPlan.items(read(today), now: now)
    }

    func completed(in range: DateInterval) -> Int {
        tasks.units.filter { unit in
            guard let at = unit.confirmedAt, range.contains(at), unit.status == .applied else { return false }
            return unit.writes.contains { $0.change == .complete }
        }.count
    }

    /// What the column knows beyond the tasks: the task in progress, today's load and the risk notice.
    func columnContext(_ capacity: OrganizerCapacity, now: Date, today: [PlannerItem]? = nil) -> TaskColumnContext {
        let day = calendar.startOfDay(for: now)
        if riskDay != day { riskDay = day; riskIgnored.removeAll() }
        riskIgnored.formIntersection(capacity.risk.map(\.id))
        var context = TaskColumnContext()
        if let active = openSession { context.activeID = focusTask(active.id); context.switching = runningBlock != nil }
        let items = today ?? todayItems(now)
        let free = capacity.free
        context.today = todayColumn()
        let blocks = items.filter { $0.kind == .block && $0.end > now }
            .reduce(0) { $0 + Int($1.end.timeIntervalSince(max($1.start, now)) / 60) }
        context.capacities[.now] = TaskCapacity(committedMinutes: capacity.committed, freeMinutes: free, unplacedMinutes: capacity.unplaced,
                                                todayMinutes: context.today.map(todayPendingMinutes), blocksMinutes: blocks)
        if let scope = projectScope {
            // Filtered: what the chosen projects need today against the same free time.
            let mine = workTasks.filter { catalog.project($0).map(projectFilter.contains) == true }
            let filtered = OrganizerCapacity(items: items, tasks: mine, now: now, calendar: calendar, blockTasks: state.blockTasks)
            context.capacities[.now] = TaskCapacity(committedMinutes: filtered.committed, freeMinutes: free,
                                                      scope: scope, unplacedMinutes: filtered.unplaced)
        }
        if let first = capacity.risk.first(where: { !riskIgnored.contains($0.id) }) {
            let gap = OrganizerCapacity.gaps(items: items, day: now, now: now, calendar: calendar).first
            let project = tasks.item(id: first.id)?.project ?? ""
            let label = project.isEmpty ? first.title : first.title + " · " + project
            let shortfall = first.need - free
            let verb = shortfall == 60 || shortfall == 1 ? "Falta " : "Faltan "
            context.alert = TaskAlert(title: verb + OrganizerText.duration(shortfall),
                text: "para «\(label)». Necesitas \(OrganizerText.duration(first.need)) y tienes \(OrganizerText.duration(free)).",
                taskID: first.id, gap: gap)
        }
        return context
    }

    static func tone(_ status: String) -> OrganizerStatusLine.Tone {
        switch status {
        case "error", "signin": .error
        case "loading": .syncing
        case "off", "": .off
        default: .ok
        }
    }

    /// The sync detail per origin and the bar's notice (EstadosV2): the bar says nothing while everything is current
    /// or merely syncing; a real error shows «Origen: N error · Ver», whose detail offers «Reintentar».
    func renderStatus() {
        var lines: [OrganizerStatusLine] = []
        let errors = tasks.sourceErrors
        for origin in services.origins {
            if let off = origin.off { lines.append(OrganizerStatusLine(name: origin.name, note: off, tone: .off)); continue }
            if let key = origin.cursorKey, let reason = errors[key] {
                lines.append(OrganizerStatusLine(name: origin.name, note: "no se pudo actualizar: " + reason, tone: .error)); continue
            }
            lines.append(OrganizerStatusLine(name: origin.name, note: tasks.refreshedAt == nil ? "actualizando…" : "al día",
                                             tone: tasks.refreshedAt == nil ? .syncing : .ok))
        }
        let google = runtime.calendar.queryText(calendarQuery)
        lines.append(OrganizerStatusLine(name: "Google Calendar", note: google, tone: calendarQuery.syncing ? .syncing : Self.tone(calendarQuery.status)))
        if let iPhoneMessage { lines.append(OrganizerStatusLine(name: "iPhone", note: iPhoneMessage, tone: .off)) }
        if let gestorProblem { lines.append(OrganizerStatusLine(name: "Gestor", note: "lista de hoy no válida: " + gestorProblem, tone: .off)) }
        if let inboxNote { lines.append(OrganizerStatusLine(name: "", note: inboxNote, tone: .pending)) }
        if let list = gestorToday, list.day < RoutineDays.key(now(), calendar) {
            lines.append(OrganizerStatusLine(name: "Gestor", note: "sin lista de hoy; sigue la del \(list.day)", tone: .off))
        }
        if let problem = tasks.persistError ?? tasks.loadError {
            lines.append(OrganizerStatusLine(name: "Registro local de tareas", note: problem, tone: .error))
        }
        let pending = tasks.units.filter(\.status.isPending).count
        if pending > 0 { lines.append(OrganizerStatusLine(name: "", note: pending == 1 ? "1 cambio sin guardar todavía" : "\(pending) cambios sin guardar todavía", tone: .pending)) }
        screen.setStatus(lines)
        screen.barNotice = Self.notice(lines, google: googleNotice, syncing: calendarQuery.status == "loading" || calendarQuery.syncing)
    }

    /// One pill at a time: Google's reconnection first, then sync errors («Notion: 1 error», «2 errores»), then the
    /// calendar being read from Google («Sincronizando calendario…», while saved events are shown or on first launch).
    static func notice(_ lines: [OrganizerStatusLine], google: OrganizerNotice?, syncing: Bool = false) -> OrganizerNotice? {
        if let google { return google }
        let failed = lines.filter { $0.tone == .error }
        guard !failed.isEmpty else { return syncing ? .syncing : nil }
        let count = failed.count, word = count == 1 ? "1 error" : "\(count) errores"
        let names = Set(failed.map(\.name))
        return .error(names.count == 1 ? (names.first! + ": " + word) : word)
    }

    // MARK: Actions

    func showSlot(_ date: Date) {
        mode = .day
        anchor = date
        render()
        screen.layoutSubtreeIfNeeded()
        let hour = Double(calendar.component(.hour, from: date)) + Double(calendar.component(.minute, from: date)) / 60
        screen.planner.scroll(toHour: max(0, hour - 0.5))
        Task { await readUsage(); render() }
    }

    func connectActions() {
        let column = screen.column, planner = screen.planner
        column.onFocusTask = { [weak planner] in planner?.relatedTask = $0 }
        column.onReturnFromResult = { [weak self] in self?.returnFromSearch() ?? false }
        column.onPlan = { [weak self] in self?.planTask($0) }
        column.onComplete = { [weak self] id in self?.complete(id) }
        column.onEdit = { [weak self] id, changes in self?.edit(id, changes) }
        column.onCreate = { [weak self] title, due in self?.createFromColumn(title: title, due: due) }
        column.onKeepMine = { [weak self] id in self?.keepMine(id) }
        column.onAlertIgnore = { [weak self] in
            guard let self, let id = screen.column.context.alert?.taskID else { return }
            riskIgnored.insert(id)
            render()
        }
        column.onShowGap = { [weak self] gap in
            self?.showSlot(gap.start)
        }
        column.onStart = { [weak self] id, minutes in self?.startTask(id, minutes: minutes) }
        column.onOpen = { [weak self] id in self?.openTask(id) }
        column.onLoadNotes = { [weak self] id in
            guard let self, let item = tasks.item(id: id) else { return }
            Task { @MainActor in self.screen.column.setNotes(await self.tasks.notes(item), for: id, version: item.version) }
        }
        planner.onRangeChange = { [weak self] mode, anchor in
            guard let self else { return }
            self.mode = mode; self.anchor = anchor; render()
            Task { await self.readUsage(); self.render() }
        }
        planner.onStart = { [weak self] id in self?.startBlock(id) }
        planner.onFinish = { [weak self] id in self?.finishBlock(id) }
        planner.onResume = { [weak self] id in self?.resumeBlock(id) }
        planner.onGestureBegan = { [weak self] in self?.foldNotice() }
        planner.onToggleRoutine = { [weak self] id in self?.toggleRoutine(id) }
        planner.onDropTask = { [weak self] id, start in self?.dropTask(id, at: start) }
        planner.onRetryMove = { [weak self] id in
            guard let self, let move = retryMoves[id], blockWrites[id]?.status == .failed,
                  !reading.stale, event(id) == move.original, reading.worked[id] == nil else { return }
            retryMoves[id] = nil
            changeBlock(id, start: move.start, end: move.end)
        }
        planner.onChangeBlock = { [weak self] id, start, end in self?.changeBlock(id, start: start, end: end) }
        planner.onAllowApp = { [weak self] id, name in self?.allowDistraction(itemID: id, name: name) }
        planner.onShowUsageStrip = { [weak self] shown in
            guard let self, self.state.usageStrip != shown else { return }
            self.state.usageStrip = shown; self.saveState(); self.render()
        }
        connectBlocks(); connectLog(); connectDoneTasks(); connectDayPlan()
        connectReconnect()
    }

    /// Every «Deshacer» of the organizer goes through here (the shell's toast, 8 s), so a new gesture on the planner
    /// can fold that toast and keep its undo on ⌘Z (`foldNotice`). Running it, by button or ⌘Z, forgets it.
    func offerUndo(_ message: String, action: @escaping () throws -> Void) {
        let token = UUID()
        let run: () throws -> Void = { [weak self] in
            if self?.liveUndo?.token == token { self?.liveUndo = nil }
            try action()
        }
        liveUndo = (token, run, now().addingTimeInterval(8))
        shell?.offerUndo(message, action: run)
    }

    /// A new drag on the planner (move, resize, create): the last action's toast goes away so it never stays over
    /// the new gesture; its «Deshacer» stays on ⌘Z until the next notice.
    func foldNotice() {
        guard let live = liveUndo else { return }
        liveUndo = nil
        if now() < live.deadline { shell?.keepUndo(live.action) }
    }

    /// Confirms one unit through the engine and offers its undo with the shell's notice.
    /// `after` gets the stored unit (nil when it could not be stored) once the write ends.
    func write(_ unit: TaskWriteUnit, notice: String, after: ((TaskWriteUnit?) -> Void)? = nil) {
        Task {
            let stored = await tasks.confirm(unit)
            after?(stored)
            guard let stored else { return }
            guard stored.writes.contains(where: { $0.state == .applied || $0.state == .pending }) else { return }
            offerUndo(notice) { [weak self] in
                Task { _ = await self?.tasks.undo(unitID: stored.id) }
            }
        }
    }

    /// `settled` runs once the write ends, whatever its outcome (the notch drops its «hecha» mark then).
    func complete(_ id: String, settled: (() -> Void)? = nil) {
        guard let item = tasks.item(id: id) else { settled?(); return }
        let change: TaskChange = item.completed ? .uncomplete : .complete
        if change == .complete { stopFocus(id) } else if state.tasksDone.removeValue(forKey: id) != nil { saveState(); scheduleLog() }
        write(TaskWriteUnit(title: item.title, writes: [TaskWrite(change, taskID: id)]),
            notice: item.completed ? "Reabierta en \(OrganizerText.source(item))." : "Hecha en \(OrganizerText.source(item)).", after: { _ in settled?() })
    }

    func edit(_ id: String, _ changes: [TaskChange], settled: ((TaskWriteUnit?) -> Void)? = nil) {
        guard let item = tasks.item(id: id), !changes.isEmpty else { return }
        write(TaskWriteUnit(title: item.title, writes: changes.map { TaskWrite($0, taskID: id) }),
              notice: OrganizerText.editNotice(changes, source: OrganizerText.source(item), today: now(), calendar: calendar), after: settled)
    }

    /// «+ Añadir tarea» in the column: a task in the default origin (Ajustes) for the tab's day, with its undo.
    func createFromColumn(title: String, due: TaskDue?) {
        guard let destination = services.createIn else { shell?.notify("Conecta Todoist o Notion en Ajustes para crear tareas."); return }
        Task {
            let (result, steps, _) = await createTask(title: title, due: due, origin: destination.origin, minutes: nil)
            render()
            if !Self.reached(result), case let .failed(reason) = result { shell?.notify(reason) }
            guard !steps.isEmpty else { return }
            offerUndo("Creada en \(destination.label).") { [weak self] in Task { await self?.undoUnits(steps) } }
        }
    }

    /// «Quedarme con esta»: sends Deep Work's value again over the one changed in the origin.
    func keepMine(_ id: String) {
        guard let item = tasks.item(id: id),
              let unit = tasks.units.last(where: { $0.writes.contains { $0.taskID == id && { if case .conflict = $0.state { true } else { false } }($0) } }) else { return }
        let changes = unit.writes.filter { $0.taskID == id }.filter { if case .conflict = $0.state { true } else { false } }.map(\.change)
        write(TaskWriteUnit(title: item.title, writes: changes.map { TaskWrite($0, taskID: id) }), notice: "Guardada tu versión en \(OrganizerText.source(item)).")
    }

    /// ▶ «Hacer ahora» on a row (diseño B, un bloque = una sesión): with a block's session open, the task switches in
    /// (`switchToTask`); its own block under way starts with it; otherwise a block from now for its estimate + 25 % is
    /// made and started, as dropping it on the hour now. Only without a reachable calendar does a plain timer start.
    func startTask(_ id: String, minutes: Int?) {
        guard let item = tasks.item(id: id), !switchToTask(id) else { return }
        if let own = reading.events.first(where: { OrganizerPlan.taskID(url: $0.url) == id && inProgress($0) }) {
            startBlock(own, focus: id); return
        }
        if !reading.stale, calendarQuery.status == "ready", openSession == nil { focusDrop(id, now: now()); return }
        let block = reading.events.first { OrganizerPlan.taskID(url: $0.url) == id && CalendarDates.parse($0.end).map { $0 > now() } == true }
        let kind = block.map { runtime.calendar.workKind($0) == "shallow" ? "shallow" : "deep" } ?? "deep"
        let duration = minutes ?? item.estimateMinutes ?? block.flatMap(blockMinutes) ?? 45
        startSession(title: item.title, minutes: duration, kind: kind, taskID: id)
    }

    func startSession(title: String, minutes: Int, kind: String, taskID: String?) {
        switchingSession(to: title) { [weak self] in
            guard let self else { return }
            do {
                try runtime.commands.configure(SessionConfiguration(minutes: max(1, min(minutes, 480)), mode: "timer", kind: kind))
                try runtime.commands.start(objective: title)
                linkActiveSession(taskID)
            } catch { shell?.notify(error.localizedDescription) }
        }
    }

    /// Starts at once when no session is open. Otherwise the notice names the open one and offers «Terminar y
    /// cambiar»: it saves that session as finished (its effective time is kept, and a linked task gets its «Marcar
    /// hecha») and then starts the new one. Ignoring the notice leaves everything as it was.
    func switchingSession(to title: String, start: @escaping () -> Void) {
        guard let active = runtime.sessions.snapshot().active else { start(); return }
        let current = active.objective.isEmpty ? "Deep work" : active.objective
        shell?.offer("«\(current)» sigue en curso. ¿Empezar «\(title)»?", button: "Terminar y cambiar") { [weak self] in
            // After the shell clears this notice, so the switch's own notices («Marcar hecha», errors) stay visible.
            DispatchQueue.main.async { [weak self] in self?.switchSession(from: current, start: start) }
        }
    }

    func switchSession(from current: String, start: () -> Void) {
        do {
            if runtime.sessions.snapshot().active.map({ $0.phase != "finished" }) == true { try runtime.commands.finish() }
        } catch { shell?.notify(error.localizedDescription); return }
        guard runtime.sessions.snapshot().active == nil else { shell?.notify("No se pudo terminar «\(current)»."); return }
        start()
    }

    /// A session linked to a task ended: offer to mark the task done in its origin (the write has its own undo).
    func sessionChanged() {
        let active = runtime.sessions.snapshot().active
        if let watched = watchedSession, active?.id != watched || active?.phase == "finished" {
            let finished = active?.id == watched && active?.phase == "finished"
                || runtime.sessions.records().contains { $0.id == watched && $0.phase == "finished" }
            if finished { onSessionFinished(watched) }
            if finished, let taskID = state.sessionTasks[watched], let item = tasks.item(id: taskID), !item.completed {
                shell?.offer("Sesión de «\(item.title)» terminada.", button: "Marcar hecha") { [weak self] in
                    guard self?.tasks.item(id: taskID)?.completed == false else { return }
                    self?.complete(taskID)
                }
            }
        }
        watchedSession = active?.phase == "finished" ? nil : active?.id
        watchDistractions()
        scheduleLog()
    }

    func linkActiveSession(_ taskID: String?) {
        guard let taskID, let id = runtime.sessions.snapshot().active?.id else { return }
        state.sessionTasks[id] = taskID; saveState()
    }

    func blockMinutes(_ event: CalendarEvent) -> Int? {
        guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return nil }
        return Int(end.timeIntervalSince(start) / 60)
    }

    /// ▶ on a block: the prepared session of that block (its duration and type).
    func startBlock(_ id: String) {
        guard let event = reading.events.first(where: { $0.eventID == id }) else { return }
        startBlock(event, focus: nil)
    }

    /// ■ on the running block (where its ▶ was): its session ends through the same finish as the notch's «Terminar»
    /// (time kept, record saved) and «Deshacer» reopens it with `undoFinish`, running again if it was running.
    func finishBlock(_ id: String) {
        guard let open = openSession, sessionBlock(open) == id else { return }
        let record = open.id, running = open.phase == "running"
        do { try runtime.commands.finish() } catch { shell?.notify(error.localizedDescription); return }
        guard openSession == nil else { shell?.notify("No se pudo terminar el bloque."); return }
        let hasTasks = state.blockTasks[id]?.isEmpty == false
        offerUndo(hasTasks ? "Bloque terminado. Revisa las tareas en su ficha." : "Bloque terminado.") { [weak self] in
            guard let self else { return }
            try runtime.commands.undoFinish(recordID: record)
            if running { try runtime.commands.resume() }
            render()
        }
        render()
    }

    /// ↻ «Reanudar bloque» on a finished block: its one session opens again, the same record (same id, its time
    /// goes on from where it stopped; the time in between is a pause, never counted). Only while the block's hours
    /// last and its session has time left (`OrganizerPlan.resumable`).
    func resumeBlock(_ id: String, focus: String? = nil) {
        guard let event = reading.events.first(where: { $0.eventID == id }), let record = finishedRecord(for: event),
              OrganizerPlan.resumable(record, end: CalendarDates.parse(event.end), now: now()) else { return }
        let title = OrganizerPlan.taskID(url: event.url).flatMap { tasks.item(id: $0)?.title } ?? event.title
        switchingSession(to: title) { [weak self] in
            guard let self else { return }
            do {
                try runtime.commands.undoFinish(recordID: record.id)
                try runtime.commands.resume()
                if let focus { switchFocus(to: focus) }
                // Replaces any notice about the block (e.g. «ya está terminado»): what it says now is that it goes on.
                offerUndo("Bloque reanudado.") { [weak self] in try self?.runtime.commands.finish(); self?.render() }
            } catch { shell?.notify(error.localizedDescription) }
            render()
        }
    }

    /// The finished session of a block (un bloque = una sesión), if it has one; matched as the drawing matches it.
    func finishedRecord(for event: CalendarEvent) -> SessionRecord? {
        runtime.sessions.records().first { record in
            guard record.phase == "finished", record.source != "manual", let plan = PlannedEvents.event(record) else { return false }
            return plan.planKey == event.planKey || plan.eventID == event.eventID
        }
    }

    /// `focus`: the task dropped to start it, made the active one (the block's own task is not linked then).
    /// `objective`: what the session is for when it was named apart from its task (T3's start); else the task's title.
    func startBlock(_ event: CalendarEvent, focus: String?, objective: String? = nil) {
        // The block's own session is already open: nothing to switch (a dropped task just becomes the active one).
        if let open = openSession, sessionBlock(open) == event.eventID {
            if let focus { switchFocus(to: focus) }
            return
        }
        let taskID = OrganizerPlan.taskID(url: event.url), title = taskID.flatMap { tasks.item(id: $0)?.title } ?? event.title
        // A finished block is never started again: a task dropped on it while its hours last reopens its session;
        // anything else only says so (the calendar refuses a second session for it too).
        if let record = finishedRecord(for: event) {
            if focus != nil, OrganizerPlan.resumable(record, end: CalendarDates.parse(event.end), now: now()) { resumeBlock(event.eventID, focus: focus) }
            else if OrganizerPlan.resumable(record, end: CalendarDates.parse(event.end), now: now()) {
                shell?.notify("«\(title)» ya está terminado · ↻ Reanudar en el bloque.")
            } else { shell?.notify("«\(title)» ya está terminado.") }
            return
        }
        switchingSession(to: title) { [weak self] in
            guard let self else { return }
            do {
                // A block already under way runs until its end, not its whole length again.
                let now = self.now(), remaining = CalendarDates.parse(event.start).flatMap { start in
                    CalendarDates.parse(event.end).flatMap { end in start < now && end > now ? max(1, Int(ceil(end.timeIntervalSince(now) / 60))) : nil } }
                try runtime.commands.startPrepared(runtime.calendar.preparedSession(event, fromSchedule: true, minutes: remaining,
                                                                                     objective: objective ?? title, rewritesPlan: true))
                // Without a dropped or linked task, the block's first pending task becomes the active one.
                let pending = state.blockTasks[event.eventID]?.first { $0.outcome == nil && self.tasks.item(id: $0.taskID)?.completed != true }?.taskID
                if let focus = focus ?? (taskID == nil ? pending : nil) {
                    // The block's own task started it: the session stays linked to it as well (log and history).
                    if focus == taskID { linkActiveSession(taskID) }
                    switchFocus(to: focus)
                } else { linkActiveSession(taskID) }
            } catch { shell?.notify(error.localizedDescription) }
        }
    }

    func toggleRoutine(_ id: String) {
        guard let routine = OrganizerPlan.routine(itemID: id) else { return }
        do {
            let undo = try routines.toggle(id: routine.id, day: routine.day)
            render()
            offerUndo("Rutina actualizada.") { [weak self] in try self?.routines.undo(undo); self?.render() }
        } catch { shell?.notify("No se pudo guardar la rutina.") }
    }

    func createBlock(title: String, start: Date, end: Date, taskID: String?) {
        var fields = CalendarEvent(calendarID: runtime.calendar.settings.destination, title: title, start: CalendarDates.text(start), end: CalendarDates.text(end))
        fields.url = taskID.map(OrganizerPlan.blockURL) ?? ""
        createNow(fields, kind: "deep", notice: "Bloque creado en Google Calendar.")
    }

    /// Moves or resizes an own block (a repeating one asks «Solo este / Este y los siguientes / Todos» first).
    /// Moving a task's block to another day also moves the task's day in its origin.
    func changeBlock(_ id: String, start: Date, end: Date) {
        guard let event = reading.events.first(where: { $0.eventID == id }) else { return }
        var fields = event; fields.start = CalendarDates.text(start); fields.end = CalendarDates.text(end)
        // Google holds what was worked: moving it changes the plan its session keeps, never the worked hours.
        if reading.worked[id] != nil {
            let replanned = replanSessions(from: event, to: fields)
            render()
            if let replanned { offerUndo("Bloque movido.") { [weak self] in replanned(); self?.render() } }
            return
        }
        withScope(event, verb: "Mover", cancelled: { [weak self] in self?.render() }) { [weak self] scope in
            guard let self else { return }
            do {
                var replanned: (() -> Void)?
                // Both single occurrences and series moves go to Google in the background (0 main-thread network blocks).
                let token = UUID()
                let bgDone: (Error?) -> Void = { [weak self] error in
                    guard let self, blockWrites[id]?.token == token else { return }
                    settleWrite(id, token: token, error: error)
                    if let error {
                        replanned?()
                        if !event.recurrent { retryMoves[id] = (event, start, end) }
                        shell?.notify(error.localizedDescription); render(); return
                    }
                    render()
                    if scope == .this { movedBlock(event, start: start, replanned: replanned) }
                    else { shell?.notify("Serie movida en Google Calendar.") }
                }
                let queued = scope == .this
                    ? try runtime.calendar.updateInBackground(event, to: fields, done: bgDone)
                    : try runtime.calendar.updateSeriesInBackground(event, to: fields, scope: scope, done: bgDone)
                if queued {
                    retryMoves[id] = nil
                    blockWrites[id] = (token, .pending)
                    replanned = replanSessions(from: event, to: fields)
                    render(); return
                }
                try coalescingRenders {
                    try self.runtime.calendar.update(event, to: fields, scope: scope)
                    self.retryMoves[id] = nil; self.blockWrites[id] = nil
                    // The dragged occurrence is the sessions', whatever the scope.
                    replanned = self.replanSessions(from: event, to: fields)
                    self.render()
                }
                guard scope == .this else { shell?.notify("Serie movida en Google Calendar."); return }
                movedBlock(event, start: start, replanned: replanned)
            } catch { shell?.notify(error.localizedDescription); render() }
        }
    }

    /// After a block moved: a task's block taken to another day moves the task's day too; «Deshacer» undoes both.
    func movedBlock(_ event: CalendarEvent, start: Date, replanned: (() -> Void)?) {
        let calendar = calendar, oldDay = CalendarDates.parse(event.start).map { calendar.startOfDay(for: $0) }
        if let taskID = OrganizerPlan.taskID(url: event.url), let item = tasks.item(id: taskID), let oldDay,
           oldDay != calendar.startOfDay(for: start), item.due?.date == RoutineDays.key(oldDay, calendar) {
            let due = TaskDue(date: RoutineDays.key(start, calendar), time: item.due?.time)
            Task { [self] in
                let unit = await self.tasks.confirm(TaskWriteUnit(title: item.title, writes: [TaskWrite(.setDue(due), taskID: taskID)]))
                self.offerUndo("Bloque y tarea movidos.") { [weak self] in
                    try self?.runtime.calendar.undo(); replanned?(); self?.render()
                    if let unit { Task { _ = await self?.tasks.undo(unitID: unit.id) } }
                }
            }
        } else {
            offerUndo("Bloque movido.") { [weak self] in try self?.runtime.calendar.undo(); replanned?(); self?.render() }
        }
    }

    /// A block with sessions is drawn with the plan they keep (`plannedEvent`), running or finished, so moving or
    /// resizing it moves their plan too; otherwise the block would snap back to its old hours. Returns the undo.
    func replanSessions(from event: CalendarEvent, to fields: CalendarEvent) -> (() -> Void)? {
        let records = runtime.sessions.records() + (runtime.sessions.snapshot().active.map { [$0] } ?? [])
        var undo: [() -> Void] = []
        for record in records {
            guard let plan = PlannedEvents.event(record),
                  // Same match as the drawing (OrganizerPlan.sessions): the plan's calendar key may differ from Google's.
                  plan.planKey == event.planKey || plan.eventID == event.eventID else { continue }
            var moved = plan; moved.start = fields.start; moved.end = fields.end
            do { try runtime.calendar.associate(sessionID: record.id, with: moved, expectedPlanKey: plan.planKey) }
            catch { shell?.notify(error.localizedDescription); continue }
            undo.append { [weak self] in try? self?.runtime.calendar.associate(sessionID: record.id, with: plan, expectedPlanKey: moved.planKey) }
        }
        return undo.isEmpty ? nil : { undo.forEach { $0() } }
    }
}

/// Day capacity and tasks at risk, with the free-time rule of ORGANIZER-VERIFICATION («Tiempo libre»): gaps of at
/// least 30 min in the working hours (8:00–20:00), from now, minus events, routines and blocks.
struct OrganizerCapacity {
    static let workStart = 8, workEnd = 20, minimumGap: TimeInterval = 30 * 60
    var committed = 0, free = 0
    /// What the committed tasks still need outside their blocks from now on (minutes): above `free`, the day is over.
    var unplaced = 0
    /// Tasks due today that no longer fit, with what they still need (minutes).
    var risk: [(id: String, title: String, need: Int)] = []

    /// Free gaps of `day` from now (and up to `until`): working hours minus events, routines and blocks, each at
    /// least 30 min. Blocks in `shared` are left out (their attention is taken off by `freeMinutes`).
    static func gaps(items: [PlannerItem], day: Date, now: Date, calendar: Calendar, until: Date? = nil, shared: Set<String> = []) -> [DateInterval] {
        // Wall-clock hours (by setting, not adding): days with a DST change have 23 or 25 hours.
        let open = calendar.date(bySettingHour: workStart, minute: 0, second: 0, of: day)!
        let close = min(calendar.date(bySettingHour: workEnd, minute: 0, second: 0, of: day)!, max(open, until ?? .distantFuture))
        let busy = items.filter { $0.kind != .session && !shared.contains($0.id) }
            // Clipped to the working hours on both ends: an event after the close (21:00) ends the last gap at the close.
            .map { item -> DateInterval in
                let start = min(max(item.start, open), close)
                return DateInterval(start: start, end: max(start, min(item.end, close)))
            }
            .sorted { $0.start < $1.start }
        var cursor = max(now, open), gaps: [DateInterval] = []
        for interval in busy where interval.end > cursor {
            if interval.start > cursor { gaps.append(DateInterval(start: cursor, end: interval.start)) }
            cursor = max(cursor, interval.end)
        }
        if close > cursor { gaps.append(DateInterval(start: cursor, end: close)) }
        return gaps.filter { $0.duration >= minimumGap }
    }

    /// Free minutes of `day` from now (and up to `until`). A block holding tasks with legacy attention minutes takes
    /// only that attention off; a time-free AI work block occupies its actual calendar window like any other block.
    static func freeMinutes(items: [PlannerItem], day: Date, now: Date, calendar: Calendar, until: Date? = nil,
                            blockTasks: [String: [BlockTask]] = [:]) -> Int {
        let shared = Set(items.filter { item in
            guard item.kind == .block, let list = blockTasks[item.id], !list.isEmpty else { return false }
            return list.reduce(0) { $0 + $1.minutes } > 0
        }.map(\.id))
        let gaps = Int(gaps(items: items, day: day, now: now, calendar: calendar, until: until, shared: shared).reduce(0) { $0 + $1.duration } / 60)
        guard !shared.isEmpty else { return gaps }
        let open = calendar.date(bySettingHour: workStart, minute: 0, second: 0, of: day)!
        let close = min(calendar.date(bySettingHour: workEnd, minute: 0, second: 0, of: day)!, until ?? .distantFuture)
        var attention = 0
        for item in items where shared.contains(item.id) {
            let from = max(item.start, now, open), to = min(item.end, close), length = item.end.timeIntervalSince(item.start)
            guard to > from, length > 0 else { continue }
            let total = blockTasks[item.id]!.reduce(0) { $0 + $1.minutes }
            attention += min(Int(to.timeIntervalSince(from) / 60), Int((Double(total) * to.timeIntervalSince(from) / length).rounded()))
        }
        return max(0, gaps - attention)
    }

    /// Minutes planned for a task from now (and up to `until`, the part of a block before it; a block under way, what is left): its own blocks, and
    /// the blocks that hold it in parallel.
    static func planned(_ taskID: String, items: [PlannerItem], blockTasks: [String: [BlockTask]], now: Date, until: Date? = nil) -> Int {
        items.filter { $0.kind == .block && $0.end > now && $0.start < (until ?? .distantFuture) }.reduce(0) { total, item in
            // A block under way counts what is left of it.
            let length = item.end.timeIntervalSince(item.start), kept = min(item.end, until ?? item.end).timeIntervalSince(max(item.start, now))
            guard length > 0, kept > 0 else { return total }
            if let list = blockTasks[item.id], !list.isEmpty {
                let matches = list.filter { $0.taskID == taskID }
                guard !matches.isEmpty else { return total }
                let attention = Double(matches.reduce(0) { $0 + $1.minutes })
                if attention > 0 { return total + Int((attention * kept / length).rounded()) }
                // Time-free AI block: the task is covered by the block's remaining window.
                return total + Int(kept / 60)
            }
            return total + (item.taskID == taskID ? Int(kept / 60) : 0)
        }
    }

    init(items: [PlannerItem], tasks: [TaskItem], now: Date, calendar: Calendar, blockTasks: [String: [BlockTask]] = [:]) {
        free = Self.freeMinutes(items: items, day: calendar.startOfDay(for: now), now: now, calendar: calendar, blockTasks: blockTasks)
        let todayKey = RoutineDays.key(now, calendar)
        let due = tasks.filter { !$0.completed && ($0.due?.date ?? "9999") <= todayKey }
        committed = due.compactMap(\.estimateMinutes).reduce(0, +)
        for task in due {
            guard let estimate = task.estimateMinutes else { continue }
            let planned = Self.planned(task.id, items: items, blockTasks: blockTasks, now: now)
            unplaced += max(0, estimate - planned)
            if task.due?.date == todayKey, estimate - planned > free { risk.append((task.id, task.title, estimate - planned)) }
        }
    }
}
