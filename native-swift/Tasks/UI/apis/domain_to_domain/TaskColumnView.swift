import AppKit

/// The tasks column: its heading, the list by date, «Que no se te olvide» and a foot with «Nueva tarea» and the project
/// filter. Pure presentation: inputs are plain values set with `update`, every action leaves through a callback; the
/// composition turns edits into a confirmed `TaskWriteUnit` and feeds the resulting per-task states back.
///
/// Filling a gap of the day («¿Qué haces a las 13:00?»), half of it here and half in the planner: while the day is
/// choosing for a gap it sets `filling` to that hour; the heading asks, one suggestion goes first, and `onPick` gives the
/// task clicked (or ↵). After placing it, set the next gap's hour, or nil to end; `onCancelFilling` is Esc.
public final class TaskColumnView: NSView {
    // MARK: Inputs
    public private(set) var list = TaskList(missing: .unknown)
    public var items: [TaskItem] { list.items }
    public private(set) var today: Date
    public private(set) var states: [String: TaskRowState] = [:]
    public private(set) var context = TaskColumnContext()
    public let calendar: Calendar
    public var projects = TaskProjects() { didSet { if projects != oldValue { render() } } }
    /// The big heading («Lunes 21») and its quieter second line («diciembre»); nil draws none.
    public var heading: String? { didSet { if heading != oldValue { needsLayout = true; headingView.needsDisplay = true } } }
    public var subheading: String? { didSet { if subheading != oldValue { needsLayout = true; headingView.needsDisplay = true } } }
    /// The block currently being composed in the column; nil when the day is not composing.
    public var composing: TaskBlockComposition? { didSet { if composing != oldValue { if composing != nil { closeDetail(); showsFree = false }; render() } } }
    /// Convenience accessor for the start of the gap being composed (nil when not composing).
    public var filling: Date? {
        get { composing?.start }
        set {
            if let date = newValue {
                if composing?.start != date {
                    let end = date.addingTimeInterval(3600)
                    composing = TaskBlockComposition(start: date, end: end, limit: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? end)
                }
            } else { composing = nil }
        }
    }
    /// Shown instead of the rows while no origin is connected.
    public var emptyHint: String? { didSet { if emptyHint != oldValue { render() } } }
    /// How to add a task, under an empty list («⌥Espacio para apuntar»).
    public var captureHint: String? { didSet { if captureHint != oldValue { render() } } }
    /// The fill behind the column; nil keeps the theme's surface.
    public var surface: NSColor? { didSet { needsDisplay = true; updateEdges() } }
    /// Whether an origin can keep a task's date (a Notion board without a date property cannot).
    public var keepsDates: (TaskOrigin) -> Bool = { _ in true }
    /// The projects a task can be in, its own among them.
    public var places: (TaskItem) -> [TaskPlace] = { _ in [] }

    /// Nobody's tasks of the boards he shares, and whether the column shows them instead of his.
    public private(set) var free: [TaskItem] = []
    public var showsFree = false { didSet { if showsFree != oldValue { closeDetail(); resultID = nil; render(); position = 0; headingView.needsDisplay = true; onShowFree() } } }
    private(set) var backlogOpen = false
    /// The board: the same groups side by side, over the whole window. What asks for the list alone (a block being made up, nobody's) still gets it.
    public var board = false { didSet { if board != oldValue { closeDetail(); render(); position = 0; headingView.needsDisplay = true } } }
    var boardShown: Bool { board && !showsFree && composing == nil && emptyHint == nil }
    /// «42:10», what is left of the block in progress, on its task in the board.
    public var clock = "" { didSet { if clock != oldValue, let id = context.activeID { rows[id]?.clock = clock } } }

    // MARK: Actions
    /// «Asignarme»: the task of nobody's.
    public var onTake: (String) -> Void = { _ in }
    public var onShowFree: () -> Void = {}
    public var onComplete: (String) -> Void = { _ in }
    /// The circle of a delivery in «Que no se te olvide»; what it shows afterwards is `TaskColumnContext.memoStates`.
    public var onCompleteMemo: (String) -> Void = { _ in }
    public var onEdit: (String, [TaskChange]) -> Void = { _, _ in }
    public var onStart: (String) -> Void = { _ in }
    public var onKeepMine: (String) -> Void = { _ in }
    /// The task toggled for the block being composed.
    public var onPick: (String) -> Void = { _ in }
    public var onCancelFilling: () -> Void = {}
    /// Duration changed via quick pill (new length in minutes).
    public var onComposeDuration: (Int) -> Void = { _ in }
    /// «Poner» / «Empezar» pressed to create the composed block.
    public var onComposeCommit: () -> Void = {}
    /// «Nueva tarea», or N: the one capture field.
    public var onNewTask: () -> Void = {}
    /// A new filter (empty: every project).
    public var onFilterProjects: (Set<String>) -> Void = { _ in }
    public var onEditProjects: () -> Void = {}
    /// «Abrir en Todoist ↗», or a memo: the task id.
    public var onOpen: (String) -> Void = { _ in }
    /// «Abrir» on a row: the link saved with the task.
    public var onOpenLink: (String) -> Void = { _ in }
    public var onPlan: ((String) -> Void)?
    /// «Añadir a un bloque ▸» on a row (task id, block id): the same as dropping the task on that block.
    /// Beside «Nueva tarea»: the same field, listening. nil: no microphone.
    public var onSpeak: (() -> Void)? { didSet { speak.press = onSpeak ?? {}; speak.isHidden = onSpeak == nil; needsLayout = true } }
    public var onAddToBlock: ((String, String) -> Void)?
    /// A task put by hand where it stands now; with `date`, among those with a day.
    public var onPlace: (_ id: String, _ bucket: TaskBucket, _ date: String?) -> Void = { _, _, _ in }
    /// «Pausar» and «Seguir» on the task in progress.
    public var onPause: () -> Void = {}
    public var onFocusTask: (String?) -> Void = { _ in }
    public var onReturnFromResult: () -> Bool = { false }
    /// «Abrir Ajustes» under `emptyHint` (nil: no button).
    public var onConnect: (() -> Void)? { didSet { render() } }
    /// A detail card opened on a task without a synced description (Notion keeps it in the page body): the answer comes
    /// back through `setNotes(_:for:version:)`; each task version is asked once.
    public var onLoadNotes: ((String) -> Void)?

    // MARK: Parts
    let style = TaskStyle()
    let scroll = SystemScrollView(), document = TaskDocumentView()
    let headingView = TaskHeading()
    /// The fades where rows slide under the heading and over the foot.
    let edge = TaskScrollEdge(bottom: false), footEdge = TaskScrollEdge(bottom: true)
    let speak = TaskMic(), newTask: TaskButton, filterButton: TaskButton, emptyAction: TaskButton, parkedToggle: TaskButton
    static let durationPresets: [(minutes: Int, label: String)] = [(30, "30 min"), (60, "1 h"), (90, "1 h 30"), (120, "2 h"), (180, "3 h")]
    private(set) var composeDurationPills: [TaskButton] = []
    let composeCancel: TaskButton, composeCommit: TaskButton
    private(set) var freeSwitch: TaskSwitch!
    private(set) var rows: [String: TaskRowView] = [:]
    private(set) var memoRows: [TaskMemoRow] = []
    private(set) var listing = TaskListing()
    /// «Más adelante» unfolded.
    public private(set) var parkedOpen = false
    /// A located task the list does not show (filtered, a subtask, in a block): on top until Esc.
    var resultID: String?
    var detail: TaskDetailCard?, detailID: String?, detailMonitor: Any?, detailPopover: SystemPopover?, detailClosedBy: (id: String, click: Int)?
    /// Descriptions read on demand, by task id, for the version they were read at.
    var loadedNotes: [String: (version: String, text: String?)] = [:], askedNotes: Set<String> = []
    private(set) var scrolling = false
    private var settle: DispatchWorkItem?, lastOffset: CGFloat = 0, scrollToken: NSObjectProtocol?
    /// Passes of `layoutRows` (checks: an identical render lays nothing out).
    private(set) var layoutPasses = 0

    public init(frame: NSRect, today: Date, calendar: Calendar = .current) {
        self.today = today; self.calendar = calendar
        newTask = TaskButton(.add, title: "Nueva tarea", label: "Nueva tarea", style: style) {}
        filterButton = TaskButton(.menu, title: "Todo", label: "", style: style) {}
        emptyAction = TaskButton(.text, title: "Abrir Ajustes", label: "Abrir Ajustes", style: style) {}
        parkedToggle = TaskButton(.link, label: "", style: style) {}
        composeCancel = TaskButton(.cancelCompose, title: "Cancelar", label: "Cancelar", style: style) {}
        composeCommit = TaskButton(.confirm, title: "Poner", label: "Poner", style: style) {}
        super.init(frame: frame)
        newTask.handler = { [weak self] in self?.onNewTask() }
        filterButton.handler = { [weak self] in self?.openFilter() }
        emptyAction.handler = { [weak self] in self?.onConnect?() }
        parkedToggle.handler = { [weak self] in self?.toggleFold() }
        freeSwitch = TaskSwitch(style: style) { [weak self] in self?.showsFree.toggle() }; freeSwitch.isHidden = true
        composeCancel.handler = { [weak self] in self?.onCancelFilling() }
        composeCommit.handler = { [weak self] in self?.onComposeCommit() }
        composeDurationPills = Self.durationPresets.map { preset in
            TaskButton(.duration(false), title: preset.label, label: "Duración \(preset.label)", style: style) { [weak self] in
                self?.onComposeDuration(preset.minutes)
            }
        }
        document.style = style
        document.addSubview(emptyAction); document.addSubview(parkedToggle)
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.borderType = .noBorder
        scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = document
        scroll.onRoom = { [weak self] in self?.layoutRows() }
        scroll.contentView.postsBoundsChangedNotifications = true
        scrollToken = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView,
                                                             queue: .main) { [weak self] _ in self?.followDetail(); self?.scrolled() }
        headingView.paint = { [weak self] in self?.drawHeading() }
        for view in [headingView, scroll, edge, footEdge, freeSwitch, newTask, speak, filterButton, composeCancel, composeCommit] + composeDurationPills as [NSView] {
            addSubview(view)
        }
        registerForDraggedTypes([TasksUI.dragType])
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Tareas")
        render()
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit {
        if let scrollToken { NotificationCenter.default.removeObserver(scrollToken) }
        if let detailMonitor { NSEvent.removeMonitor(detailMonitor) }
    }
    public override var isFlipped: Bool { true }

    /// The organizer calls this every minute and after every refresh: the same tasks on the same day change nothing, so the
    /// list keeps its frames and its scroll and nothing is laid out or drawn again.
    public func update(items list: TaskList, today: Date, states: [String: TaskRowState] = [:], context: TaskColumnContext = TaskColumnContext(),
                       free: [TaskItem] = []) {
        let sameDay = calendar.isDate(today, inSameDayAs: self.today)
        self.today = today
        for row in rows.values { row.follow(today, sameDay: sameDay) }
        guard list != self.list || states != self.states || context != self.context || free != self.free || !sameDay else { return }
        self.free = free; self.list = list; self.states = states; self.context = context
        render()
    }

    /// The tasks in the order shown (other lists of tasks, like a block's picker, follow it).
    public var orderedIDs: [String] { listing.sections.flatMap(\.items).map(\.id) }

    /// The last task that had the keyboard.
    private var lastFocus: String?

    // MARK: Rendering

    /// The task put forward for the gap, and why.
    var suggestion: TaskSuggestion? {
        guard filling != nil else { return nil }
        let subtasks = Set(items.filter { $0.parentID != nil }.map(\.id))
        return TaskSuggestion.first(in: items.filter { projects.shows($0.id) }, today: today, calendar: calendar,
                                    excluding: context.planned.union(context.running).union(context.activeID.map { [$0] } ?? []).union(subtasks))
    }

    static func composeDurationText(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(String(format: "%02d", m))"
    }
    static func composeCommitTitle(_ comp: TaskBlockComposition) -> String {
        comp.starts ? "Empezar bloque" : "Poner bloque"
    }

    func render() {
        let suggestion = suggestion, projects = projects, selected = Set(composing?.tasks ?? [])
        let shownItems = items.filter { projects.shows($0.id) || selected.contains($0.id) }
        func listing(_ open: Bool) -> TaskListing {
            TaskListing(items: shownItems, today: today, calendar: calendar, context: context, parkedOpen: open,
                        filling: composing != nil, board: boardShown, suggestion: suggestion?.id, first: { projects.isFirst($0.id) })
        }
        self.listing = listing(parkedOpen)
        // What he is writing is never folded away from under him, wherever its task goes meanwhile.
        if !parkedOpen, let edited = rows.first(where: { $0.value.editor != nil })?.key, let bucket = self.listing.buckets[edited], TaskBucket.later.contains(bucket) { self.listing = listing(true) }
        if let resultID, !self.listing.sections.contains(where: { $0.items.contains { $0.id == resultID } }), let match = items.first(where: { $0.id == resultID }) {
            let title = (projects.shows(resultID) ? "Resultado" : "Fuera del filtro") + " · Esc para volver"
            self.listing.sections.insert(TaskSection(kind: .running, title: title, items: [match]), at: 0)
        }
        let free = free.filter { projects.shows($0.id) }
        if showsFree { self.listing = TaskListing(free: free, backlogOpen: backlogOpen, first: { projects.isFirst($0.id) }) }
        else if composing == nil, resultID == nil, list.missing == .nothing { self.listing.offer(free, first: { projects.isFirst($0.id) }) }
        if emptyHint != nil { self.listing.sections = [] }
        // With nobody's to show or his to go back to; while a block is made up, only his.
        freeSwitch.isHidden = emptyHint != nil || composing != nil || self.free.isEmpty && !showsFree
        freeSwitch.show(showsFree ? items.filter { !$0.completed && $0.parentID == nil && $0.repeats != TaskRepeat.yearly }.count : free.filter { !TaskListing.inBacklog($0) }.count, back: showsFree)
        let nobodys = Set(free.map(\.id))
        filterButton.isHidden = projects.list.isEmpty; filterButton.title = projects.label
        filterButton.tint = projects.filter.isEmpty ? nil : style.foreground
        filterButton.setAccessibilityLabel("Filtrar por proyecto: " + projects.label)
        newTask.isHidden = emptyHint != nil; speak.isHidden = newTask.isHidden || onSpeak == nil

        let isComposing = composing != nil
        composeCancel.isHidden = !isComposing; composeCommit.isHidden = !isComposing
        if let comp = composing {
            let maxMin = max(15, comp.maxMinutes), curMin = min(maxMin, max(15, comp.minutes))
            let commitTitle = Self.composeCommitTitle(comp)
            composeCommit.title = commitTitle; composeCommit.setAccessibilityLabel(commitTitle + (comp.tasks.isEmpty ? "" : comp.tasks.count == 1 ? " con 1 tarea" : " con \(comp.tasks.count) tareas"))
            let hourTint = style.hour(hour(of: comp.start))
            for (preset, pill) in zip(Self.durationPresets, composeDurationPills) {
                let fits = preset.minutes <= maxMin
                pill.isHidden = !fits
                pill.isEnabled = fits
                pill.toolTip = nil
                if fits { pill.changes { pill.tint = hourTint; pill.kind = .duration(curMin == preset.minutes) } }
            }
        } else {
            for pill in composeDurationPills { pill.isHidden = true }
        }

        let missing = Set(context.today?.missing.map(\.id) ?? [])
        let composeHour = composing.map { hour(of: $0.start) }
        var visible: [String: TaskRowView] = [:]
        for item in self.listing.sections.flatMap(\.items) {
            let row = rows[item.id] ?? makeRow(item)
            row.hoverSuspended = scrolling
            var look = TaskRowView.Look()
            look.free = nobodys.contains(item.id)
            look.children = self.listing.children[item.id] ?? []; look.state = states[item.id]
            look.active = item.id == context.activeID; look.project = projects.project(item.id)
            look.placeholder = missing.contains(item.id); look.switching = context.switching; look.filling = isComposing
            look.plain = !isComposing && !look.free; look.bucket = look.plain ? self.listing.buckets[item.id] : nil
            look.worked = look.plain && !look.active ? context.worked[item.id] : nil
            look.clock = boardShown && look.active; look.paused = look.clock && context.paused
            look.picked = selected.contains(item.id); look.pickedHour = composeHour
            // «Universidad · Todoist»: its project, or the list it is in, and its origin.
            let place = look.project?.name ?? item.project
            look.meta = [place, look.placeholder ? "sin cargar" : TaskText.origin(item.origin, besides: place)].filter { !$0.isEmpty }
            if let comp = composing, item.id == suggestion?.id {
                if comp.tasks.isEmpty { look.highlight = .init(hour: hour(of: comp.start), reason: suggestion!.reason) }
                else { look.reason = suggestion!.reason }
            }
            row.configure(item: item, look: look); if look.active { row.clock = clock }
            visible[item.id] = row
        }
        for (id, row) in rows where visible[id] == nil { row.editor?.rowGone(); row.removeFromSuperview() }
        rows = visible
        renderMemos()
        if let id = detailID { rows[id] == nil ? closeDetail() : showDetail(id) }
        needsDisplay = true
        layoutFrames()
    }
    /// The task answered with the keyboard on it hands the keyboard over there and then, to the next one still open (or the one
    /// before, at the end). Nothing is left for later: a sync or a drag never moves the focus.
    private func answer(_ id: String, _ act: () -> Void) {
        let held = rows[id].map { window?.firstResponder === $0 } ?? false, wasDone = rows[id]?.item.completed ?? false
        let order = orderedIDs, at = order.firstIndex(of: id)
        act()
        guard held, let at, window?.firstResponder === rows[id] || !(window?.firstResponder is NSView) else { return }
        let next = (order[(at + 1)...] + order[..<at].reversed()).first { rows[$0].map { wasDone || !$0.item.completed } ?? false }
        if next.map(focusRow) != true { window?.makeFirstResponder(newTask) }
    }

    private func renderMemos() {
        let memos = emptyHint == nil && filling == nil && !showsFree ? context.memos : [], words = memos.map { TaskText.memo($0, today: today, calendar: calendar) }
        // The same row while its reminder is there: another one leaving takes neither its circle nor the keyboard from it.
        var kept = Dictionary(memoRows.map { ($0.memo.id, $0) }, uniquingKeysWith: { a, _ in a })
        defer { kept.values.forEach { $0.removeFromSuperview() } }
        memoRows = zip(memos, words).map { memo, when in
            if let row = kept[memo.id], row.memo.yearly == memo.yearly { kept[memo.id] = nil; row.show(memo, when: when, context.memoStates[memo.id]); return row }
            let row = TaskMemoRow(memo, when: when, style: style)
            row.show(memo, when: when, context.memoStates[memo.id])
            row.onOpen = { [weak self] in self?.onOpen(memo.id) }
            row.onDelete = { [weak self] in self?.onEdit(memo.id, [.delete]) }
            row.onComplete = { [weak self] in self?.onCompleteMemo(memo.id) }
            document.addSubview(row)
            return row
        }
    }

    private func makeRow(_ item: TaskItem) -> TaskRowView {
        let row = TaskRowView(item: item, today: today, calendar: calendar, style: style), id = item.id, origin = item.origin
        row.onComplete = { [weak self] in self?.onComplete($0) }
        row.onEdit = { [weak self] in self?.onEdit($0, $1) }
        row.onStart = { [weak self] in self?.onStart($0) }
        row.onTake = { [weak self] in self?.onTake($0) }
        row.onOpen = { [weak self] in self?.onOpen($0) }
        row.onOpenLink = { [weak self] in self?.onOpenLink($0) }
        row.onKeepMine = { [weak self] in self?.onKeepMine($0) }
        row.onResize = { [weak self] in self?.layoutRows() }
        row.onMove = { [weak self, weak row] step in if let self, let row { moveFocus(from: row, by: step) } }
        row.onClick = { [weak self] in
            guard let self else { return }
            if filling != nil { onPick(id) } else if detailID == id { closeDetail() } else if !closedByThisClick(id) { showDetail(id) }
        }
        row.onPause = { [weak self] in self?.onPause() }
        row.onPlace = { [weak self] in self?.onPlace(id, $0, nil) }
        row.onLane = { [weak self, weak row] step in if let self, let row { moveLane(from: row, by: step) } }
        row.onFocus = { [weak self] in self?.lastFocus = id; self?.onFocusTask(id) }
        row.onAnswer = { [weak self] in self?.answer(id, $0) }
        if onPlan != nil { row.onPlan = { [weak self] in self?.onPlan?(id) } }
        row.blockOptions = { [weak self] in self?.context.blocks ?? [] }
        row.onAddToBlock = { [weak self] block in self?.onAddToBlock?(id, block) }
        row.places = { [weak self] in self?.places($0) ?? [] }
        row.keepsDates = { [weak self] in self?.keepsDates(origin) ?? true }
        row.onEscape = { [weak self] in
            guard let self else { return false }
            if detail != nil { closeDetail(); return true }
            if filling != nil { onCancelFilling(); return true }
            if showsFree { showsFree = false; return true }
            if onReturnFromResult() { return true }
            onFocusTask(nil); return false
        }
        document.addSubview(row)
        return row
    }

    public func toggleParked() { parkedOpen.toggle(); render() }
    private func toggleFold() { if showsFree { backlogOpen.toggle(); render() } else { toggleParked() } }

    // MARK: Layout

    /// The rows' fill reaches this near the column's sides; their text starts where the heading does.
    static let inset: CGFloat = 4
    static let headingFont = NSFont.systemFont(ofSize: 40, weight: .bold), headingLine: CGFloat = 44
    static let questionFont = NSFont.systemFont(ofSize: 24, weight: .bold), questionLine: CGFloat = 31
    static let footHeight: CGFloat = 44, composeFootExtra: CGFloat = 40, sectionGap: CGFloat = 14, sectionTitle: CGFloat = 22, rowGap: CGFloat = 6
    private var switchHeight: CGFloat { freeSwitch.isHidden ? 0 : TaskSwitch.height + 2 }
    private var totalFootHeight: CGFloat { composing != nil ? Self.footHeight + Self.composeFootExtra : Self.footHeight + switchHeight }
    private(set) var headerHeight: CGFloat = 0

    private func hour(of date: Date) -> Double { DayColor.hour(of: date, calendar: calendar) }
    /// «¿Qué haces a las 13:00?» in one line, or in two when the column is narrow.
    private var question: (text: String, hour: String, twoLines: Bool)? {
        guard let filling else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: filling)
        let hour = String(format: "%d:%02d?", parts.hour!, parts.minute!), text = parts.hour == 1 ? "¿Qué haces a la" : "¿Qué haces a las"
        return (text, hour, style.width(text + " " + hour, Self.questionFont) > bounds.width - 2 * (Self.inset + TaskRowView.leading))
    }

    public override func layout() { super.layout(); layoutFrames() }
    private func layoutFrames() {
        let x = Self.inset + TaskRowView.leading, trailingX = bounds.width - Self.inset - TaskRowView.trailing
        if let question {
            let questionBottom = 8 + Self.questionLine * (question.twoLines ? 2 : 1)
            let durationY = questionBottom + 4
            let visiblePills = composeDurationPills.filter { !$0.isHidden }
            let pillsY = durationY + 20 + 6
            headerHeight = visiblePills.isEmpty ? durationY + 20 + 12 : pillsY + 24 + 12
            var px = x
            for pill in visiblePills {
                let w = max(36, pill.fittingWidth)
                pill.frame = NSRect(x: px, y: pillsY, width: w, height: 24)
                px += w + 4
            }
        } else {
            headerHeight = heading.map { _ in Self.headingLine * (subheading == nil ? 1 : 2) + 26 } ?? 8
        }
        let above = bounds.height - totalFootHeight, foot = above + switchHeight, width = bounds.width - 2 * Self.inset
        freeSwitch.frame = NSRect(x: Self.inset, y: above + 1, width: width, height: TaskSwitch.height)
        let filter = filterButton.isHidden ? 0 : min(width * 0.6, filterButton.fittingWidth)
        filterButton.frame = NSRect(x: Self.inset + width - filter, y: foot + 2, width: filter, height: Self.footHeight - 4)
        newTask.frame = NSRect(x: Self.inset + TaskRowView.leading - 10, y: foot + 2, width: min(newTask.fittingWidth, width - filter - 4), height: Self.footHeight - 4)
        speak.frame = NSRect(x: newTask.frame.maxX + 6, y: newTask.frame.midY - TaskMic.side / 2, width: TaskMic.side, height: TaskMic.side)
        if composing != nil {
            let barY = foot + Self.footHeight + 6, barH: CGFloat = 28
            let cancelW = max(68, composeCancel.fittingWidth)
            let commitW = max(72, composeCommit.fittingWidth)
            composeCancel.frame = NSRect(x: x - 6, y: barY, width: cancelW, height: barH)
            composeCommit.frame = NSRect(x: max(composeCancel.frame.maxX + 8, trailingX - commitW), y: barY, width: commitW, height: barH)
        }
        headingView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: headerHeight); headingView.needsDisplay = true
        scroll.frame = NSRect(x: 0, y: headerHeight, width: bounds.width, height: max(0, above - 4 - headerHeight))
        edge.frame = NSRect(x: 0, y: headerHeight, width: bounds.width, height: TaskScrollEdge.height)
        footEdge.frame = NSRect(x: 0, y: scroll.frame.maxY - TaskScrollEdge.height, width: bounds.width, height: TaskScrollEdge.height)
        layoutRows()
        updateEdges()
    }

    func layoutRows() {
        layoutPasses += 1
        document.over = nil
        if boardShown { layoutBoard(); return }
        document.zones = []
        let width = scroll.contentSize.width > 0 ? scroll.contentSize.width : bounds.width, inner = min(480, width - 2 * Self.inset), titleX = Self.inset + TaskRowView.leading
        var y: CGFloat = 0, titles: [TaskDocumentView.Title] = []
        func open(_ title: String?, _ color: NSColor? = nil, folds: Bool = false) {
            if y > 0 { y += Self.sectionGap }
            if let title { titles.append(.init(text: title, x: titleX, y: y, width: inner - TaskRowView.leading, color: color, folds: folds)); y += Self.sectionTitle }
        }
        document.said = nil
        parkedToggle.isHidden = !listing.sections.contains { [.parked, .backlog].contains($0.kind) && $0.title != nil }  // Once: hidden and back, it would lose the keyboard.
        for section in listing.sections {
            if section.kind == .offer { document.said = (section.title ?? "", section.detail ?? "", y); y += 54 } else { open(section.title, color(of: section), folds: [.parked, .backlog].contains(section.kind)) }
            if let plan = section.plan { titles.append(day(of: plan, right: Self.inset + inner - TaskRowView.leading, y: y - Self.sectionTitle)) }
            if [.parked, .backlog].contains(section.kind), let title = section.title {
                parkedToggle.frame = NSRect(x: Self.inset + 4, y: y - Self.sectionTitle - 4, width: inner - 8, height: Self.sectionTitle + 4)
                parkedToggle.setAccessibilityLabel(title.dropLast(2) + ((showsFree ? backlogOpen : parkedOpen) ? ", desplegado" : ", plegado"))
            }
            for (index, item) in section.items.enumerated() {
                guard let row = rows[item.id] else { continue }
                if index > 0 { y += Self.rowGap }
                row.frame.size.width = inner
                row.frame = NSRect(x: Self.inset, y: y, width: inner, height: row.preferredHeight); y = row.frame.maxY
            }
        }
        // An empty list says what to do next.
        document.empty = listing.sections.isEmpty ? (composing != nil ? "No hay tareas abiertas. Puedes poner el bloque y añadirlas luego." : emptyHint ?? list.nothing()) : nil
        document.emptyDetail = emptyHint == nil && list.missing == .nothing ? captureHint : nil
        emptyAction.isHidden = emptyHint == nil || onConnect == nil
        if document.empty != nil {
            y = 24 + 18 + 22
            if !emptyAction.isHidden {
                let button = emptyAction.fittingWidth
                emptyAction.frame = NSRect(x: ((width - button) / 2).rounded(), y: 24 + 18 + 12, width: button, height: 26); y = emptyAction.frame.maxY
            }
        }
        if !memoRows.isEmpty {
            open("Que no se te olvide")
            for row in memoRows { row.isHidden = false; row.frame = NSRect(x: Self.inset, y: y, width: inner, height: TaskMemoRow.height); y += TaskMemoRow.height }
        }
        document.sections = titles
        document.frame = NSRect(x: 0, y: 0, width: width, height: max(y + 16, scroll.contentSize.height - scroll.contentInsets.bottom))
        document.layoutTitles()
        updateEdges()
    }

    private func color(of section: TaskSection) -> NSColor? { section.kind == .parked ? style.later : section.kind == .later ? section.plan == nil ? nil : style.foreground : section.bucket.map(style.bucket) }
    /// When it is, at the other end of its name.
    private func day(of plan: TaskPlan, right: CGFloat, y: CGFloat) -> TaskDocumentView.Title {
        let width = ceil((plan.when as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width) + 8
        return .init(text: plan.when, x: right - width, y: y, width: width, color: nil, hint: true)
    }

    static let laneGap: CGFloat = 28, laneTitle: CGFloat = 38, laneMost: CGFloat = 440
    /// Three columns under one scroll: «Siguiente», «En curso» and «Más tarde» with its three groups.
    private func layoutBoard() {
        let width = scroll.contentSize.width > 0 ? scroll.contentSize.width : bounds.width
        let lane = min(Self.laneMost, ((width - 2 * Self.inset - 2 * Self.laneGap) / 3).rounded(.down))
        var bottoms: [CGFloat] = [0, 0, 0], titles: [TaskDocumentView.Title] = [], zones: [TaskDocumentView.Zone] = []
        document.said = nil; document.empty = nil; document.emptyDetail = nil
        parkedToggle.isHidden = true; emptyAction.isHidden = true
        for memo in memoRows { memo.isHidden = true }
        for section in listing.sections {
            let column = section.kind == .running ? 1 : [.parked, .later].contains(section.kind) ? 2 : 0
            let x = Self.inset + CGFloat(column) * (lane + Self.laneGap), top = bottoms[column]
            var y = top
            func title(_ text: String, _ size: CGFloat, _ height: CGFloat, _ color: NSColor?, hint: Bool = false) {
                titles.append(.init(text: text, x: x + TaskRowView.leading, y: y, width: lane - 2 * TaskRowView.leading, color: color, size: size, hint: hint)); y += height
            }
            switch section.kind {
            case .offer: document.said = (section.title ?? "", section.detail ?? "", y); y += 54
            case .later:
                y += 4
                if let plan = section.plan { titles.append(day(of: plan, right: x + lane - TaskRowView.leading, y: y)) }
                title(section.title ?? "", 13, 24, color(of: section))
            default: title(section.title ?? "", 22, Self.laneTitle, color(of: section))
            }
            for item in section.items {
                guard let row = rows[item.id] else { continue }
                row.frame.size.width = lane
                row.frame = NSRect(x: x, y: y, width: lane, height: row.preferredHeight); y = row.frame.maxY + 2
            }
            if section.items.isEmpty, let bucket = section.bucket, let hint = Self.hints[bucket], list.missing == .nothing { title(hint, 13, 26, nil, hint: true) }
            bottoms[column] = y + (section.kind == .later ? 14 : 0)
            if section.bucket != nil || section.plan != nil { zones.append(.init(bucket: section.bucket ?? .dated, plan: section.plan?.id, rect: NSRect(x: x, y: max(0, top - 2), width: lane, height: y - top + 6))) }
        }
        if let nothing = list.missing == .nothing ? nil : list.nothing() { titles.append(.init(text: nothing, x: Self.inset + TaskRowView.leading, y: bottoms[0], width: lane, color: nil, hint: true)); bottoms[0] += 26 }
        let height = max(bottoms.max()! + 16, scroll.contentSize.height - scroll.contentInsets.bottom)
        // The last place of each column goes down to the foot: there is no need to aim.
        for (index, zone) in zones.enumerated() where zone.bucket != .dated { zones[index].rect.size.height = height - zone.rect.minY }
        document.sections = titles; document.zones = zones
        document.frame = NSRect(x: 0, y: 0, width: width, height: height)
        document.layoutTitles()
        updateEdges()
    }
    public static func name(_ bucket: TaskBucket) -> String { TaskListing.titles[bucket] ?? "" }
    static let hints: [TaskBucket: String] = [.next: "Nada a la espera de hacerse.", .doing: "Arrastra aquí lo que empieces.",
                                              .dated: "Nada con fecha.", .someday: "Ideas sin fecha."]

    // MARK: Dropping on the board

    private func place(_ info: NSDraggingInfo) -> (id: String, zone: TaskDocumentView.Zone)? {
        guard boardShown, let id = info.draggingPasteboard.string(forType: TasksUI.dragType), let now = listing.buckets[id] else { return nil }
        let point = document.convert(info.draggingLocation, from: nil)
        guard scroll.frame.contains(convert(info.draggingLocation, from: nil)), let zone = document.zones.first(where: { $0.rect.contains(point) }) else { return nil }
        if let plan = zone.plan { return context.plan(of: id)?.id == plan ? nil : (id, zone) }
        // What waits is read among those without a day.
        return zone.bucket != (now == .waiting ? .someday : now) || zone.bucket == .dated || context.plan(of: id) != nil ? (id, zone) : nil
    }
    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    public override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let zone = place(sender)?.zone
        document.over = zone
        return zone == nil ? [] : .generic
    }
    public override func draggingExited(_ sender: NSDraggingInfo?) { document.over = nil }
    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        document.over = nil
        guard let (id, zone) = place(sender) else { return false }
        if let plan = zone.plan { onAddToBlock?(id, plan); return true }
        let bucket = zone.bucket
        drop(id, on: bucket, at: convert(sender.draggingLocation, from: nil))
        return true
    }
    /// «Con fecha» asks which day; closing the question leaves the task where it was.
    func drop(_ id: String, on bucket: TaskBucket, at point: NSPoint) {
        guard bucket == .dated, let item = items.first(where: { $0.id == id }) else { onPlace(id, bucket, nil); return }
        let menu = TaskDateMenu.menu(dayItems(item, at: point))
        // After the drag has ended: the menu keeps the mouse for itself.
        DispatchQueue.main.async { [weak self] in if let self { menu.popUp(positioning: nil, at: point, in: self) } }
    }
    /// The days ahead: today's is «Siguiente».
    func dayItems(_ item: TaskItem, at point: NSPoint) -> [NSMenuItem] {
        let id = item.id
        return TaskDateMenu.items(item, due: item.due, refusal: TaskDateMenu.refusal(item, keepsDates: keepsDates(item.origin)), today: today, calendar: calendar,
                                  choose: { [weak self] in self?.onPlace(id, .dated, $0) },
                                  other: { [weak self] in
                                      guard let self else { return }
                                      TaskDayPicker.show(from: self, rect: NSRect(x: point.x, y: point.y, width: 1, height: 1), date: item.due?.date, today: today, calendar: calendar) { [weak self] in self?.onPlace(id, .dated, $0) }
                                  }).filter { !["Hoy", "Quitar fecha"].contains($0.title) }
    }
    private func moveLane(from row: TaskRowView, by step: Int) {
        guard boardShown else { return }
        let x = row.frame.minX, all = orderedRows
        let lanes = Array(Set(all.map(\.frame.minX))).sorted()
        guard let at = lanes.firstIndex(of: x), lanes.indices.contains(at + step),
              let next = all.filter({ $0.frame.minX == lanes[at + step] }).min(by: { abs($0.frame.midY - row.frame.midY) < abs($1.frame.midY - row.frame.midY) }) else { return }
        window?.makeFirstResponder(next); next.scrollToVisible(next.bounds)
    }

    // The ground is the layer's colour: no picture the size of the column is kept for it.
    public override var wantsUpdateLayer: Bool { true }
    public override func updateLayer() { layer?.backgroundColor = Theme.cgColor(surface ?? style.background, for: effectiveAppearance) }
    private func drawHeading() {
        let x = Self.inset + TaskRowView.leading, width = bounds.width - x - Self.inset
        if let question, let comp = composing {
            let hourTop = 8 + (question.twoLines ? Self.questionLine : 0), hourX = question.twoLines ? x : x + style.width(question.text + " ", Self.questionFont)
            style.line(question.text, x: x, top: 8, width: width, height: Self.questionLine, font: Self.questionFont, color: style.foreground)
            style.line(question.hour, x: hourX, top: hourTop, width: width, height: Self.questionLine, font: Self.questionFont, color: style.hour(hour(of: comp.start)))
            let endParts = calendar.dateComponents([.hour, .minute], from: comp.end)
            let endText = String(format: "%d:%02d", endParts.hour ?? 0, endParts.minute ?? 0)
            let onPreset = Self.durationPresets.contains { $0.minutes == comp.minutes && $0.minutes <= comp.maxMinutes }
            let until = (endParts.hour == 1 ? "Hasta la " : "Hasta las ") + endText + (onPreset ? "" : " · " + Self.composeDurationText(comp.minutes))
            let durationY = 8 + Self.questionLine * (question.twoLines ? 2 : 1) + 4
            style.line(until, x: x, top: durationY, width: width, height: 20, font: style.font(13), color: style.muted)
        } else if showsFree {
            style.line("Sin asignar", x: x, top: 0, width: width, height: Self.headingLine, font: Self.headingFont, color: style.foreground)
            if subheading != nil { style.line("Notion", x: x, top: Self.headingLine, width: width, height: Self.headingLine, font: Self.headingFont, color: style.muted) }
        } else if let heading {
            style.line(heading, x: x, top: 0, width: width, height: Self.headingLine, font: Self.headingFont, color: style.foreground)
            if let subheading { style.line(subheading, x: x, top: Self.headingLine, width: width, height: Self.headingLine, font: Self.headingFont, color: style.muted) }
        }
    }

    // MARK: Locating and focus

    public var position: CGFloat {
        get { scroll.contentView.bounds.minY }
        set {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, min(newValue, document.bounds.height + scroll.contentInsets.bottom - scroll.contentSize.height))))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }
    /// What a notice covers, from the foot of the column up: if it falls on the row with the keyboard the list steps aside, and the last ones
    /// can be scrolled out from under it. Otherwise nothing moves.
    public var covered: CGFloat = 0 {
        didSet {
            guard covered != oldValue else { return }
            let seen = scroll.contentView.bounds, foot = max(0, covered - totalFootHeight - 4)
            scroll.contentInsets.bottom = foot; layoutRows(); position = seen.minY
            guard foot > 0, let first = window?.firstResponder as? NSView, let row = document.subviews.first(where: { first.isDescendant(of: $0) }),
                  row.frame.minY < seen.maxY, row.frame.maxY > seen.maxY - foot else { return }
            row.scrollToVisible(row.bounds)
        }
    }
    /// Scrolls to a task and marks it, even a subtask or one hidden by the filter.
    @discardableResult public func reveal(_ id: String) -> Bool {
        guard items.contains(where: { $0.id == id }) else { return false }
        let replacing = resultID != nil && resultID != id
        resultID = id
        if replacing || rows[id] == nil { render() }
        return focusRow(id)
    }
    @discardableResult public func focusRow(_ id: String) -> Bool {
        guard let row = rows[id] else { return false }
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(row)
        row.scrollToVisible(row.bounds)
        onFocusTask(id)
        return true
    }
    public func clearResult() {
        if resultID != nil { resultID = nil; render() }
        onFocusTask(nil)
    }
    /// The row under the pointer, as the pointer shows it (offscreen renders).
    public func showHover(_ id: String?) { for (key, row) in rows { row.hovered = key == id } }
    var orderedRows: [TaskRowView] { orderedIDs.compactMap { rows[$0] } }
    /// Where ⇥ stops in the column, from top to bottom: the list once (the last task that had the keyboard, or
    /// the first; ↑ ↓ go through the rest) and what follows it.
    public var keyStops: [NSView] {
        let list: [NSView] = [lastFocus.flatMap { rows[$0] } ?? orderedRows.first].compactMap { $0 } + memoRows.filter { !$0.isHidden }
        let after: [NSView] = [parkedToggle, emptyAction, freeSwitch, newTask, speak, filterButton]
        let base = list + after.filter { !$0.isHidden }
        guard composing != nil else { return base }
        return base + ([composeCancel, composeCommit] + composeDurationPills).filter { !$0.isHidden && $0.isEnabled }
    }
    /// The stop `view` belongs to: any task and its buttons stand for the list. A row being edited has its own round.
    public func keyStop(of view: NSView) -> NSView? {
        guard let row = sequence(first: view, next: \.superview).lazy.compactMap({ $0 as? TaskRowView }).first else { return keyStops.first { view.isDescendant(of: $0) } }
        return row.editor == nil ? keyStops.first { $0 is TaskRowView } : nil
    }
    private func moveFocus(from row: TaskRowView, by step: Int) {
        let ordered = orderedRows
        guard let index = ordered.firstIndex(where: { $0 === row }), ordered.indices.contains(index + step) else { return }
        window?.makeFirstResponder(ordered[index + step])
        ordered[index + step].scrollToVisible(ordered[index + step].bounds)
    }
    /// «Tarea» in the menu bar: the actions of the row with the focus, with their keys, and making a new one.
    public func taskMenu() -> NSMenu {
        let row = window?.firstResponder as? TaskRowView, menu = row.flatMap { $0.menu(bar: true) } ?? NSMenu()
        menu.autoenablesItems = false
        if let row, !menu.items.isEmpty {
            let done = row.item.completed
            // As it was when the menu opened: completed meanwhile somewhere else, it is not opened again.
            if filling == nil { menu.insertItem(TaskMenuAction(title: done ? "Marcar como pendiente" : "Completar", keyEquivalent: " ") { [weak row] in if row?.item.completed == done { row?.toggleComplete() } }, at: 0) }
        } else {
            menu.removeAllItems()
            let hint = NSMenuItem(title: "Elige una tarea para ver qué puedes hacer", action: nil, keyEquivalent: ""); hint.isEnabled = false; menu.addItem(hint)
        }
        if !newTask.isHidden {
            menu.insertItem(TaskMenuAction(title: "Nueva tarea", keyEquivalent: "n") { [weak self] in self?.onNewTask() }, at: 0)
            menu.insertItem(.separator(), at: 1)
        }
        for item in menu.items where item.keyEquivalent.count == 1 && item.keyEquivalentModifierMask == .command { item.keyEquivalentModifierMask = [] }
        return menu
    }
    /// N opens the capture from anywhere in the column (a focused row passes the key up) or in the window; Esc leaves the gap.
    public func takesKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty, event.charactersIgnoringModifiers?.lowercased() == "n", !newTask.isHidden else { return false }
        onNewTask(); return true
    }
    public override func keyDown(with event: NSEvent) { if !takesKey(event) { super.keyDown(with: event) } }
    public override func cancelOperation(_ sender: Any?) { if filling != nil { onCancelFilling() } else if showsFree { showsFree = false } else { super.cancelOperation(sender) } }

    public override func accessibilityChildren() -> [Any]? {
        let title = question.map { $0.text + " " + $0.hour } ?? (showsFree ? ["Sin asignar", "Notion"] : [heading, subheading]).compactMap { $0 }.joined(separator: " ")
        let text = title.isEmpty ? [] : [NSAccessibilityElement.element(withRole: .staticText, frame: NSRect(x: 0, y: 0, width: bounds.width, height: headerHeight), label: title, parent: self)]
        let controls: [NSView] = composeDurationPills + [scroll, freeSwitch, newTask, speak, filterButton, composeCancel, composeCommit]
        return text + controls.filter { !$0.isHidden }
    }

    // MARK: Scrolling

    /// How long after the last scroll event the rows show their hover again.
    static var hoverSettle: TimeInterval = 0.15
    /// Each scroll step: hover waits until the list stops; the fades follow the offset.
    private func scrolled() {
        let offset = scroll.contentView.bounds.origin.y
        guard offset != lastOffset else { return }
        lastOffset = offset
        updateEdges()
        if !scrolling { scrolling = true; for row in rows.values { row.hoverSuspended = true } }
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            settle = nil; scrolling = false
            for row in rows.values { row.settleHover(); row.hoverSuspended = false }
        }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hoverSettle, execute: work)
    }
    private func updateEdges() {
        let clip = scroll.contentView.bounds
        for view in [edge, footEdge] { view.color = surface ?? style.background }
        edge.strength = min(1, max(0, clip.minY / 16)); footEdge.strength = min(1, max(0, (document.frame.height - 16 - clip.maxY) / 16))
    }
}

extension TaskColumnView {
    // MARK: Project filter

    /// «Todo» and the projects with their open tasks. A click keeps only that one; with ⌘ it is added or removed.
    func filterMenu(adding: @escaping () -> Bool = { NSApp.currentEvent?.modifierFlags.contains(.command) == true }) -> NSMenu {
        let menu = NSMenu(title: "Filtrar por proyecto"); menu.autoenablesItems = false
        let counts = Dictionary(grouping: (showsFree ? free : items).filter { !$0.completed && $0.parentID == nil }.compactMap { projects.of[$0.id] }, by: { $0 }).mapValues(\.count)
        func add(_ title: String, on: Bool = false, _ run: @escaping () -> Void) -> NSMenuItem {
            let item = TaskMenuAction(title: title, keyEquivalent: "", run: run)
            item.state = on ? .on : .off; menu.addItem(item)
            return item
        }
        _ = add("Todo", on: projects.filter.isEmpty) { [weak self] in self?.chooseFilter([]) }
        for project in projects.list {
            let item = add(project.name, on: projects.filter.contains(project.name)) { [weak self] in
                guard let self else { return }
                chooseFilter(TaskProjects.toggled(projects.filter, project.name, adding: adding()))
            }
            item.image = project.logo.map { logo in NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in TaskProject(name: project.name, logo: logo).draw(in: NSRect(x: 0, y: 0, width: 16, height: 16), radius: 4); return true } }
            if let count = counts[project.name] { item.badge = NSMenuItemBadge(count: count) }
        }
        menu.addItem(.separator())
        _ = add("Editar proyectos en Ajustes…") { [weak self] in self?.onEditProjects() }
        return menu
    }
    private func openFilter() { filterMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: filterButton) }
    func chooseFilter(_ filter: Set<String>) {
        guard filter != projects.filter else { return }
        projects.filter = filter; onFilterProjects(filter)
    }
}
