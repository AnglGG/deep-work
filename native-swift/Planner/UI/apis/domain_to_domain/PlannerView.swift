import AppKit

/// Placement and user-facing action supplied by the same policy that handles the drop.
public struct PlannerDropPreview: Equatable {
    public var start: Date, end: Date, action: String
    public init(start: Date, end: Date, action: String) {
        self.start = start; self.end = end; self.action = action
    }
}

/// A block being composed on the calendar alongside the task column: live title field, stretchable bottom edge,
/// and the chosen tasks drawn inside the draft outline.
public struct PlannerComposition: Equatable {
    public var start: Date
    public var end: Date
    public var limit: Date
    public var title: String
    public var placeholder: String
    public var tasks: [String]
    public var starts: Bool

    public init(start: Date, end: Date, limit: Date, title: String = "", placeholder: String = "Bloque de trabajo", tasks: [String] = [], starts: Bool = false) {
        self.start = start; self.end = end; self.limit = limit; self.title = title; self.placeholder = placeholder; self.tasks = tasks; self.starts = starts
    }
}

/// The calendar of the organizer window: Día / 3 días / Semana. Inputs are plain values (`update`); every user intent
/// leaves through a callback. It never writes anywhere by itself. The hours are `PlannerGrid`; the card and
/// picker over them, `PlannerViewCard`.
public final class PlannerView: NSView {
    // MARK: what Ángel asks for

    /// New mode or first day; the caller supplies that range's items.
    public var onRangeChange: (PlannerMode, Date) -> Void = { _, _ in }
    /// The block's session: ▶ (or «Empezar ahora»), Terminar, ↻ «Reanudar bloque», Pausar/Seguir and +15 min.
    public var onStart: (String) -> Void = { _ in }, onFinish: (String) -> Void = { _ in }, onResume: (String) -> Void = { _ in }
    public var onCorrectTime: (String, PlannerStretch, Date, Date?) -> Void = { _, _, _, _ in }
    public var onDescribePause: (String, Date, String?, String, Bool) -> Void = { _, _, _, _, _ in }
    public var onPause: (String) -> Void = { _ in }, onExtend: (String) -> Void = { _ in }
    /// «Lo hice» on a block whose time passed unmeasured, and «Reajustar» on one a meeting landed on.
    public var onDidIt: (String) -> Void = { _ in }, onReadjust: (String) -> Void = { _ in }
    /// «Mover a 17:00» on a past block nobody did: its id and the hour it said.
    public var onMoveLater: (String, Date) -> Void = { _, _ in }
    /// A task's circle on its block: block id, task id and whether it was done.
    public var onToggleBlockTask: (String, String, Bool) -> Void = { _, _, _ in }
    /// The first step of a drag that moves, resizes or creates on the grid: the caller folds its own notice.
    public var onGestureBegan: () -> Void = {}
    /// An own item moved or resized alone (id, new start and end), or pushing the ones after it.
    public var onChangeBlock: (String, Date, Date) -> Void = { _, _, _ in }, onRearrange: (PlannerRearrangement) -> Void = { _ in }
    public var onRetryMove: (String) -> Void = { _ in }
    /// Free time pressed («1 h libre»), and esc while a slot waits for its task (`picking`).
    public var onGap: (DateInterval) -> Void = { _ in }, onPickCancel: () -> Void = {}, onComposeInterrupt: (() -> Void)?
    /// Free time pressed at a specific clicked instant (used by block composition to start at the clicked half-hour).
    public var onGapAt: ((DateInterval, Date) -> Void)?
    /// Double-click or drag on free time in day mode: opens multi-task composition instead of a single-title draft.
    public var onComposeSpan: ((Date, Date) -> Void)?
    public var onComposeTitle: (String) -> Void = { _ in }
    public var onComposeResize: (Date) -> Void = { _ in }
    public var onComposeStep: (Int, Bool) -> Void = { _, _ in }
    public var onComposeCommit: () -> Void = {}
    public var onComposeMore: () -> Void = {}
    /// A task dragged from the column directly onto the composing draft.
    public var onDropTaskInCompose: ((String) -> Void)?
    /// A new block titled in place (BloqueGestos 3): start, end, title and whether ⌘↵ asked for the full editor.
    public var onCreateBlock: (Date, Date, String, Bool) -> Void = { _, _, _, _ in }
    /// `c` pressed with focus on the calendar: caller opens quick inline draft on the next free slot.
    public var onQuickCreate: () -> Void = {}
    /// Past work noted on a free slot: start, end and what was done.
    public var onLog: (Date, Date, String) -> Void = { _, _, _ in }
    /// What BloquePopover shows for an item; nil: the click only selects it. Asked again on every `update`: the open card
    /// follows it in place, and closes when it answers nil or the block leaves the visible items.
    public var detail: (String) -> PlannerBlockDetail? = { _ in nil }
    public var taskTransfer: (String) -> (title: String, run: () -> Void)? {
        get { grid.taskTransfer }
        set { grid.taskTransfer = newValue }
    }
    /// Editar (⌘E), Duplicar (⌘D), Copiar (⌘C), Eliminar (⌫) on a block, by its id.
    public var onEdit: (String) -> Void = { _ in }, onDuplicate: (String) -> Void = { _ in }
    public var onCopy: (String) -> Void = { _ in }, onDelete: (String) -> Void = { _ in }
    /// ⌘V at a time (the slot under the pointer); `canPaste` says whether something was copied.
    public var onPaste: (Date) -> Void = { _ in }, canPaste: () -> Bool = { false }
    /// «Color ▸»: item id and Google colour id («» = the calendar's).
    public var onColor: (String, String) -> Void = { _, _ in }
    /// ⌥ + drag: a copy at the new start and end; the original stays.
    public var onCopyMove: (String, Date, Date) -> Void = { _, _, _ in }
    /// «Unirse con Google Meet» (its link) and «Abrir ↗» on the linked task (task id).
    public var onJoinMeet: (String) -> Void = { _ in }, onOpenTask: (String) -> Void = { _ in }
    /// Where a task dragged from the column would land, and the drop: on free time or on an own block (task id, block id).
    public var previewDrop: ((String, Date, String?) -> PlannerDropPreview?)? {
        get { grid.previewDrop }
        set { grid.previewDrop = newValue }
    }
    public var onDropTask: (String, Date) -> Void = { _, _ in }, onDropTaskInBlock: (String, String) -> Void = { _, _ in }
    /// A task typed into an own block (double click or drag inside it): block id, title and its minutes.
    public var onCreateTaskInBlock: (String, String, Int) -> Void = { _, _, _ in }
    /// «Tareas del bloque» on the card: the outcome chosen, «Sacar del bloque», «Abrir tarea» and «Cambiar a esta tarea»,
    /// each with block id and task id; the caller answers with `showDetail(blockID)`, which updates the card in place.
    public var onBlockTaskOutcome: (String, String, PlannerBlockTask.Outcome) -> Void = { _, _, _ in }
    public var onBlockTaskRemove: (String, String) -> Void = { _, _ in }, onBlockTaskOpen: (String, String) -> Void = { _, _ in }
    public var onBlockTaskSwitch: (String, String) -> Void = { _, _ in }
    /// «+ Añadir tarea» on a block's «Tareas del bloque» (its id): the caller answers with `showTaskPicker`.
    public var onAddTasks: (String) -> Void = { _ in }
    /// The big button of an empty range («+ Crear un bloque»); nil hides it.
    public var onFirstBlock: () -> Void = {}
    public var emptyAction: String? {
        didSet {
            guard oldValue != emptyAction else { return }
            firstBlock.title = emptyAction ?? ""; firstBlock.setAccessibilityLabel(emptyAction)
            needsLayout = true
        }
    }
    /// Free time can be planned: it says how long it is under the pointer, and asks for a task when pressed.
    public var offersGaps: Bool { get { grid.offersGaps } set { grid.offersGaps = newValue } }
    /// «¿Qué haces a las 13:00?»: the slot lit while a task is chosen for it.
    public var picking: DateInterval? { get { grid.picking } set { grid.picking = newValue } }
    /// Live multi-task block draft being composed on the calendar.
    public var composing: PlannerComposition? { get { grid.composing } set { grid.composing = newValue } }
    /// Focuses the title field inside the composing draft on the grid.
    public func focusComposeTitle() { grid.focusComposeTitle() }
    /// The composing title field, for Tab order when composing.
    public var composeTitleField: NSView? { grid.composing != nil && !grid.draftField.isHidden ? grid.draftField : nil }

    // MARK: its parts

    public private(set) var state: PlannerState
    let palette = PlannerPalette()
    let header = PlannerDayHeader()
    /// Deadline flags pinned under the day titles, in their own row above the grid.
    let deadlines = PlannerDeadlineFlags()
    /// All-day Google events/blocks pinned above the grid (height = 0 when empty).
    let allDayStrip = PlannerAllDayStrip()
    let scroll = SystemScrollView()
    let grid: PlannerGrid
    lazy var firstBlock = SystemButton { [weak self] in self?.onFirstBlock() }
    public override var isFlipped: Bool { true }

    public init(state: PlannerState) {
        self.state = state
        grid = PlannerGrid(state: state)
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: 640))
        for view in [header, scroll, deadlines, allDayStrip, firstBlock] as [NSView] { addSubview(view) }
        scroll.documentView = grid; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false; scroll.automaticallyAdjustsContentInsets = false
        scroll.onRoom = { [weak self] in self?.needsLayout = true }
        connect()
        setAccessibilityRole(.group); setAccessibilityLabel("Calendario")
        apply(state, scrollToNow: true)
    }
    required init?(coder: NSCoder) { fatalError() }
    private func connect() {
        deadlines.onOpen = { [weak self] in self?.onOpenTask($0) }
        allDayStrip.onOpen = { [weak self] in self?.showDetail($0) }
        header.onDay = { [weak self] date in self?.open(day: date) }
        grid.onCorrectTime = { [weak self] in self?.onCorrectTime($0, $1, $2, $3) }
        grid.onStart = { [weak self] in self?.onStart($0) }; grid.onFinish = { [weak self] in self?.onFinish($0) }
        grid.onResume = { [weak self] in self?.onResume($0) }; grid.onPause = { [weak self] in self?.onPause($0) }
        grid.onExtend = { [weak self] in self?.onExtend($0) }; grid.onDidIt = { [weak self] in self?.onDidIt($0) }
        grid.onReadjust = { [weak self] in self?.onReadjust($0) }; grid.onPart = { [weak self] in self?.onToggleBlockTask($0, $1, $2) }
        grid.onJoin = { [weak self] in self?.onJoinMeet($0) }; grid.onMoveLater = { [weak self] in self?.onMoveLater($0, $1) }
        // A new drag folds the caller's notice of the last one.
        grid.onGestureBegan = { [weak self] in self?.onGestureBegan() }
        grid.onQuickCreate = { [weak self] in self?.onQuickCreate() }; grid.onCreateBlock = { [weak self] in self?.onCreateBlock($0, $1, $2, $3) }
        grid.onLog = { [weak self] in self?.onLog($0, $1, $2) }
        grid.onGap = { [weak self] in self?.onGap($0) }
        grid.onGapAt = { [weak self] gap, at in if let fn = self?.onGapAt { fn(gap, at) } else { self?.onGap(gap) } }
        grid.onComposeSpan = { [weak self] start, end in self?.onComposeSpan?(start, end) }
        grid.usesComposeSpan = { [weak self] in self?.onComposeSpan != nil }
        grid.onComposeTitle = { [weak self] in self?.onComposeTitle($0) }
        grid.onComposeResize = { [weak self] in self?.onComposeResize($0) }
        grid.onComposeStep = { [weak self] in self?.onComposeStep($0, $1) }
        grid.onComposeCommit = { [weak self] in self?.onComposeCommit() }
        grid.onComposeMore = { [weak self] in self?.onComposeMore() }
        grid.onComposeCancel = { [weak self] in self?.onPickCancel() }
        grid.onComposeInterrupt = { [weak self] in (self?.onComposeInterrupt ?? self?.onPickCancel)?() }
        grid.onDropTaskInCompose = { [weak self] in self?.onDropTaskInCompose?($0) }
        grid.onOpen = { [weak self] in self?.showDetail($0) }
        grid.onOpenFocused = { [weak self] in self?.showDetail($0, focusing: true) }
        grid.fieldsEditable = { [weak self] id in self?.detail(id)?.editable ?? true }
        grid.detailOpen = { [weak self] in self?.card != nil }
        grid.onEdit = { [weak self] in self?.closeDetail(); self?.onEdit($0) }
        grid.onDuplicate = { [weak self] in self?.closeDetail(); self?.onDuplicate($0) }
        grid.onCopy = { [weak self] in self?.onCopy($0) }; grid.onPaste = { [weak self] in self?.onPaste($0) }
        grid.canPaste = { [weak self] in self?.canPaste() ?? false }
        grid.onDelete = { [weak self] in self?.closeDetail(); self?.onDelete($0) }
        grid.onColor = { [weak self] in self?.onColor($0, $1) }; grid.onCopyMove = { [weak self] in self?.onCopyMove($0, $1, $2) }
        grid.onDeselect = { [weak self] in self?.closeDetail() }
        grid.onDropTask = { [weak self] in self?.onDropTask($0, $1) }; grid.onDropTaskInBlock = { [weak self] in self?.onDropTaskInBlock($0, $1) }
        grid.onCreateTaskInBlock = { [weak self] in self?.onCreateTaskInBlock($0, $1, $2) }
        grid.onChangeBlock = { [weak self] in self?.onChangeBlock($0, $1, $2) }; grid.onRearrange = { [weak self] in self?.onRearrange($0) }
    }

    // MARK: state and range

    /// The hours grew for something short just put there: it stays where it is, or the hour at the top if it is out of sight.
    private func keepStill(_ old: PlannerGeometry, at position: CGFloat, _ viewport: CGFloat) {
        let days = old.days, calendar = state.calendar
        let short = state.items.filter { $0.kind != .session && $0.session == nil && !$0.active && days.contains(calendar.startOfDay(for: $0.start)) && lengths[$0.id] != $0.end.timeIntervalSince($0.start) }.min { $0.end.timeIntervalSince($0.start) < $1.end.timeIntervalSince($1.start) }
        let top = old.hour(y: position + PlannerGeometry.topPadding), at = short.map { DayColor.hour(of: $0.start, calendar: calendar) }
        if let at, case let down = old.y(hour: at) - position, down >= 0, down < viewport { self.position = grid.geometry.y(hour: at) - down } else { scroll(toHour: top) }
        opened = nil; openedHeight = viewport
    }
    private struct Stretch { var range: String, hour: CGFloat, decided: Bool, since: TimeInterval }
    private var stretch: Stretch?
    /// How long each lasted before the last change: what is new or was made shorter is what he is looking at.
    private var lengths: [String: TimeInterval] = [:]
    /// Where the hours opened last, and the height they had: while nobody has scrolled, a new height opens them again.
    private var opened: CGFloat?, openedHeight: CGFloat = 0
    public func update(_ state: PlannerState) { apply(state, scrollToNow: false) }
    /// One second went by: only the running block's countdown draws again.
    public func tick(_ now: Date) { grid.tick(now) }
    /// «Lunes, 21 de diciembre» (Día) or «14 – 20 de diciembre» (3 días, Semana).
    public var rangeTitle: String { PlannerDates.rangeTitle(mode: state.mode, anchor: state.anchor, calendar: state.calendar) }
    /// The same in two voices: «Lunes 21» and «diciembre»; «14 – 20» and «de diciembre».
    public var rangeWords: (ink: String, quiet: String) { PlannerDates.rangeWords(mode: state.mode, anchor: state.anchor, now: state.now, calendar: state.calendar) }
    /// 8:00–24:00 is all in view.
    private var fits: Bool { grid.hourHeight > PlannerGeometry.minimumHourHeight && grid.hourHeight == PlannerGeometry.hourHeight(viewport: scroll.frame.height) }
    /// Back to where the visible day opens (`PlannerGeometry.openingHour`).
    public func scrollToOpening() { scroll(toHour: PlannerGeometry.openingHour(state, fits: fits, tall: grid.hourHeight > PlannerGeometry.hourHeight(viewport: scroll.frame.height))); opened = position }
    /// Shows `hour` at the top of the grid.
    public func scroll(toHour hour: Double) { position = grid.geometry.y(hour: hour) - PlannerGeometry.topPadding }
    /// The ▶ of a block as the pointer shows it (offscreen renders and checks).
    public func showHover(_ id: String?) { grid.hover(id: id) }
    public var selectedID: String? { grid.selectedID }
    public func select(_ id: String?) { grid.select(id) }
    /// «Bloque» in the menu bar: what the right click offers for the chosen block, with its keys, and making a new one.
    public func blockMenu() -> NSMenu {
        let menu = grid.selectedItem.map { grid.contextMenu(for: $0, bar: true) } ?? NSMenu()
        menu.autoenablesItems = false
        if menu.items.isEmpty {
            let hint = NSMenuItem(title: "Elige un bloque para ver qué puedes hacer", action: nil, keyEquivalent: ""); hint.isEnabled = false; menu.addItem(hint)
        }
        menu.insertItem(PlannerMenuItem("Nuevo bloque", key: "c", modifiers: []) { [weak self] in self?.grid.onQuickCreate() }, at: 0)
        menu.insertItem(.separator(), at: 1)
        return menu
    }
    /// How far the hours are scrolled.
    public var position: CGFloat {
        get { scroll.contentView.bounds.minY }
        set {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, min(newValue, grid.frame.height - scroll.contentSize.height))))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    private func apply(_ state: PlannerState, scrollToNow: Bool) {
        // Changing day or range goes back to where a day opens.
        let rangeChanged = state.mode != self.state.mode || state.anchor != self.state.anchor
        lengths = Dictionary(self.state.items.map { ($0.id, $0.end.timeIntervalSince($0.start)) }, uniquingKeysWith: { a, _ in a })
        self.state = state
        grid.update(state)
        markRelated()
        header.state = state
        deadlines.deadlines = state.deadlineFlags
        allDayStrip.items = state.allDay
        needsLayout = true; layoutSubtreeIfNeeded()
        followModel()
        if scrollToNow || rangeChanged { scrollToOpening() }
    }
    /// The calendar's range (⌘1 ⌘2 ⌘3).
    public func select(_ mode: PlannerMode) {
        guard mode != state.mode else { return }
        // Keep looking at the same days: a week opens on the week of the current anchor.
        show(mode, PlannerGeometry.firstDay(mode: mode, anchor: mode == .week ? state.anchor : focusDay, calendar: state.calendar))
    }
    /// A day pressed in 3 días or Semana.
    func open(day: Date) { if state.mode != .day { show(.day, day) } }
    private func show(_ mode: PlannerMode, _ anchor: Date) {
        let hour = grid.geometry.hour(y: position + PlannerGeometry.topPadding)
        var next = state; next.mode = mode; next.anchor = anchor
        apply(next, scrollToNow: false); onRangeChange(mode, anchor)
        layoutSubtreeIfNeeded()
        scroll(toHour: hour)
    }
    /// Day kept when narrowing the range: today if visible, otherwise the first visible day.
    private var focusDay: Date {
        let days = PlannerGeometry.days(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
        let today = state.calendar.startOfDay(for: state.now)
        return days.contains(today) ? today : days[0]
    }
    /// ⌘← ⌘→.
    public func step(_ direction: Int) {
        var next = state
        let first = PlannerGeometry.firstDay(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
        next.anchor = state.calendar.date(byAdding: .day, value: direction * state.mode.days, to: first)!
        apply(next, scrollToNow: false); onRangeChange(next.mode, next.anchor)
    }
    private var keyboard: NSKeyValueObservation?
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        keyboard = window?.observe(\.firstResponder) { [weak self] _, _ in MainActor.assumeIsolated { self?.keyboardMoved() } }
    }

    /// ⌘T. The block with the border gives it to what comes next; an open card keeps its own.
    public func goToToday() {
        let marked = grid.showsFocus || grid.selectedID != nil
        defer {
            if card == nil, taskPicker == nil {
                grid.forgetPlace()
                if marked, window?.firstResponder === grid { grid.arrive() }
            }
        }
        var next = state; next.anchor = PlannerGeometry.firstDay(mode: state.mode, anchor: state.now, calendar: state.calendar)
        apply(next, scrollToNow: true); onRangeChange(next.mode, next.anchor)
    }

    // MARK: layout

    public override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); needsLayout = true }
    public override func layout() {
        super.layout()
        let geometry = PlannerGeometry(state: state, width: 0)
        header.isHidden = state.mode == .day
        var y: CGFloat = 0
        header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: header.isHidden ? 0 : PlannerDayHeader.height); y += header.frame.height
        let hasFlags = state.deadlineFlags.contains { geometry.days.contains($0.day) }
        let flags = hasFlags ? PlannerDeadlineFlags.top * 2 + PlannerDeadlineFlags.height : 0, allDay = allDayStrip.height(for: geometry)
        deadlines.frame = NSRect(x: 0, y: y, width: bounds.width, height: flags); y += flags
        allDayStrip.frame = NSRect(x: 0, y: y, width: bounds.width, height: allDay); y += allDay
        let viewport = max(0, bounds.height - y), untouched = opened.map { abs($0 - position) < 1 } ?? true
        let hour = grid.geometry.hour(y: position + PlannerGeometry.topPadding)
        scroll.frame = NSRect(x: 0, y: y, width: bounds.width, height: viewport)
        let old = grid.geometry, tall = grid.hourHeight, range = "\(state.mode) \(state.anchor.timeIntervalSince1970)", same = stretch?.range == range
        // Decided as a range opens, with its first blocks: a new day is drawn empty for a moment. Then it only grows.
        let there = state.items.lazy.filter { $0.kind != .session && old.dayIndex($0.start) != nil }.prefix(2).count, holds = there > 0, opening = !same || !stretch!.decided
        // Several at once are the day that arrives, however late; one alone, after a moment, is his first block.
        let first = same && opening && holds && untouched && (there > 1 || ProcessInfo.processInfo.systemUptime - stretch!.since < 1.5)
        stretch = Stretch(range: range, hour: max(same ? stretch!.hour : 0, PlannerGeometry.wantedHour(state, opening: opening)), decided: holds || same && stretch!.decided, since: same ? stretch!.since : ProcessInfo.processInfo.systemUptime)
        grid.hourHeight = max(PlannerGeometry.hourHeight(viewport: viewport), stretch!.hour)
        grid.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: grid.geometry.height)
        // A taller or lower window keeps showing the same hours.
        if first, viewport == openedHeight { scrollToOpening() }
        else if same, grid.hourHeight != tall, viewport == openedHeight { keepStill(old, at: position, viewport) }
        else if viewport != openedHeight || grid.hourHeight != tall { openedHeight = viewport; if untouched { scrollToOpening() } else { scroll(toHour: hour) } }
        header.columns = grid.geometry; deadlines.columns = grid.geometry; allDayStrip.columns = grid.geometry
        firstBlock.isHidden = emptyAction == nil || !state.items.isEmpty || !state.allDay.isEmpty || !state.deadlines.isEmpty || !state.deadlineFlags.isEmpty
        if !firstBlock.isHidden {
            let left = grid.geometry.gutter, room = max(0, grid.geometry.right - left), width = min(room, firstBlock.fittingWidth)
            firstBlock.frame = NSRect(x: left + (room - width) / 2, y: scroll.frame.minY + 36, width: width, height: 32)
        }
        if let card, let id = grid.selectedID, let item = grid.itemViews[id] { place(card, beside: item) }
    }
    // A flat colour is the layer's own: no bitmap the size of the planner is kept for it.
    public override var wantsUpdateLayer: Bool { true }
    public override func updateLayer() { layer?.backgroundColor = Theme.cgColor(palette.background, for: effectiveAppearance) }
    public override func draw(_ dirtyRect: NSRect) { palette.background.setFill(); bounds.fill() }

    // MARK: what floats over the calendar (`PlannerViewCard`)

    var card: PlannerBlockCard?
    /// The system's popover the card or the picker is in, on screen (`SystemPopover`).
    var popover: SystemPopover?, closedBy: (id: String, click: Int)?
    var scopeDialog: PlannerScopeDialog?
    /// The window of the last question: just answered, it may still be on its way out.
    weak var lastQuestion: NSWindow?
    /// A question with the window closed: shows it. nil in the checks, whose windows are never on screen.
    public var onUnseen: (() -> Void)?
    var taskPicker: PlannerTaskPicker?
    var taskPickerBlock: String?
    /// A row to focus once a new state brings it into the open card (an add written after the picker closed).
    var pendingRowFocus: (block: String, task: String)?
    /// Task highlighted in the column: its block is tinted with its own colour.
    public var relatedTask: String? { didSet { if relatedTask != oldValue { markRelated() } } }
}
