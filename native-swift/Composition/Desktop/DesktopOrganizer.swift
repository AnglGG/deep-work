import AppKit
import NativeApp
import Sessions
import CalendarDomain
import TasksDomain
import TasksUI
import PlannerUI
import RoutinesDomain
import AppShell
import CaptureDomain
import MotionSystem
import CaptureUI

/// Organizer state that is neither a task, a routine nor a session: lives in `Organizer/organizer-state.json`.
/// Keys of retired features in an older file (`closeDay`, `gestorPlans`, distractions, `dayReview`, `usageStrip`, `groupByProject`,
/// `importedCaptures`) are ignored when it is read.
struct OrganizerState: Codable, Equatable {
    var pauseNames: [String: String] = [:]
    /// Session id → task id for sessions started from a task row or a task block.
    var sessionTasks: [String: String] = [:]
    /// The column's project filter (empty: every project), remembered between launches.
    var projectFilter: [String] = []
    /// Ajustes › «Las tareas nuevas van a» (a destination id: «todoist», «reminders», «notion/…»); nil: the default.
    var captureDestination: String?
    /// Tasks worked on in parallel inside a block: Google event id → each task's attention and outcome.
    var blockTasks: [String: [BlockTask]] = [:]
    /// Session id → the task Ángel was on from each moment (nil: none), for real time per task.
    var focusSwitches: [String: [FocusSwitch]] = [:]
    /// Task id → when Deep Work saw it done (checkbox, «Completado», or done/«En revisión» on a refresh).
    var tasksDone: [String: Date] = [:]
    /// Block (event id) holding tasks → its local day, for the day log.
    var blockDays: [String: String] = [:]
    /// Lists of blocks changed or taken away while Google has not said yes, by the step that did it, or the event id if it was Ángel.
    var held: [String: HeldList] = [:]
    /// Task id → where he put it by hand (`OrganizerBoard`).
    var placed: [String: TaskPlacement] = [:]
    init() {}
    /// Fields added later decode to their defaults, so an older file keeps its session links.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        pauseNames = try values.decodeIfPresent([String: String].self, forKey: .pauseNames) ?? [:]
        sessionTasks = try values.decodeIfPresent([String: String].self, forKey: .sessionTasks) ?? [:]
        projectFilter = try values.decodeIfPresent([String].self, forKey: .projectFilter) ?? []
        captureDestination = try? values.decodeIfPresent(String.self, forKey: .captureDestination)
        blockTasks = try values.decodeIfPresent([String: [BlockTask]].self, forKey: .blockTasks) ?? [:]
        focusSwitches = (try? values.decodeIfPresent([String: [FocusSwitch]].self, forKey: .focusSwitches)) ?? [:]
        tasksDone = (try? values.decodeIfPresent([String: Date].self, forKey: .tasksDone)) ?? [:]
        blockDays = (try? values.decodeIfPresent([String: String].self, forKey: .blockDays)) ?? [:]
        held = (try? values.decodeIfPresent([String: HeldList].self, forKey: .held)) ?? [:]
        placed = (try? values.decodeIfPresent([String: TasksDomain.TaskPlacement].self, forKey: .placed)) ?? [:]
    }
}

/// Composes the organizer window: tasks (engine), planner (calendar runtime, session ledger) and
/// their actions. Owns only presentation state and the small organizer state file.
@MainActor final class DesktopOrganizer {
    var services: OrganizerServices
    let screen: OrganizerScreen
    let tasks: OrganizerTasks
    let runtime: NativeRuntime
    let now: () -> Date
    /// The shell routes keys to the block editor and the planner (⌘E, ⌘D, ⌘C, ⌘V, ⌫, esc) before its own shortcuts.
    weak var shell: ShellHost? { didSet { connectKeys() } }
    /// «3 días» by default (Main).
    /// Diseño B: the day (⌘2 and ⌘3 show three days and the week).
    var mode: PlannerMode = .day
    var anchor: Date
    /// «Tablero» instead of the day; every opening starts on the day.
    var board = false
    /// What is ahead in the calendar that takes days (`plans`).
    var plansKept: PlansKept?
    /// The work counted for the board, and what it was counted from (`workedTasks`).
    var workedKept: WorkedTasks?
    var state = OrganizerState()
    /// Projects and their lists (`organizer.json`); written back by Ajustes to `projectsFile` (nil: memory only).
    var catalog = ProjectCatalog()
    var projectsFile: URL?
    private(set) var refreshing = false
    private(set) var reading = OrganizerReading()
    /// Today's reading as of the last render (the visible one when today is on screen): the block in progress, the
    /// notch, its sync with Google and the bandeja use it whatever day is on screen.
    private(set) var todayReading = OrganizerReading()
    var pendingUndos: [String: () -> Void] = [:]
    /// The undone deletes whose missing subtasks have been told, or were there when the app opened (`tellMissing`).
    var toldMissing: Set<String> = []
    /// While a «Deshacer» runs that he agreed would write to its guests.
    private(set) var undoTells = false
    /// What the pages of nobody's tasks say, by the version read (`readFreeNotes`).
    var freeNotes: [String: (version: String, text: String?)] = [:], readingFreeNotes = false
    /// The «Deshacer» whose question is on screen.
    private var asked: UndoQuestion?
    /// The hours a question on screen is about.
    var proposed: [PlannerRearrangement.Move] = []
    /// Days Google has answered for since launch: a block of one of them that is not among its events was deleted
    /// (elsewhere too), so its tasks are back in the bandeja.
    private(set) var readDays: Set<String> = []
    var todayEvents: [CalendarEvent] { todayReading.events }
    /// Whether a session cut short by the app dying has been told since it opened.
    var cutTold = false
    /// The Google pill of the bar («Reconectar Google», «Abriendo Google…»), when Google needs Ángel.
    var googleNotice: OrganizerNotice?
    /// Tasks whose «done» has been sent and has no answer yet.
    var completing: Set<String> = []
    /// Whether the last one discarded has been looked for since the app opened (`takeUpDiscarded`).
    var discardLooked = false
    var retryMoves: [String: (original: CalendarEvent, start: Date, end: Date)] = [:]
    /// The event in the editor as it was when it opened; and as it was when he was told that it had changed, with what he was told.
    var editing: (seen: CalendarEvent, now: CalendarEvent?, told: [String])?
    var transferringBlocks: Set<String> = []
    var blockWrites: [String: (token: UUID, status: PlannerItem.WriteStatus)] = [:]
    /// A refusal kept until he has read it has the turn on the notice (`tellRefusals`), and how long reading it takes.
    var tellingRefusal = false, refusalSeconds: TimeInterval = 10
    var repairingUnits: Set<String> = []
    /// Those that came with the app open and him somewhere else.
    var missedRefusals: Set<String> = []
    /// The day each refusal with something written was last told, and those of what was saved from the editor, or made, with the app open.
    var toldToday: [String: Date] = [:], written: Set<String> = []
    var editorFile = EditorFile()
    /// The last events Google gave (any range read since start) and when: shown «sin actualizar» while Google
    /// needs signing in again (Reconectar).
    var googleCache: [CalendarEvent] = []
    /// Said once that what is being captured cannot be written down.
    var draftFailed = false
    var googleUpdated: Date?
    /// Google status of the last planner read (the calendar screen's own schedule is not refreshed here).
    private(set) var calendarQuery = CalendarQuery()
    /// ⌘K / ⌥Space content. `presentCapture` shows it; only the installed app sets a presenting closure.
    let capture: CapturePanelView
    var presentCapture: (CapturePanelView) -> Void = { _ in }
    /// Brings the window forward after an explicit request (notch notice, ⌘K result). No-op in fixtures.
    var showWindow: () -> Void = {}
    /// After every render: the notch refreshes its «Tareas» from the same data. No-op in fixtures.
    var rendered: () -> Void = {}
    /// «Unirse con Google Meet», «Abrir ↗»: the installed app opens the link in the browser. No-op in fixtures.
    var openURL: (URL) -> Void = { _ in }
    /// Each opening of the capture: a page read for an earlier one is not used.
    var captureOpening = 0
    /// ⌘C on a block: the event ⌘V pastes (in memory, never the general pasteboard).
    var blockClipboard: CalendarEvent?
    var planReturnID: String?
    var resultReturn: (mode: PlannerMode, anchor: Date, column: CGFloat, planner: CGFloat)?
    /// The last «Deshacer» offered (`offerUndo`) while its toast lasts: a new drag folds the toast and keeps it on ⌘Z.
    /// Task → the day being written to its origin, for a second move that comes before the answer.
    var dueOnItsWay: [String: (day: String, write: Task<String?, Never>?)] = [:]
    var liveUndo: (token: UUID, action: () throws -> Void, deadline: Date)?
    /// «Cambiar logo… · Imagen…»: the installed app shows an open panel; fixtures answer nil.
    var projectImageChooser: (@escaping (String?) -> Void) -> Void = { $0(nil) }
    /// The Ajustes tab the next opening shows (back to General once shown).
    var settingsTab: OrganizerSettingsTab = .calendars
    /// The session being watched to offer «Marcar hecha» when it ends.
    var watchedSession: String?
    /// The five-minute notice waiting for its moment, its auto-hide timer, and the session whose «Tiempo cumplido» was already shown.
    var endWarning: DispatchWorkItem?
    /// Blocks «+15 min» moved: the end they had, the one asked for, and whether Google's answer is still pending. Kept
    /// until Google confirms (or forever for this session if it refused: the timer keeps its minutes).
    var extendedEnds: [String: (from: String, to: String, pending: Bool)] = [:]
    var endNoticeHide: DispatchWorkItem?
    /// The quarter of an hour the running session last pushed the day to (`followOvertime`), by session id.
    var overtimePushed: [String: Date] = [:]
    /// The blocks already said to have no room while a session goes past its end.
    var overtimeStuck = Set<String>()
    /// Multi-task work block being composed in the column and previewed live on the day grid (`OrganizerPicking`).
    var composing: BlockComposition? { didSet { if composing != oldValue { syncComposing() } } }
    /// Compatibility accessor for the composed block's span (nil when not composing).
    var picking: DateInterval? { composing.map { DateInterval(start: $0.start, end: $0.end) } }
    var endNoticeShown: String?
    private var syncingRunningBlock = false
    var lastRemoteRunning: [String: (end: String, title: String)] = [:]
    /// Called once when the watched session ends, wherever it was finished (app, notch, T3). Production opens its
    /// closing in T3 (`T3CloseTrigger`); a no-op otherwise.
    var onSessionFinished: (String) -> Void = { _ in }
    /// Today's list from Gestor (`propuestas/dia-*.json`), read after each task refresh; nil when there is none.
    var gestorToday: GestorDay?
    /// Why today's file was refused, shown only in the sync detail.
    var gestorProblem: String?
    /// iPhone and Claude (`OrganizerSync`). nil: off, the default.
    var sync: OrganizerSync?
    /// The hour of each block (`OrganizerNotices`). nil in fixtures: nothing is shown nor asked.
    var notices: OrganizerNotices?
    /// The day log (`registro/`): a write is pending, how long events gather before it, writes sent, last bodies.
    var logPending = false
    /// Days touched by the events waiting for that write.
    var logDays = Set<Date>()
    var logDelay: TimeInterval = 2
    var logWrites = 0
    var lastLog: [String: Data] = [:]
    /// The organizer state file has been read: nothing writes it before (it would overwrite the saved links).
    private(set) var stateLoaded = false
    /// The origins are known too: before it nobody outside is answered.
    var ready: Bool { stateLoaded && services.origins != nil }
    /// What an AI outside asks over the control channel (`OrganizerAssistant.swift`).
    private(set) lazy var assistant = OrganizerAssistant(self)
    private var timer: Timer?
    /// The next moment «Unirse» comes or goes (`OrganizerMeeting`).
    var meetingWake: Timer?
    var running: Bool { timer != nil }
    private var observers: [NSObjectProtocol] = []
    /// Said in the sync detail until the app is closed: its file could not be read on opening, or cannot be written now.
    private var stateProblem: String?
    private(set) var stateUnsaved = false
    private var stateURL: URL { services.directory.appendingPathComponent("organizer-state.json") }
    var calendar: Calendar { services.calendar }

    init(services: OrganizerServices, runtime: NativeRuntime, now: @escaping () -> Date) {
        self.services = services; self.runtime = runtime; self.now = now
        anchor = now()
        let engine = TaskSyncEngine(store: TaskStore(directory: services.directory), sources: services.sources, now: now, calendar: services.calendar, sleep: services.pause)
        tasks = OrganizerTasks(engine: engine)
        let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: OrganizerScreen.columnWidth, height: 600), today: anchor, calendar: services.calendar)
        let planner = PlannerView(state: PlannerState(mode: .day, anchor: anchor, now: anchor, calendar: services.calendar))
        screen = OrganizerScreen(column: column, planner: planner)
        capture = CapturePanelView(context: CaptureContext(now: anchor, calendar: services.calendar, projects: [],
            defaultDestination: CaptureDestination(id: "", label: "")))
        tasks.onChange = { [weak self] in self?.renderSoon() }
        connectActions()
        connectProjects()
        connectCapture()
        screen.onRetry = { [weak self] in self?.runtime.calendar.syncNow(force: true); Task { await self?.refresh() } }
        screen.onSettings = { [weak self] in self?.settingsTab = .calendars; self?.shell?.showCalendarSettings() }
        screen.onDate = { [weak self] in self?.toggleWeek() }
    }

    // MARK: Lifecycle

    /// What this Mac already knows (state, projects, tasks), read before the window shows so its first frame is true.
    func openSaved() {
        state = savedState(); stateLoaded = true
        if let saved = services.savedProjects?() { (catalog, projectsFile) = saved }
        if services.configure != nil { tasks.hold() }
        tasks.loadSaved()
        toldMissing = Set(tasks.units.filter { $0.writes.contains { $0.missing > 0 } }.map(\.id))
        applyDestinationChoice()
    }
    private func savedState() -> OrganizerState {
        try? FileManager.default.createDirectory(at: services.directory, withIntermediateDirectories: true)
        guard FileManager.default.fileExists(atPath: stateURL.path) else { return OrganizerState() }
        if let data = try? Data(contentsOf: stateURL), let state = try? JSONDecoder().decode(OrganizerState.self, from: data) { return state }
        // Damaged: a copy stays beside it, as the next change writes over it.
        stateProblem = "no se ha podido leer qué tareas iban en cada bloque ni otros ajustes; hay una copia del archivo en la carpeta de Deep Work"
        let aside = services.directory.appendingPathComponent("organizer-state-ilegible-\(Int(Date().timeIntervalSince1970)).json")
        // One that cannot even be read cannot be copied either.
        do { try FileManager.default.copyItem(at: stateURL, to: aside) } catch { try? FileManager.default.moveItem(at: stateURL, to: aside) }
        return OrganizerState()
    }

    /// The keychain and the first refresh, off the main thread; the window shows what `openSaved` read meanwhile.
    func start() async {
        if let load = services.configure {
            let asked = configurations, value = await withCheckedContinuation { done in Self.configuration.async { done.resume(returning: load()) } }
            // «Conectar Notion» read a newer one meanwhile.
            if asked == configurations { configure(value) }
        }
        sessionChanged()
        Theme.watchContrast()
        render()
        await refresh()
        await rewriteYesterday()
        malloc_zone_pressure_relief(nil, 0)
        timer = Timer.scheduledTimer(withTimeInterval: services.refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshOnSchedule() }
        }
        // The system may group it with other wake-ups: nothing here needs the exact second.
        timer?.tolerance = services.refreshInterval / 10
        followMeetings()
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

    private var configurations = 0
    private static let configuration = DispatchQueue(label: "deepwork.organizer.configuration", qos: .userInitiated)

    /// Origins read at start: the engine keeps its store and the order of its chain.
    func configure(_ value: OrganizerConfigured) {
        configurations += 1
        services.sources = value.sources; services.origins = value.origins
        services.createIn = value.createIn; services.notionWorkspaces = value.notionWorkspaces
        services.destinations = value.destinations
        applyDestinationChoice()
        // Read again here: Ajustes may have changed them while the keychain answered.
        (catalog, projectsFile) = services.savedProjects?() ?? (value.catalog, value.projectsFile)
        tasks.replace(TaskSyncEngine(store: tasks.store, sources: value.sources, now: now, calendar: services.calendar, sleep: services.pause))
        // Open since before: from now on it knows his lists.
        capture.context = captureContext(); capture.rows = captureRows()
        renderStatus()
    }

    static let remindersDestination = OrganizerDestination(origin: .reminders, label: "Recordatorios")

    /// Ajustes › «Las tareas nuevas van a»: the choice is kept (organizer state) and used while it is available.
    func applyDestinationChoice() {
        guard let chosen = state.captureDestination,
              let match = services.destinations.first(where: { Self.destinationID($0.origin) == chosen }) else { return }
        services.createIn = match
    }
    func chooseDestination(_ id: String) {
        guard let match = services.destinations.first(where: { Self.destinationID($0.origin) == id }) else { return }
        state.captureDestination = id; saveState(); services.createIn = match; render()
    }
    /// The Reminders question answered: it joins or leaves the destinations, and is the default only with nothing else.
    func remindersAnswered(_ granted: Bool) {
        services.destinations.removeAll { $0.origin == .reminders }
        if granted { services.destinations.append(Self.remindersDestination) }
        if services.createIn?.origin == .reminders, !granted { services.createIn = services.destinations.first }
        if services.createIn == nil { services.createIn = services.destinations.first }
        applyDestinationChoice(); render()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        meetingWake?.invalidate(); meetingWake = nil
        endWarning?.cancel(); endWarning = nil
        endNoticeHide?.cancel(); endNoticeHide = nil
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

    /// Tasks from every origin and Gestor's list. Never blocks the main thread.
    func refresh() async {
        // One of them does not answer: the others are read all the same.
        guard !refreshing else { if tasks.stuck(for: 5) { await tasks.refresh(now: now()) }; return }
        skippedRefreshes = 0
        refreshing = true; render()
        await tasks.refresh(now: now())
        await readToday()
        followFinished()
        refreshing = false; render()
    }

    /// A block its session rewrote in Google (its first stretch, marked as the session's) is shown as it was planned:
    /// the plan's hours, title and notes on the same event id, so the planner, ↻ and the block's tasks keep it.
    static func planned(_ events: [CalendarEvent], records: [SessionRecord]) -> ([CalendarEvent], [String: CalendarEvent]) {
        // Matched as the drawing matches a session to its block: by calendar key, or by event id (the session may keep
        // the event under another calendar key).
        let rewritten = { (event: CalendarEvent) in event.isSegment && !event.url.hasPrefix("deepwork://session/") }
        guard events.contains(where: rewritten) else { return (events, [:]) }
        var plans: [String: CalendarEvent] = [:], ids: [String: CalendarEvent] = [:], worked: [String: CalendarEvent] = [:]
        for record in records { if let plan = PlannedEvents.event(record) { plans[plan.planKey] = plan; ids[plan.eventID] = plan } }
        let shown = events.map { event -> CalendarEvent in
            guard rewritten(event), let plan = plans[event.planKey] ?? ids[event.eventID] else { return event }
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
        shell?.notify("Este bloque ya guarda en Google lo trabajado: su hora y su título se quedan así.")
        return true
    }

    @discardableResult func saveState() -> Bool {
        do {
            try FileManager.default.createDirectory(at: services.directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
            if stateUnsaved { stateUnsaved = false; renderSoon() }
            return true
        } catch { shell?.notify("No se pudo guardar el estado del organizador."); if !stateUnsaved { stateUnsaved = true; renderSoon() }; return false }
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
            var day = calendar.startOfDay(for: range.start)
            while day < range.end { readDays.insert(RoutineDays.key(day, calendar)); day = calendar.date(byAdding: .day, value: 1, to: day)! }
            googleCache = googleCache.filter { !inRange($0) && !fresh.contains($0.occurrenceKey) } + events; googleUpdated = query.updatedAt
            if googleCache.count > 600 {
                let keepStart = now().addingTimeInterval(-45 * 86400), keepEnd = now().addingTimeInterval(90 * 86400)
                googleCache.removeAll { event in
                    guard !inRange(event), let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return false }
                    return end < keepStart || start > keepEnd
                }
            }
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
        reading.events = events; reading.stale = stale; reading.ready = query.status == "ready"
        reading.kinds = Dictionary(events.map { ($0.eventID, controller.workKind($0)) }, uniquingKeysWith: { a, _ in a })
        reading.tasks = tasks.items
        reading.sessionTasks = state.sessionTasks
        return reading
    }

    /// While a block is written, the calendar's change notices and the caller each asked for a full render (two or
    /// three per drop); they now wait and the planner renders once when the write ends.
    private var renderHeld = 0, renderPending = false
    func coalescingRenders(_ body: () throws -> Void) rethrows {
        renderHeld += 1
        defer { renderHeld -= 1; if renderHeld == 0 { flushRender() } }
        try body()
    }
    /// A change notice: what was read is new at once, and it is drawn at the end of this turn, once for all its notices and
    /// always before the next frame.
    func renderSoon() {
        readAgain()
        guard !renderPending else { return }
        renderPending = true
        if renderHeld == 0 { DispatchQueue.main.async { [weak self] in self?.flushRender() } }
    }
    func flushRender() { if renderPending, renderHeld == 0 { render() } }
    private func readAgain() {
        let range = visibleRange(), now = now(), before = reading.events
        reading = read(range)
        if before != reading.events { forgetPlans() }
        // Today's events stay known whatever day is on screen: the block in progress, the notch and the bandeja use them.
        todayReading = range.contains(now) ? reading : read(visibleRange(mode: .day, anchor: now))
        // Each step of a gesture is followed, not only the last: a session reopened and set going in one turn would otherwise
        // take the end its finish wrote in Google for a change made elsewhere.
        guard !syncingRunningBlock else { return }
        syncingRunningBlock = true
        defer { syncingRunningBlock = false }
        syncRunningBlockFromCalendar()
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
    /// The shell's pulse (every second while the window is in front): a full render only when the minute changed;
    /// between minutes only the running block's countdown draws.
    /// Real changes (tasks, calendar, sessions, actions) call `render()` themselves.
    func renderIfMinuteChanged() {
        if Self.minute(now()) != renderedMinute { render() } else if let open = openSession { screen.planner.tick(now()); tickBoard(open) }
    }
    static func minute(_ date: Date) -> Int { Int((date.timeIntervalSince1970 / 60).rounded(.down)) }

    func render() {
        if renderHeld > 0 { readAgain(); renderPending = true; return }
        renderPending = false
        let now = now()
        followToday(now)
        let range = visibleRange()
        renderedMinute = Self.minute(now)
        settlePendingUndos()
        readAgain()
        pruneComposingTasks()
        // One attribution per render: the planner, the week figures and today's capacity share these items.
        let planned = OrganizerPlan.items(reading, now: now, within: range)
        var planner = PlannerState(mode: mode, anchor: anchor, now: now, items: sharedBlocks(dimOtherProjects(planned)), calendar: calendar)
        planner.allDay = OrganizerPlan.allDayItems(reading)
        for event in reading.events where event.allDay && isPlan(event) && !pending(event).isEmpty { if let index = planner.allDay.firstIndex(where: { $0.id == event.eventID }) { planner.allDay[index].asks = true } }
        if !blockWrites.isEmpty {
            for index in planner.items.indices {
                planner.items[index].writeStatus = blockWrites[planner.items[index].id]?.status
            }
        }
        offerLater(&planner.items, planned: planned)
        for move in proposed { if let index = planner.items.firstIndex(where: { $0.id == move.id }) { planner.items[index].start = move.start; planner.items[index].end = move.end } }
        screen.planner.offersGaps = canPlan
        if let open = openSession, let index = planner.items.firstIndex(where: \.active) {
            planner.items[index].paused = open.phase == "paused"
            planner.items[index].pausedSince = open.phase == "paused" ? open.checkpointAt.flatMap(CalendarDates.parse) : nil
            planner.items[index].countdown = countdown(open)
        }
        for meeting in joining { if let index = planner.items.firstIndex(where: { $0.id == meeting.event.eventID }) { planner.items[index].joinURL = meeting.url.absoluteString } }
        planner.deadlines = deadlineMarks(range)
        planner.deadlineFlags = OrganizerPlan.deadlines(tasks.items, range: range, atRisk: [], calendar: calendar)
        // A task already flagged by its Todoist deadline is not marked a second time as an «entrega» line.
        let flagged = Set(planner.deadlineFlags.map(\.id))
        planner.deadlines.removeAll { flagged.contains($0.id) }
        // Planning while Google asks to sign in again works (the block waits on disk): the empty day says so.
        // Only until there is any history: past sessions of other days are not among these items, and they always hid it.
        let started = reading.records.contains { record in record.endedAt.map { $0 > record.startedAt } ?? true }
        screen.planner.emptyAction = started ? nil : canPlan ? Self.firstAction("ready") : calendarQuery.gap != nil ? nil : Self.firstAction(calendarQuery.status)
        planner.items = calendarStretches(planner.items, at: now)
        screen.planner.update(planner)
        screen.board = board; screen.syncBar(); screen.keepsColumn = resultReturn != nil
        screen.column.emptyHint = services.origins?.contains { $0.off == nil || $0.locked } ?? true ? nil : "Conecta Todoist, Notion o Recordatorios para ver tus tareas"
        screen.column.projects = columnProjects()
        screen.column.update(items: taskList, today: now, states: tasks.rowStates(since: calendar.startOfDay(for: now)),
            context: columnContext(now: now), free: tasks.free)
        if let open = openSession { tickBoard(open) }
        renderStatus()
        rendered()
        takeUpDiscarded()
        followOvertime()
        followMeetings()
        notices?.follow()
        settleFollows(); takeUpDraft(); tellCut(); tellMissing(); tellRefusals()
        readFreeNotes()
        sync?.changed()
    }
    /// The column's list, with the names of the origins that could not be read.
    private var taskList: TaskList {
        guard let keys = tasks.missing, let origins = services.origins else { return TaskList(tasks.work, missing: .unknown) }
        let on = origins.filter { $0.off == nil || $0.locked }
        let names = on.filter { $0.locked || $0.cursorKey.map(keys.contains) ?? false }.map(\.name)
        return TaskList(tasks.work, missing: names.isEmpty ? .nothing : names.count == on.count ? .all : .some(names))
    }
    /// What the running block's big figure counts towards: the end of its timer (past it, the overtime).
    func countdown(_ record: SessionRecord) -> PlannerCountdown? {
        guard record.mode == "timer" else { return nil }
        let nowMs = now().timeIntervalSince1970 * 1000, running = record.phase == "running"
        let left = (record.targetMs - record.elapsedMs - (running ? max(0, nowMs - (record.since ?? nowMs)) : 0)) / 1000
        // Whole seconds, so the same end reads the same at every render.
        return running ? .running(until: Date(timeIntervalSince1970: (nowMs / 1000 + left).rounded())) : .paused(left: left.rounded())
    }

    /// Today's planner items, whatever range is visible (capacity and risk are about today). `planned`: the items of
    /// `reading` when the caller already has them.
    func todayItems(_ now: Date, planned: [PlannerItem]? = nil) -> [PlannerItem] {
        let today = visibleRange(mode: .day, anchor: now)
        if visibleRange().contains(now) { return (planned ?? OrganizerPlan.items(reading, now: now)).filter { $0.end > today.start && $0.start < today.end } }
        return OrganizerPlan.items(read(today), now: now, within: today)
    }

    /// What the bandeja needs beyond the tasks: the active task, the tasks of the block in progress («En curso») and
    /// those waiting in a block that has not ended yet (they leave the bandeja and come back if their block ends undone).
    func columnContext(now: Date) -> TaskColumnContext {
        var context = TaskColumnContext()
        let open = openSession
        if let open { context.activeID = focusTask(open.id); context.switching = runningBlock != nil }
        context.today = todayColumn(); context.memos = columnMemos(now); context.memoStates = memoStates(context.memos)
        var known: [String: CalendarEvent] = [:]
        for event in googleCache + todayEvents + reading.events { known[event.eventID] = event }
        let running = open.flatMap(sessionBlock)
        if let running, let event = known[running] {
            context.running = checklist(event)
        }
        context.paused = open?.phase == "paused"
        placeTasks(&context, now: now)
        // A block already worked and ended (before its hour too) gives its pending tasks back at once.
        let ended = endedBlocks()
        for event in known.values where event.eventID != running && !ended.contains(event.eventID) {
            guard !event.allDay, let end = CalendarDates.parse(event.end), end > now else { continue }
            context.planned.formUnion(checklist(event))
        }
        // «Añadir a un bloque ▸» (the keyboard and VoiceOver way to drop a task on a block): the own blocks that have not
        // ended of today, tomorrow (read now if it is not on screen) and every day on screen, by time.
        let tomorrowRange = visibleRange(mode: .day, anchor: calendar.date(byAdding: .day, value: 1, to: now)!)
        let tomorrow = visibleRange().intersects(tomorrowRange) ? [] : read(tomorrowRange).events
        var offered = known
        for event in tomorrow where offered[event.eventID] == nil { offered[event.eventID] = event }
        let shown = visibleRange()
        context.blocks = offered.values.compactMap { event -> (Date, TaskBlockOption)? in
            guard event.ownedEditable, !event.allDay, OrganizerPlan.isBlock(event, kind: runtime.calendar.workKind(event)),
                  let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > now,
                  !ended.contains(event.eventID) else { return nil } // finished early: no longer a place to plan into
            guard start < tomorrowRange.end || shown.contains(start) else { return nil }
            // The block's own name, as the calendar shows it (never the linked task's title, which may differ).
            let title = Self.blockName(event, tasks)
            return (start, TaskBlockOption(id: event.eventID, label: Self.blockLabel(start, now: now, calendar: calendar) + " · " + title))
        }.sorted { $0.0 < $1.0 }.map(\.1)
        context.blocks = context.plans.map { TaskBlockOption(id: $0.id, label: $0.title + " · " + $0.when) } + context.blocks
        // Blocks of later days not read yet: the day noted with their tasks says they are still ahead.
        let today = RoutineDays.key(now, calendar)
        for (id, list) in state.blockTasks where known[id] == nil && (state.blockDays[id] ?? "") > today
            && !readDays.contains(state.blockDays[id] ?? "") {
            context.planned.formUnion(list.map(\.taskID))
        }
        return context
    }

    /// «Hoy 16:00», «Mañana 9:00», «lun 26 10:00».
    /// A block's name everywhere (calendar, «Añadir a un bloque», «Después», the picker): its title in Google; only an
    /// untitled block borrows its task's title.
    /// Blocks whose session already ended (also before their hour): no longer planned into, anywhere (bandeja,
    /// «Añadir a un bloque», the picker's «En otros bloques»).
    func endedBlocks() -> Set<String> {
        var shown: [String: String] = [:]
        for event in reading.events + todayEvents where shown[event.planKey] == nil { shown[event.planKey] = event.eventID }
        var ended = Set<String>()
        for record in runtime.sessions.records() where record.phase == "finished" {
            if let event = PlannedEvents.event(record) { ended.insert(shown[event.planKey] ?? event.eventID) }
        }
        return ended
    }

    static func blockName(_ event: CalendarEvent, _ tasks: OrganizerTasks) -> String {
        let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        return OrganizerPlan.taskID(url: event.url).flatMap { tasks.item(id: $0)?.title } ?? "Sin título"
    }

    static func blockLabel(_ start: Date, now: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: start)
        let clock = String(format: "%d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        if calendar.isDate(start, inSameDayAs: now) { return "Hoy " + clock }
        if let next = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(start, inSameDayAs: next) { return "Mañana " + clock }
        return dayNames[calendar, or: {
            let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es_ES"); formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone; formatter.dateFormat = "EEE d"
            return formatter
        }].string(from: start) + " " + clock
    }
    private static let dayNames = Remembered<Calendar, DateFormatter>(limit: 8)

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
        if services.origins == nil { lines.append(OrganizerStatusLine(name: "Orígenes", note: "cargando configuración…", tone: .syncing)) }
        for origin in services.origins ?? [] {
            if let off = origin.off { lines.append(OrganizerStatusLine(name: origin.name, note: off, tone: .off)); continue }
            if let key = origin.cursorKey, let reason = errors[key] {
                lines.append(OrganizerStatusLine(name: origin.name, note: "no se pudo actualizar: " + reason, tone: .error)); continue
            }
            lines.append(OrganizerStatusLine(name: origin.name, note: tasks.refreshedAt == nil ? "actualizando…" : "al día",
                                             tone: tasks.refreshedAt == nil ? .syncing : .ok))
        }
        // What is missing is the Mac's, with its own line: Google was read.
        let missing = calendarQuery.gap != nil
        let google = missing ? calendarQuery.syncing ? "Sincronizando…" : "al día" : runtime.calendar.queryText(calendarQuery)
        lines.append(OrganizerStatusLine(name: "Google Calendar", note: google, tone: calendarQuery.syncing ? .syncing : missing ? .ok : Self.tone(calendarQuery.status)))
        if !calendarQuery.warning.isEmpty, calendarQuery.outdated == nil { lines.append(OrganizerStatusLine(name: "Calendarios", note: calendarQuery.warning, tone: .off)) }
        if let outdated = calendarQuery.outdated { lines.append(OrganizerStatusLine(name: "Calendarios del Mac", note: outdated, tone: .error)) }
        if let gestorProblem { lines.append(OrganizerStatusLine(name: "Gestor", note: "lista de hoy no válida: " + gestorProblem, tone: .off)) }
        if let list = gestorToday, list.day < RoutineDays.key(now(), calendar) {
            lines.append(OrganizerStatusLine(name: "Gestor", note: "sin lista de hoy; sigue la del \(list.day)", tone: .off))
        }
        if let problem = tasks.persistError ?? tasks.loadError {
            lines.append(OrganizerStatusLine(name: "Registro local de tareas", note: problem, tone: .error))
        }
        if let problem = runtime.calendar.queueProblem { lines.append(OrganizerStatusLine(name: "Cambios para Google", note: problem, tone: .error)) }
        if let problem = stateUnsaved ? "no se puede guardar en el disco lo que cambias en los bloques" : stateProblem { lines.append(OrganizerStatusLine(name: "Datos de los bloques", note: problem, tone: .error)) }
        let pending = tasks.units.filter(\.status.isPending).count
        if pending > 0 { lines.append(OrganizerStatusLine(name: "", note: pending == 1 ? "1 cambio sin guardar todavía" : "\(pending) cambios sin guardar todavía", tone: .pending)) }
        screen.setStatus(lines)
        screen.barNotice = Self.notice(lines, google: googleNotice, syncing: calendarQuery.status == "loading" || calendarQuery.syncing,
                                       missing: !calendarQuery.warning.isEmpty)
    }

    /// One pill at a time: Google's reconnection first, then sync errors («Notion: 1 error», «2 errores»), then the
    /// calendar being read from Google («Sincronizando calendario…», while saved events are shown or on first launch).
    static func notice(_ lines: [OrganizerStatusLine], google: OrganizerNotice?, syncing: Bool = false, missing: Bool = false) -> OrganizerNotice? {
        if let google { return google }
        let failed = lines.filter { $0.tone == .error }
        guard !failed.isEmpty else { return syncing ? .syncing : missing ? .missing : nil }
        let count = failed.count, word = count == 1 ? "1 error" : "\(count) errores"
        let names = Set(failed.map(\.name))
        return .error(names.count == 1 ? (names.first! + ": " + word) : word)
    }

    // MARK: Actions

    func showSlot(_ date: Date) {
        mode = .day; board = false
        anchor = date
        render()
        screen.layoutSubtreeIfNeeded()
        let hour = Double(calendar.component(.hour, from: date)) + Double(calendar.component(.minute, from: date)) / 60
        screen.planner.scroll(toHour: max(0, hour - 0.5))
    }

    func connectActions() {
        let column = screen.column, planner = screen.planner
        column.onFocusTask = { [weak planner] in planner?.relatedTask = $0 }
        column.onReturnFromResult = { [weak self] in self?.returnFromSearch() ?? false }
        column.onPlan = { [weak self] task in self?.coalescingRenders { self?.planTask(task) } }
        column.onAddToBlock = { [weak self] task, block in self?.coalescingRenders { self?.addToBlock(task, block) } }
        column.onComplete = { [weak self] id in self?.completeOnce(id) }
        column.onCompleteMemo = { [weak self] id in self?.completeOnce(id) }
        column.onKeepMine = { [weak self] id in self?.keepMine(id) }
        column.onStart = { [weak self] id in self?.coalescingRenders { self?.startTask(id, minutes: nil) } }
        column.onOpen = { [weak self] id in self?.openTask(id) }
        column.onLoadNotes = { [weak self] id in
            guard let self, let item = tasks.item(id: id) ?? tasks.freeItem(id: id) else { return }
            Task { @MainActor in self.screen.column.setNotes(await self.tasks.notes(item), for: id, version: item.version) }
        }
        planner.onRangeChange = { [weak self] mode, anchor in
            guard let self else { return }
            self.mode = mode; self.anchor = anchor; board = false; render()
            followComposingRangeChange(mode: mode, anchor: anchor)
        }
        planner.onStart = { [weak self] id in self?.coalescingRenders { self?.startBlock(id) } }
        planner.onFinish = { [weak self] id in self?.coalescingRenders { self?.finishBlock(id) } }
        planner.onResume = { [weak self] id in self?.coalescingRenders { self?.resumeBlock(id) } }
        planner.onCorrectTime = { [weak self] in self?.correctTime($0, $1, $2, $3) }
        planner.onDescribePause = { [weak self] id, start, from, title, register in
            self?.describePause(id, start: start, from: from, title: title, register: register)
        }
        planner.onPause = { [weak self] id in self?.coalescingRenders { self?.pauseBlock(id) } }
        planner.onExtend = { [weak self] id in if self?.openSession.flatMap({ self?.sessionBlock($0) }) == id { self?.coalescingRenders { self?.extendRunningBlock() } } }
        planner.onDidIt = { [weak self] id in self?.coalescingRenders { self?.claimBlock(id) } }
        planner.onMoveLater = { [weak self] id, to in self?.coalescingRenders { self?.moveLater(id, to: to) } }
        planner.onGestureBegan = { [weak self] in self?.foldNotice() }
        planner.onDropTask = { [weak self] id, start in self?.coalescingRenders { self?.dropTask(id, at: start) } }
        planner.onRetryMove = { [weak self] id in
            guard let self, let move = retryMoves[id], blockWrites[id]?.status == .failed,
                  !reading.stale, event(id) == move.original, reading.worked[id] == nil else { return }
            retryMoves[id] = nil
            changeBlock(id, start: move.start, end: move.end)
        }
        planner.onChangeBlock = { [weak self] id, start, end in self?.coalescingRenders { self?.changeBlock(id, start: start, end: end) } }
        connectBlocks(); connectLog(); connectDoneTasks(); connectDayPlan(); connectPush(); connectPicking(); connectFree(); connectBoard()
        connectReconnect()
    }

    /// Every «Deshacer» of the organizer goes through here (the shell's toast, 8 s), so a new gesture on the planner
    /// can fold that toast and keep its undo on ⌘Z (`foldNotice`). Running it, by button or ⌘Z, forgets it.
    /// `place`: the one kept in the order (`holdUndo`) when the change was made, if its answer came later.
    /// `telling`: who would hear if it were taken back, asked at that moment: it is said first.
    @discardableResult func offerUndo(_ message: String, place: UUID? = nil, telling: @escaping () -> CalendarTelling = { .init() }, action: @escaping () throws -> Void) -> UUID {
        let token = place ?? UUID()
        // Its answer has come while its question is on screen: it is not offered twice.
        if asked?.place == token { asked = UndoQuestion(place: token, message: message, telling: telling, action: action); return token }
        let action = asking(message, token, telling, action)
        let run: () throws -> Void = { [weak self] in
            if self?.liveUndo?.token == token { self?.liveUndo = nil }
            try action()
        }
        liveUndo = (token, run, now().addingTimeInterval(8))
        notices?.gesture()
        shell?.offerUndo(message, id: token) { [weak self] in if let self { try coalescingRenders(run) } else { try run() } }
        return token
    }

    /// The same for a change whose answer has not come yet.
    func fillUndo(_ place: UUID?, _ message: String, telling: @escaping () -> CalendarTelling, action: @escaping () throws -> Void) {
        shell?.fillUndo(place, message, action: asking(message, place, telling, action))
    }
    /// It did not happen: neither its «Deshacer» nor the question about it.
    func dropUndo(_ place: UUID?) {
        shell?.dropUndo(place)
        if let place, asked?.place == place { asked = nil; screen.planner.closeScope() }
    }
    func telling(_ ticket: CalendarUndoTicket?) -> () -> CalendarTelling {
        { [weak self] in ticket.flatMap { self?.runtime.calendar.telling($0) } ?? .init() }
    }
    struct UndoQuestion { let place: UUID?; var message: String, telling: () -> CalendarTelling, action: () throws -> Void }
    /// «Deshacer» of a change its guests hear of: with his yes only. Cancelar keeps it for later.
    func asking(_ message: String, _ place: UUID?, _ telling: @escaping () -> CalendarTelling, _ action: @escaping () throws -> Void) -> () throws -> Void {
        { [weak self] in
            guard let self else { return }
            let told = telling()
            if let running = runningBlock, told.events.contains(running.eventID) { stillHere() }
            guard told.guests > 0 else { try action(); return }
            // The question before this one is answered, and ⌘Z has just said «Deshecho», which it is not yet.
            screen.planner.closeScope(); shell?.notify("")
            asked = UndoQuestion(place: place, message: message, telling: telling, action: action)
            screen.planner.askScope(verb: "Deshacer", title: told.title, repeats: false, note: Self.told(told.guests, told.listed), button: "Deshacer y avisar", writes: [.this]) { [weak self] yes in
                guard let self, let last = asked else { return }
                asked = nil
                guard yes != nil else { offerUndo(last.message, place: last.place, telling: last.telling, action: last.action); return }
                // Somebody came with the question on screen: he has not said yes to that.
                guard last.telling().who.isSubset(of: told.who) else { try? asking(last.message, last.place, last.telling, last.action)(); return }
                undoTells = true; defer { undoTells = false }
                // Before it runs, as ⌘Z: what the change has to say (a room to book again) stays over it.
                shell?.notify("Deshecho: " + last.message, expiresAfter: 4)
                do { try coalescingRenders(last.action) } catch { undoRefused(error.localizedDescription) }
            }
        }
    }

    /// Takes back one change of the calendar; refused later by Google, it is said and ⌘Z does not go on to an older one.
    func undoCalendar(_ ticket: CalendarUndoTicket) throws {
        let renewed = runtime.calendar.telling(ticket).newMeet
        try runtime.calendar.undo(ticket, tellingGuests: undoTells) { [weak self] error in self?.undoRefused(error.localizedDescription) }
        if renewed { shell?.notify("Deshecho. Comprueba el enlace del Meet: puede ser nuevo.", expiresAfter: 8) }
    }
    func undoRefused(_ reason: String) { shell?.forgetUndo(); shell?.notify("No se ha podido deshacer. " + reason); render() }

    /// A new drag on the planner (move, resize, create): the last action's toast goes away so it never stays over
    /// the new gesture; its «Deshacer» stays on ⌘Z until the next notice.
    func foldNotice() {
        guard let live = liveUndo else { return }
        liveUndo = nil
        if now() < live.deadline { shell?.keepUndo(live.action) }
    }

    /// Confirms one unit through the engine and offers its undo with the shell's notice.
    /// `after` gets the stored unit (nil when it could not be stored) once the write ends; `undone` runs when its
    /// «Deshacer» is used, so local state tied to the write goes back with it.
    /// `undo`: the same one-shot «Deshacer» the window offers, for another surface (the notch) to offer too.
    /// `offer` false: the caller groups this undo with others under its own notice (one gesture, one «Deshacer»).
    func write(_ unit: TaskWriteUnit, notice: String, after: ((TaskWriteUnit?) -> Void)? = nil, undone: (() -> Void)? = nil,
               undo: ((@escaping () -> Void) -> Void)? = nil, offer: Bool = true) {
        var used = false
        // The unit's own id: whoever undoes it from another surface takes it out of ⌘Z too.
        let place = UUID(uuidString: unit.id) ?? UUID()
        let action: () -> Void = { [weak self] in
            guard !used else { return }
            used = true
            self?.shell?.dropUndo(place)
            self?.undoUnit(unit.id, restore: undone ?? {})
        }
        // «Deshacer» comes with the gesture, not with the origin's answer: ⌘Z right after it undoes this and never the one before.
        // Used meanwhile, it waits its turn behind the write.
        tasks.keep([unit])
        let offered = offer ? offerUndo(notice, place: place, action: action) : nil
        Task {
            let stored = await tasks.confirm(unit)
            after?(stored)
            guard let stored, Self.reached(stored) else {
                // Refused: there is nothing to undo and its row says why.
                if let offered, liveUndo?.token == offered { liveUndo = nil }
                shell?.dropUndo(offered)
                return
            }
            if !used { undo?(action) }
        }
    }

    /// Runs a unit's undo and lets local state follow what the origin says: undone (also a write cancelled before it
    /// was sent) restores it; still on its way, it waits a little; refused or changed meanwhile, local state keeps what
    /// the origin has and the reason is said.
    func undoUnit(_ unitID: String, restore: @escaping () -> Void) {
        tasks.keep(undo: unitID); render()
        Task { @MainActor in
            guard var unit = await tasks.undo(unitID: unitID) else { return }
            var tries = 0
            while unit.status == .undoing, tries < 20 {
                try? await Task.sleep(nanoseconds: 250_000_000); tries += 1
                unit = tasks.units.first { $0.id == unitID } ?? unit
            }
            switch unit.status {
            case .undone: restore()
            // Still on its way: the local marks wait for the engine's answer, however late (`settlePendingUndos`).
            case .undoing: pendingUndos[unitID] = restore; shell?.notify("Deshaciendo: se aplicará cuando el origen responda.")
            // Refused in the meantime: there is nothing of it.
            case .failed, .expired: break
            default: shell?.forgetUndo(); shell?.notify(Self.undoRefusal(unit))
            }
            render()
        }
    }
    /// Undos sent and not answered yet: the unit's id → what goes back locally once its undo is confirmed.
    /// Settled on every render (cheap: a lookup per pending undo).
    func settlePendingUndos() {
        guard !pendingUndos.isEmpty else { return }
        for (unitID, restore) in pendingUndos {
            guard let unit = tasks.units.first(where: { $0.id == unitID }) else { pendingUndos[unitID] = nil; continue }
            switch unit.status {
            case .undoing: continue
            case .undone: pendingUndos[unitID] = nil; restore()
            default: pendingUndos[unitID] = nil; shell?.forgetUndo(); shell?.notify(Self.undoRefusal(unit))
            }
        }
    }
    /// Deleted tasks that are back without all they had under them, whoever asked (⌘Z, the notch, the iPhone) and however late: said once he is
    /// here, and not over a button of something else.
    func tellMissing() {
        let short = tasks.units.filter { unit in unit.writes.contains { $0.missing > 0 } && !toldMissing.contains(unit.id) }
        guard !short.isEmpty, let shell, shell.windowVisible, shell.applicationActive, !shell.offers else { return }
        toldMissing.formUnion(short.map(\.id))
        shell.notify(short.map { unit in
            let missing = unit.writes.map(\.missing).reduce(0, +)
            return "«\(unit.title)» ha vuelto sin \(missing == 1 ? "una de sus subtareas" : "\(missing) de sus subtareas"): su lista no la\(missing == 1 ? "" : "s") ha aceptado."
        }.joined(separator: " "))
    }
    static func undoRefusal(_ unit: TaskWriteUnit) -> String {
        unit.writes.contains { $0.undo == .failed("repeats") } ? "No se pudo deshacer: se repite y ya ha pasado a su siguiente fecha." : undoRefusal(unit.status)
    }
    static func undoRefusal(_ status: TaskUnitStatus) -> String {
        switch status {
        case .undoBlocked: "No se pudo deshacer: otra acción depende de esta."
        case .undoConflict: "No se pudo deshacer: la tarea cambió en su origen."
        default: "No se pudo deshacer: el origen no respondió."
        }
    }

    /// The write got to its origin or is on its way there.
    static func reached(_ unit: TaskWriteUnit) -> Bool { unit.writes.contains { $0.state == .applied || $0.state == .pending } }

    /// Why a write did not get to its origin, in words for the row that asked (nil when it got there or is queued).
    static func refusal(_ unit: TaskWriteUnit?, source: String) -> String? {
        guard let unit else { return "\(source) no respondió" }
        if reached(unit) { return nil }
        for write in unit.writes {
            switch write.state {
            case .failed("unknown task") where write.change == .take, .conflict where write.change == .take: return "Ya la tiene otra persona"
            case .failed(let reason): return Self.readable(reason, source: source)
            case .conflict: return "La tarea cambió en \(source)"
            case .expired: return "Venció antes de enviarse"
            // Looked for and not there: nobody sends it again but Ángel.
            case .unconfirmed: return "\(source) no confirma que se guardara: repítelo si no está"
            default: continue
            }
        }
        return "\(source) no respondió: se reintentará"
    }

    /// The engine's causes («deleted», «ignored by origin», «403 forbidden»…) as one short sentence with the origin
    /// and what to do next.
    static func readable(_ reason: String, source: String) -> String {
        let text = reason.lowercased()
        let status = Int(text.split(separator: " ").first ?? "")
        if text == "deleted" || status == 404 { return "Ya no existe en \(source)" }
        if text == "ignored by origin" { return "\(source) no guardó el cambio: ábrela allí" }
        if status == 401 || status == 403 { return "\(source) no da permiso: revisa la conexión en Ajustes" }
        if status == 429 { return "\(source) está ocupado: prueba en un momento" }
        if let status, status >= 500 { return "\(source) falló: prueba en un momento" }
        if let range = reason.range(of: " is not a property that exists", options: .caseInsensitive) {
            let column = Self.stripHTTPStatus(String(reason[..<range.lowerBound]), status: status)
            if !column.isEmpty { return "Falta la columna «\(column)» en \(source)" }
        }
        if let range = reason.range(of: " is expected to be ", options: .caseInsensitive) {
            let column = Self.stripHTTPStatus(String(reason[..<range.lowerBound]), status: status)
            if !column.isEmpty { return "La columna «\(column)» de \(source) tiene otro tipo" }
        }
        if text.contains("no date property") { return "\(source) no tiene columna de fecha" }
        if text.contains("no priority property") { return "\(source) no tiene columna de prioridad" }
        if text.contains("tiene varios proyectos") { return "Tiene varios proyectos: cámbialos en \(source)" }
        if text.contains("no repite tareas") { return "\(source) no repite tareas" }
        return "\(source) no aceptó el cambio"
    }

    /// Strips only a single leading HTTP status code (e.g. "400 ") so column names starting with digits ("2026 Objetivo") stay intact.
    private static func stripHTTPStatus(_ text: String, status: Int?) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let status else { return trimmed }
        let code = String(status)
        if trimmed.hasPrefix(code + " ") { return String(trimmed.dropFirst(code.count)).trimmingCharacters(in: .whitespaces) }
        return trimmed
    }

    /// One reversible operation for completing and reopening, whichever surface starts it (row, block card, picker,
    /// notch): it changes the local marks (done, the block's outcome, the task in focus), writes the origin, and puts
    /// those marks back exactly if the origin refuses or «Deshacer» gets there.
    /// `settled` runs once the write ends, whatever its outcome (the notch drops its «hecha» mark then).
    /// `block`: the block card's check, which also records the task done in that block (with no session running).
    /// `undo`: the operation's one «Deshacer», for the notch to offer as well.
    /// `settled` gets the refusal's reason (nil when the write got to its origin or is queued for it) and whether it
    /// is only queued (accepted here, to reach the origin later).
    /// `unit`: the write's name, when who asks may ask again.
    func complete(_ id: String, inBlock block: String? = nil, unit: String = UUID().uuidString, settled: ((_ refusal: String?, _ queued: Bool) -> Void)? = nil, undo: ((@escaping () -> Void) -> Void)? = nil,
                  offer: Bool = true) {
        guard let item = tasks.item(id: id) else { settled?("La tarea ya no está", false); return }
        // Without an offer it is not a gesture here: the iPhone or T3 asked for it.
        if offer { stillHere(task: id) }
        let change: TaskChange = item.completed ? .uncomplete : .complete
        // What completing changes here (done mark, the block's outcome, the task in focus) comes back if the origin
        // refuses the write or «Deshacer» runs: the task, its block and the notch always agree.
        let doneBefore = state.tasksDone[id]
        let outcomes = state.blockTasks.compactMapValues { list in list.first { $0.taskID == id }?.outcome }
        let focusedSession = openSession.flatMap { focusTask($0.id) == id ? $0.id : nil }
        let restore: () -> Void = { [weak self] in
            guard let self else { return }
            state.tasksDone[id] = doneBefore
            for (block, outcome) in outcomes {
                guard var list = state.blockTasks[block], let index = list.firstIndex(where: { $0.taskID == id }) else { continue }
                list[index].outcome = outcome; state.blockTasks[block] = list
            }
            for (block, list) in state.blockTasks where outcomes[block] == nil {
                guard let index = list.firstIndex(where: { $0.taskID == id }), list[index].outcome != nil else { continue }
                var list = list; list[index].outcome = nil; state.blockTasks[block] = list
            }
            // Back in focus only in the same session, and only if nothing else was chosen meanwhile.
            if change == .complete, let focusedSession, openSession?.id == focusedSession, focusTask(focusedSession) == nil { switchFocus(to: id) }
            saveState(); render(); scheduleLog()
        }
        if change == .complete, let block, var list = state.blockTasks[block], let index = list.firstIndex(where: { $0.taskID == id }) {
            list[index].outcome = PlannerBlockTask.Outcome.complete.rawValue; state.blockTasks[block] = list
        }
        if change == .complete { completing.insert(id); stopFocus(id) } else {
            if state.tasksDone.removeValue(forKey: id) != nil { saveState(); scheduleLog() }
            clearOutcome(id)
        }
        write(TaskWriteUnit(id: unit, title: item.title, writes: [TaskWrite(change, taskID: id)]),
            notice: item.completed ? "Reabierta en \(OrganizerText.source(item))." : "Hecha en \(OrganizerText.source(item)).",
            after: { [weak self] stored in
                if self?.completing.remove(id) != nil { self?.render() }
                if stored.map(Self.reached) != true { restore() }
                let queued = stored.map { unit in unit.writes.contains { $0.state == .pending } && !unit.writes.contains { $0.state == .applied } } ?? false
                settled?(Self.refusal(stored, source: OrganizerText.source(item)), queued)
            }, undone: restore, undo: undo, offer: offer)
    }

    /// `notice`: what its «Deshacer» says, when it is not the change itself. `placed`: where the change leaves the task.
    func edit(_ id: String, _ changes: [TaskChange], notice: String? = nil, placed: TaskPlacement.Kind? = nil, settled: ((TaskWriteUnit?) -> Void)? = nil) {
        guard let item = tasks.item(id: id), !changes.isEmpty else { return }
        // Reopening (the row's checkbox on a done task) is the same operation as from a block or the notch.
        if changes == [.uncomplete], item.completed { complete(id, settled: { _, _ in settled?(nil) }); return }
        // Reopened before the completion showed here: no block keeps it done either.
        if changes.contains(.uncomplete) { clearOutcome(id); render() }
        // A new day or another list of his says where it stands now, whatever he had put before.
        let puts = placed ?? changes.lazy.compactMap { change -> TaskPlacement.Kind? in
            switch change { case let .setDue(due): self.placement(for: due, of: id); case .setLabel: .later; default: nil }
        }.first
        let back = puts.map { place(id, $0) }
        write(TaskWriteUnit(title: item.title, writes: changes.map { TaskWrite($0, taskID: id) }),
              notice: notice ?? moveNotice(changes) ?? OrganizerText.editNotice(changes, source: OrganizerText.source(item), today: now(), calendar: calendar),
              after: { stored in
                  if stored.map(Self.reached) != true { back?() }
                  settled?(stored)
              }, undone: back)
    }

    /// «+ Añadir tarea» in the notch: a task in the default origin (Ajustes) for today, with its undo.
    func createFromColumn(title: String, due: TaskDue?) {
        guard let destination = services.createIn else { shell?.notify("Conecta Todoist, Notion o Recordatorios en Ajustes para crear tareas."); return }
        let place = shell?.holdUndo(), making = createTask(title: title, due: due, origin: destination.origin, minutes: nil)
        Task {
            let (_, steps, id) = await making.value
            render()
            guard !steps.isEmpty, tasks.item(id: id) != nil else { shell?.dropUndo(place); return }
            offerUndo("\(Self.quoted(title)) creada en \(destination.label).", place: place) { [weak self] in self?.undoUnits(steps) }
        }
    }

    /// «Quedarme con esta»: sends Deep Work's value again over the one changed in the origin.
    func keepMine(_ id: String) {
        guard let item = tasks.item(id: id),
              let unit = tasks.units.last(where: { $0.writes.contains { $0.taskID == id && { if case .conflict = $0.state { true } else { false } }($0) } }) else { return }
        let changes = unit.writes.filter { $0.taskID == id }.filter { if case .conflict = $0.state { true } else { false } }.map(\.change)
        write(TaskWriteUnit(title: item.title, writes: changes.map { TaskWrite($0, taskID: id) }), notice: "Guardada tu versión en \(OrganizerText.source(item)).")
    }

    /// The row contributes a task to one block. Only confirming the draft starts a new session.
    func startTask(_ id: String, minutes: Int?) {
        guard tasks.item(id: id)?.completed == false, screen.blockEditor == nil else { return }
        if composing != nil { addComposeTask(id); return }
        if switchToTask(id) { return }
        guard openSession == nil else {
            shell?.notify("Termina la sesión actual antes de preparar otro bloque.")
            return
        }
        if let block = currentBlock(containing: [id]) { startBlock(block, focus: id); return }
        guard canPlan else { calendarSetup(); return }
        if mode != .day || !calendar.isDate(anchor, inSameDayAs: now()) {
            mode = .day; anchor = calendar.startOfDay(for: now()); render()
        }
        let from = dropStart(now()), limit = composeLimit(from: from)
        let wanted = from.addingTimeInterval(TimeInterval((minutes ?? OrganizerDrop.blockMinutes) * 60))
        let end = max(from.addingTimeInterval(900), min(limit, wanted))
        startComposing(start: from, end: end, limit: limit, tasks: [id], starts: true)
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
            if finished, let taskID = focusTask(watched),
               let record = active?.id == watched ? active : runtime.sessions.records().first(where: { $0.id == watched }),
               let block = workBlock(record), checklist(block) == [taskID],
               let item = tasks.item(id: taskID), !item.completed,
               !(tasks.wentOn(taskID)?.confirmedAt.map { calendar.isDate($0, inSameDayAs: now()) } ?? false) {
                shell?.offer("Bloque terminado. ¿Has hecho «\(item.title)»?", button: "Marcar hecha") { [weak self] in
                    guard self?.tasks.item(id: taskID)?.completed == false else { return }
                    self?.complete(taskID)
                }
            }
        }
        watchedSession = active?.phase == "finished" ? nil : active?.id
        scheduleEndWarning()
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

    /// ⌘↵ with nothing under way: today's next block that is still to be done, whatever day is on screen.
    func startNext() {
        // Unread is not empty.
        guard calendarQuery.status == "ready" || calendarQuery.gap != nil || reading.stale else { shell?.notify("Aún no se ha leído el calendario. Prueba en un momento.", expiresAfter: 8); return }
        let next = todayItems(now()).filter { $0.kind == .block && !$0.done && !$0.finished && $0.end > now() }.min { $0.start < $1.start }
        guard let id = next?.id, let event = event(id) ?? knownEvents.first(where: { $0.eventID == id }) else {
            // Without all his calendars, none seen is not none.
            shell?.notify(calendarQuery.gap == nil ? "Hoy no queda ningún bloque. Pulsa una hora libre para poner uno."
                : "No se sabe si hoy queda algún bloque. Calendarios del Mac: \(calendarQuery.error).", expiresAfter: 8); return
        }
        startBlock(event, focus: nil)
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
        finishOpen()
    }

    /// Something Ángel did on this Mac with the open session (or with a task of its block) that leaves no trace in its hours: he was at it, whatever the
    /// iPhone says later of an earlier hour. Not pausing nor ending it: that may be only to stop what he had already ended there.
    func stillHere(task: String? = nil) {
        guard let open = openSession else { return }
        if let task { guard let block = runningBlock, checklist(block).contains(task) else { return } }
        sync?.touched(open.id)
    }

    /// «Pausar» and «Seguir» on the running block.
    func pauseBlock(_ id: String) {
        guard let open = openSession, sessionBlock(open) == id else { return }
        do { if open.phase == "paused" { try runtime.commands.resume(); stillHere() } else { try runtime.commands.pause() } } catch { shell?.notify(error.localizedDescription) }
        render()
    }

    /// Ends the open session the one way, from the grid or the notch's «Terminar»: its time and log kept, its pending
    /// tasks back in the bandeja, one «Deshacer» (the window's and the returned one are the same, used once).
    @discardableResult func finishOpen() -> (() -> Void)? {
        guard let open = openSession else { return nil }
        let record = open.id, running = open.phase == "running", block = sessionBlock(open)
        do { try runtime.commands.finish() } catch { shell?.notify(error.localizedDescription); return nil }
        guard openSession == nil else { shell?.notify("No se pudo terminar el bloque."); return nil }
        let hasTasks = block.map { state.blockTasks[$0]?.isEmpty == false } ?? false
        var used = false
        let undo: () throws -> Void = { [weak self] in
            guard let self, !used else { return }
            used = true
            try runtime.commands.undoFinish(recordID: record)
            if running { try runtime.commands.resume() }
            render()
        }
        let offered = offerUndo(hasTasks ? "Bloque terminado. Revisa las tareas en su ficha." : "Bloque terminado.", action: undo)
        render()
        return { [weak self] in
            self?.shell?.dropUndo(offered)
            do { try undo() } catch { self?.shell?.notify(error.localizedDescription) }
        }
    }

    /// ↻ «Reanudar bloque» on a finished block: its one session opens again, the same record (same id, its time
    /// goes on from where it stopped; the time in between is a pause, never counted). Only while the block's hours
    /// last and its session has time left (`OrganizerPlan.resumable`).
    func resumeBlock(_ id: String, focus: String? = nil) {
        guard let event = reading.events.first(where: { $0.eventID == id }), let record = finishedRecord(for: event),
              OrganizerPlan.resumable(record, end: CalendarDates.parse(event.end), now: now()) else { return }
        let title = Self.blockName(event, tasks)
        switchingSession(to: title) { [weak self] in
            guard let self else { return }
            do {
                try runtime.commands.undoFinish(recordID: record.id)
                try runtime.commands.resume()
                if let focus { switchFocus(to: focus) }
                // Replaces any notice about the block (e.g. «ya está terminado»): what it says now is that it goes on.
                offerUndo("Bloque reanudado.") { [weak self] in
                    // Only that session: by now another one may be under way.
                    guard let self, openSession?.id == record.id else { throw CalendarFailure.conflict("Ese bloque ya no está en marcha.") }
                    try runtime.commands.finish(); render()
                }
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
        // The session takes the block's own name (the one the calendar shows), not its linked task's.
        let taskID = OrganizerPlan.taskID(url: event.url), title = Self.blockName(event, tasks)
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
                try runtime.commands.startPrepared(runtime.calendar.preparedSession(event, minutes: remaining,
                                                                                     objective: objective ?? title, rewritesPlan: true))
                // Started part-way (whole minutes above): the countdown reaches zero at the block's very end, not seconds after.
                if remaining != nil, let end = CalendarDates.parse(event.end) {
                    try? runtime.commands.retarget(endAtMs: end.timeIntervalSince1970 * 1000, objective: nil)
                }
                let resolved = Set((state.blockTasks[event.eventID] ?? []).compactMap { $0.outcome == nil ? nil : $0.taskID })
                let pending = checklist(event).filter { !resolved.contains($0) && self.tasks.item(id: $0)?.completed == false }
                if let first = focus.flatMap({ pending.contains($0) ? $0 : nil }) ?? pending.first {
                    if first == taskID { linkActiveSession(first) }
                    switchFocus(to: first)
                }
            } catch { shell?.notify(error.localizedDescription) }
        }
    }

    @discardableResult func createBlock(title: String, start: Date, end: Date, taskID: String?) -> Bool {
        createBlock(title: title, start: start, end: end, tasks: taskID.map { [$0] } ?? [])
    }

    @discardableResult func createBlock(title: String, start: Date, end: Date, tasks taskIDs: [String]) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmed.isEmpty ? automaticBlockName(for: taskIDs) : trimmed
        var fields = CalendarEvent(calendarID: runtime.calendar.settings.destination, title: finalTitle, start: CalendarDates.text(start), end: CalendarDates.text(end))
        fields.url = taskIDs.first.map(OrganizerPlan.blockURL) ?? ""
        return createNow(fields, kind: "deep", notice: "Bloque creado en Google Calendar.", tasks: taskIDs)
    }

    /// Moves or resizes an own block (a repeating one asks «Solo este / Este y los siguientes / Todos» first).
    /// Moving a task's block to another day also moves the task's day in its origin.
    func changeBlock(_ id: String, start: Date, end: Date) {
        guard let event = reading.events.first(where: { $0.eventID == id }) else { return }
        var fields = event; fields.start = CalendarDates.text(start); fields.end = CalendarDates.text(end)
        if runningBlock?.eventID == id { stillHere() }
        // Google holds what was worked: moving it changes the plan its session keeps, never the worked hours.
        if reading.worked[id] != nil {
            let replanned = replanSessions(from: event, to: fields)
            render()
            if let replanned { offerUndo("Bloque movido.", telling: { CalendarTelling(events: [id]) }) { [weak self] in replanned(); self?.render() } }
            return
        }
        withScope(event, verb: "Mover", to: fields, showing: [.init(id: id, start: start, end: end)], cancelled: { [weak self] in self?.render() }) { [weak self] scope, _, fields in self?.sync?.forgetAside([id]); self?.writeMove(id, start: start, end: end, scope: scope, tells: fields.tellsGuests) }
    }
    /// Writes one block's new hours: in the background with Google, or at once with a store that only writes synchronously.
    func writeMove(_ id: String, start: Date, end: Date, scope: CalendarScope, tells: Bool = false) {
        guard let event = reading.events.first(where: { $0.eventID == id }) else { return }
        var fields = event; fields.start = CalendarDates.text(start); fields.end = CalendarDates.text(end); fields.tellsGuests = tells
        let place = shell?.holdUndo(), follow = scope == .this ? keepFollow(event, start: start) : nil
        do {
            var replanned: (() -> Void)?, ticket: CalendarUndoTicket?, undone = false
            // Both single occurrences and series moves go to Google in the background (0 main-thread network blocks).
            let token = UUID()
            let bgDone: (Error?) -> Void = { [weak self] error in
                // A later change of the same block took over: this one keeps its place in ⌘Z, without a notice.
                guard let self else { return }
                defer { tasks.forget(follow: follow?.id) }
                guard blockWrites[id]?.token == token else {
                    // A newer move of the same block took its notice (⌃⌥→ twice): its task still goes with it, a step at a time.
                    if error != nil { dropUndo(place) }
                    else if !undone, scope == .this, let ticket, let back = followDay(event, start: start, asked: follow, landed: { [weak self] in self?.shell?.fillUndo(place, "Bloque y tarea movidos.") }) {
                        fillUndo(place, "Bloque movido.", telling: telling(ticket)) { [weak self] in try self?.undoCalendar(ticket); replanned?(); back(); self?.render() }
                    }
                    return
                }
                settleWrite(id, token: token, error: error)
                if let error {
                    dropUndo(place); replanned?()
                    if !event.recurrent { retryMoves[id] = (event, start, end) }
                    shell?.notify(error.localizedDescription); render(); return
                }
                render()
                // Taken back while Google answered: nothing follows it.
                if undone { return }
                if scope == .this { movedBlock(event, start: start, replanned: replanned, ticket: ticket ?? runtime.calendar.undoTicket, place: place, follow: follow) }
                else { seriesChanged("Serie movida en Google Calendar.", place, split: scope == .following ? event : nil) }
            }
            let queued = scope == .this
                ? try runtime.calendar.updateInBackground(event, to: fields, done: bgDone)
                : try runtime.calendar.updateSeriesInBackground(event, to: fields, scope: scope, done: bgDone)
            ticket = runtime.calendar.undoTicket
            if queued {
                retryMoves[id] = nil
                blockWrites[id] = (token, .pending)
                // ⌘Z undoes it from now on, without waiting for Google (there may be no network).
                if let ticket, ticket.isUseful {
                    fillUndo(place, "Bloque movido.", telling: telling(ticket)) { [weak self] in try self?.undoCalendar(ticket); undone = true; self?.tasks.forget(follow: follow?.id, trip: true); replanned?(); self?.render() }
                } else { blockSeries(place) }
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
            guard scope == .this else { seriesChanged("Serie movida en Google Calendar.", place, split: scope == .following ? event : nil); return }
            movedBlock(event, start: start, replanned: replanned, ticket: runtime.calendar.undoTicket, place: place, follow: follow); tasks.forget(follow: follow?.id)
        } catch { tasks.forget(follow: follow?.id); dropUndo(place); shell?.notify(error.localizedDescription); render() }
    }

    /// A title in a notice: which one it speaks of, without filling the window.
    static func quoted(_ title: String) -> String {
        guard title.count > 40 else { return "«\(title)»" }
        // Cut between words.
        let words = title.prefix(39).split(separator: " ").dropLast()
        return "«" + (words.isEmpty ? String(title.prefix(39)) : words.joined(separator: " ")) + "…»"
    }
    /// A series change has no «Deshacer»: ⌘Z says it and never goes on to the change before.
    /// `split`: «Este y los siguientes» made a new series; its room is asked for again, and Google decides.
    func seriesChanged(_ notice: String, _ place: UUID? = nil, split: CalendarEvent? = nil) {
        shell?.notify(notice + (split?.hasRoom == true ? " Mira en Google Calendar si la sala sigue reservada." : "")); blockSeries(place)
    }
    @discardableResult func blockSeries(_ place: UUID?) -> UUID? { shell?.blockUndo("Un cambio en una serie solo se corrige a mano.", id: place) }

    /// After a block moved: a task's block taken to another day moves the task's day too; «Deshacer» undoes both.
    func movedBlock(_ event: CalendarEvent, start: Date, replanned: (() -> Void)?, ticket: CalendarUndoTicket, place: UUID?, follow: TaskWriteUnit? = nil) {
        var back: (() -> Void)?
        let who = telling(ticket), undo: () throws -> Void = { [weak self] in try self?.undoCalendar(ticket); replanned?(); back?(); self?.render() }
        let token = offerUndo("Bloque movido.", place: place, telling: who, action: undo)
        // The task is named once its origin has the new day, and only over this change's own notice.
        back = followDay(event, start: start, asked: follow) { [weak self] in
            if self?.shell?.shows(token) == true { self?.offerUndo("Bloque y tarea movidos.", place: token, telling: who, action: undo) }
        }
    }
    /// The task of a block taken to another day goes with it when it was due that day. Returns the way back.
    /// `landed`: its origin has the new day. One Todoist repeats stays, it would refuse it (`TodoistSource`).
    /// `asked`: what was kept for it with the block (`keepFollow`).
    func followDay(_ event: CalendarEvent, start: Date, asked: TaskWriteUnit? = nil, landed: (() -> Void)? = nil) -> (() -> Void)? {
        guard let (item, day) = following(event, start: start) else { return nil }
        return due(item, day, asked: asked, landed: landed)
    }
    /// Before Google is asked for the block: closed meanwhile, its task goes with it all the same (`settleFollows`).
    func keepFollow(_ event: CalendarEvent, start: Date) -> TaskWriteUnit? {
        guard let (item, day) = following(event, start: start, counting: true), let from = CalendarDates.parse(event.start) else { return nil }
        let unit = TaskWriteUnit(title: item.title, writes: [TaskWrite(.setDue(day), taskID: item.id)])
        tasks.keep(.init(event: event.eventID, start: CalendarDates.text(start), from: RoutineDays.key(from, calendar), unit: unit))
        return unit
    }
    /// Google has answered with the app closed: the task goes where its block is, unless somebody has given it another day since.
    func settleFollows() {
        guard stateLoaded, tasks.refreshedAt != nil else { return }
        // Moved several times in a row, it is one trip: from where the first left it to where Google has it.
        for (event, trips) in Dictionary(grouping: tasks.orphans, by: \.event) where !runtime.calendar.waits(event) {
            let days = trips.compactMap { CalendarDates.parse($0.start) }.map { read(visibleRange(mode: .day, anchor: $0)) }, id = runtime.calendar.currentID(event)
            guard days.allSatisfy(\.ready) else { continue }
            let block = days.lazy.flatMap(\.events).first { $0.eventID == id }.flatMap { CalendarDates.parse($0.start) }
            // Of what it had on disk it may be the day it left: it is being read again.
            if block == nil, runtime.calendar.events(in: CalendarRange(start: visibleRange(mode: .day, anchor: now()).start, end: visibleRange(mode: .day, anchor: now()).end)).syncing { continue }
            if let block, let trip = trips.last(where: { CalendarDates.parse($0.start).map { calendar.isDate($0, inSameDayAs: block) } == true }),
               let write = trip.unit.writes.first, case let .setDue(day?) = write.change, let item = tasks.item(id: write.taskID), !item.completed, item.due?.date == trips[0].from {
                _ = due(item, day, asked: trip.unit)
            }
            trips.forEach { tasks.forget(follow: $0.unit.id, trip: true) }
        }
    }
    /// `counting`: with the moves of it that Google has not answered.
    private func following(_ event: CalendarEvent, start: Date, counting: Bool = false) -> (TaskItem, TaskDue)? {
        guard let taskID = OrganizerPlan.taskID(url: event.url), let item = tasks.item(id: taskID), !item.completed, item.repeats == nil || item.origin != .todoist, let old = CalendarDates.parse(event.start),
              !calendar.isDate(old, inSameDayAs: start), ((counting ? tasks.bound(taskID) : nil) ?? dueOnItsWay[taskID]?.day ?? item.due?.date) == RoutineDays.key(old, calendar) else { return nil }
        return (item, TaskDue(date: RoutineDays.key(start, calendar), time: item.due?.time))
    }
    /// Gives a task a day in its origin; the returned closure takes it back, also while the write is on its way.
    func due(_ item: TaskItem, _ due: TaskDue, asked: TaskWriteUnit? = nil, landed: (() -> Void)? = nil) -> () -> Void {
        // One after the other: two days in a row for the same task never cross on their way.
        let before = dueOnItsWay[item.id]?.write, asked = asked ?? TaskWriteUnit(title: item.title, writes: [TaskWrite(.setDue(due), taskID: item.id)])
        tasks.keep([asked])
        let write = Task { () -> String? in
            _ = await before?.value
            let unit = await tasks.confirm(asked)
            if dueOnItsWay[item.id]?.day == due.date { dueOnItsWay[item.id] = nil }
            render(); if unit?.status == .applied { landed?() }; return unit?.id
        }
        dueOnItsWay[item.id] = (due.date, write)
        // What never reached its origin has nothing to take back.
        return { [weak self] in self?.tasks.keep(undo: asked.id); Task {
            guard let id = await write.value, let self, let unit = self.tasks.units.first(where: { $0.id == id }), Self.reached(unit) else { self?.tasks.forget(undo: asked.id); return }
            await self.undoUnits([.unit(id)]).value
        } }
    }

    /// A block with sessions is drawn with the plan they keep (`plannedEvent`), running or finished, so moving,
    /// resizing or renaming it moves their plan too — and retargets the running session so the notch updates at once.
    func replanSessions(from event: CalendarEvent, to fields: CalendarEvent, syncActive: Bool = true) -> (() -> Void)? {
        let records = runtime.sessions.records() + (runtime.sessions.snapshot().active.map { [$0] } ?? [])
        var undo: [() -> Void] = []
        for record in records {
            guard let plan = PlannedEvents.event(record),
                  // Same match as the drawing (OrganizerPlan.sessions): the plan's calendar key may differ from Google's.
                  plan.planKey == event.planKey || plan.eventID == event.eventID else { continue }
            var moved = plan; moved.start = fields.start; moved.end = fields.end; moved.title = fields.title; moved.notes = fields.notes; moved.url = fields.url
            do { try runtime.calendar.associate(sessionID: record.id, with: moved, expectedPlanKey: plan.planKey) }
            catch { shell?.notify(error.localizedDescription); continue }
            let isOpen = syncActive && record.id == openSession?.id
            if isOpen { syncRunningSession(to: moved) }
            undo.append { [weak self] in
                try? self?.runtime.calendar.associate(sessionID: record.id, with: plan, expectedPlanKey: moved.planKey)
                if isOpen { self?.syncRunningSession(to: plan) }
            }
        }
        return undo.isEmpty ? nil : { undo.forEach { $0() } }
    }
}

/// Free time of a day (ORGANIZER-VERIFICATION «Tiempo libre»): gaps of at least 30 min in the working hours
/// (8:00–20:00), from now, minus events and blocks. ⌘N and «Planificar» put a new block in the first one.
enum OrganizerFreeSlots {
    static let workStart = 8, workEnd = 20, minimumGap: TimeInterval = 30 * 60

    /// Free gaps of `day` from now (and up to `until`): working hours minus events and blocks, each at least 30 min.
    static func gaps(items: [PlannerItem], day: Date, now: Date, calendar: Calendar, until: Date? = nil,
                     minimum: TimeInterval = minimumGap, workEnd end: Date? = nil) -> [DateInterval] {
        // Wall-clock hours (by setting, not adding): days with a DST change have 23 or 25 hours.
        let open = calendar.date(bySettingHour: workStart, minute: 0, second: 0, of: day)!
        let close = min(end ?? calendar.date(bySettingHour: workEnd, minute: 0, second: 0, of: day)!, max(open, until ?? .distantFuture))
        let busy = items.filter { $0.kind != .session }
            // Clipped to the working hours on both ends: an event after the close (21:00) ends the last gap at the close.
            .map { item -> DateInterval in
                // A block finished early keeps its outline, but only its worked stretch is busy: the rest is free again.
                let end = item.occupiedEnd
                let start = min(max(item.start, open), close)
                return DateInterval(start: start, end: max(start, min(end, close)))
            }
            .sorted { $0.start < $1.start }
        var cursor = max(now, open), gaps: [DateInterval] = []
        for interval in busy where interval.end > cursor {
            if interval.start > cursor { gaps.append(DateInterval(start: cursor, end: interval.start)) }
            cursor = max(cursor, interval.end)
        }
        if close > cursor { gaps.append(DateInterval(start: cursor, end: close)) }
        return gaps.filter { $0.duration >= minimum }
    }
}
