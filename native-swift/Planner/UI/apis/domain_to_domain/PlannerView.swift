import AppKit

/// Placement and user-facing action supplied by the same policy that handles the drop.
public struct PlannerDropPreview: Equatable {
    public var start: Date, end: Date, action: String
    public init(start: Date, end: Date, action: String) {
        self.start = start; self.end = end; self.action = action
    }
}

/// The calendar of the organizer window: Día / 3 días / Semana, the layers of «Plan = borde, real = relleno»,
/// the risk notice and, in Semana, the docked «Semana · Repaso» panel. Inputs are plain values (`update`);
/// every user intent leaves through a callback. It never writes anywhere by itself.
public final class PlannerView: NSView {
    /// New mode or first day after the selector, ‹ ›, or «Ir a hoy»; the caller supplies that range's items.
    public var onRangeChange: (PlannerMode, Date) -> Void = { _, _ in }
    /// ▶ on a block (its item id).
    public var onStart: (String) -> Void = { _ in }
    /// ■ on the running block, in the same spot as its ▶, or «Terminar bloque» in its menu (its item id).
    public var onFinish: (String) -> Void = { _ in }
    /// The first step of a drag that moves, resizes or creates on the grid: the caller folds its own notice.
    public var onGestureBegan: () -> Void = {}
    /// ↻ «Reanudar bloque» on a finished block (its item id): the caller reopens that block's one session.
    public var onResume: (String) -> Void = { _ in }
    /// The round check of a routine.
    public var onToggleRoutine: (String) -> Void = { _ in }
    /// A new block titled in place (BloqueGestos 3): start, end, title and whether ⌘↵ asked for the full editor.
    public var onCreateBlock: (Date, Date, String, Bool) -> Void = { _, _, _, _ in }
    /// `c` pressed with focus on the calendar: caller opens quick inline draft on the next free slot.
    public var onQuickCreate: () -> Void = {}
    /// What BloquePopover shows for an item; nil: the click only selects it. Asked again on every `update`: the open card
    /// follows it in place, and closes when it answers nil or the block leaves the visible items.
    public var detail: (String) -> PlannerBlockDetail? = { _ in nil }
    /// The pencil, ⌘E or «Editar»: the caller opens BloqueEditor.
    public var onEdit: (String) -> Void = { _ in }
    /// ⌘D or «Duplicar»: a copy right after it.
    public var onDuplicate: (String) -> Void = { _ in }
    /// ⌘C, and ⌘V at a time (the slot under the pointer); `canPaste` says whether something was copied.
    public var onCopy: (String) -> Void = { _ in }
    public var onPaste: (Date) -> Void = { _ in }
    public var canPaste: () -> Bool = { false }
    /// ⌫, the trash or «Eliminar».
    public var onDelete: (String) -> Void = { _ in }
    /// «Color ▸»: item id and Google colour id («» = the calendar's).
    public var onColor: (String, String) -> Void = { _, _ in }
    /// ⌥ + drag: a copy at the new start and end; the original stays.
    public var onCopyMove: (String, Date, Date) -> Void = { _, _, _ in }
    /// «Unirse con Google Meet» (its link) and «Abrir ↗» on the linked task (task id).
    public var onJoinMeet: (String) -> Void = { _ in }
    public var onOpenTask: (String) -> Void = { _ in }
    /// «Permitir aquí» on a distraction of «Lo hecho»: block id and the app's name.
    public var onAllowApp: (String, String) -> Void = { _, _ in }
    /// A task dropped from the tasks column (`PlannerPasteboard.task`): task id and snapped start. The caller asks
    /// its duration with `askDuration`.
    public var previewDrop: ((String, Date, String?) -> PlannerDropPreview?)? {
        get { grid.previewDrop }
        set { grid.previewDrop = newValue }
    }
    public var onDropTask: (String, Date) -> Void = { _, _ in }
    /// A task dropped on an own block: task id and block id (the block holds several tasks at once).
    public var onDropTaskInBlock: (String, String) -> Void = { _, _ in }
    /// A task typed into an own block (double click or drag inside it): block id, title and its minutes of attention.
    public var onCreateTaskInBlock: (String, String, Int) -> Void = { _, _, _ in }
    /// «Tareas del bloque»: block id, task id and the outcome chosen when closing it.
    public var onBlockTaskOutcome: (String, String, PlannerBlockTask.Outcome) -> Void = { _, _, _ in }
    /// «Sacar del bloque» on a task of «Tareas del bloque» or on the block's linked task (own blocks only): block id and
    /// task id. The row's «×», its VoiceOver action or ⌫ on the focused row. The caller takes the task out of the block
    /// (back to the tray, with «Deshacer») and calls `showDetail(blockID)` again: the card updates in place.
    public var onBlockTaskRemove: (String, String) -> Void = { _, _ in }
    /// «Abrir tarea» on a row of «Tareas del bloque» (any block, own or not): block id and task id. The row's context
    /// menu, ⌘O or ⌘↩ on the focused row, and its VoiceOver action. The caller opens the task (its full card, with
    /// project and origin); the block card stays open.
    public var onBlockTaskOpen: (String, String) -> Void = { _, _ in }
    /// «Cambiar a esta tarea» on a row of the running block's card (`PlannerBlockDetail.running`): block id and task id.
    /// A click on the row's title (its box still completes it), S on the focused row, its menu item and its VoiceOver
    /// action; never on a done row or the task already active. The caller makes it the active task and shows the card
    /// again (`showDetail`), which updates in place.
    public var onBlockTaskSwitch: (String, String) -> Void = { _, _ in }
    /// «Repaso del día»: an overdue task's answer, a deadline's estimate (minutes), and «Listo» or ✕.
    public var onOverdue: (String, PlannerOverdueAction) -> Void = { _, _ in }
    public var onDeadlineEstimate: (String, Int) -> Void = { _, _ in }
    public var onReviewSlot: (Date) -> Void = { _ in }
    public var onDayReviewClose: () -> Void = {}
    /// «Repaso» in Día and 3 días while the day review is closed: the caller opens it again.
    public var onDayReviewOpen: () -> Void = {}
    /// Día and 3 días offer «Repaso» (the day review) in the top room.
    public var offersDayReview = false { didSet { needsLayout = true } }
    /// Past time noted from the activity strip or a free slot: start, end, what (the title or the app) and its kind.
    public var onLog: (Date, Date, String, PlannerLog) -> Void = { _, _, _, _ in }
    /// «+ Añadir tarea» on a block's «Tareas del bloque» (its id): the caller answers with `showTaskPicker`.
    public var onAddTasks: (String) -> Void = { _ in }
    /// An own item moved or resized: id, new start and end.
    public var onRetryMove: (String) -> Void = { _ in }
    public var onChangeBlock: (String, Date, Date) -> Void = { _, _, _ in }
    /// «Mostrar la franja de uso en la cuadrícula» in a day's «iPhone · total ▾»: the caller keeps it and renders again.
    public var onShowUsageStrip: (Bool) -> Void = { _ in }

    public private(set) var state: PlannerState
    /// The window bar owns the range controls (mode, ‹ ›, Hoy, title) and the risk notice: the view hides its own.
    public var showsToolbar = true { didSet { needsLayout = true } }
    /// The legend strip under the grid. Off, the menu shows it on demand (Visualización › Mostrar leyenda).
    public var showsLegend = true { didSet { if showsLegend != oldValue { legend.isHidden = !showsLegend || !Self.showsReal(state); needsLayout = true } } }
    /// Room left at the top, without the toolbar, for a title its host lays over the calendar.
    public var topInset: CGFloat = 0 { didSet { if topInset != oldValue { needsLayout = true } } }
    /// Width the planner keeps at the right of that top room (the week's «Repaso»), so the host's controls end before it.
    public var topTrailing: CGFloat { showsReviewToggle ? reviewToggle.fittingWidth + 12 + 8 : 0 }
    var showsReviewToggle: Bool { state.mode == .week ? review != nil : offersDayReview }
    let palette = PlannerPalette()
    let modes = PlannerSegments(PlannerMode.allCases.map(\.title), selected: 0, label: "Vista del calendario")
    lazy var previous = PlannerButton("‹", label: "Anterior") { [weak self] in self?.step(-1) }
    lazy var next = PlannerButton("›", label: "Siguiente") { [weak self] in self?.step(1) }
    lazy var today = PlannerButton("Ir a hoy") { [weak self] in self?.goToToday() }
    public var onFirstBlock: () -> Void = {}
    public var emptyAction: String? {
        didSet {
            guard oldValue != emptyAction else { return }
            firstBlock.title = emptyAction ?? ""; firstBlock.setAccessibilityLabel(emptyAction)
            needsLayout = true
        }
    }
    lazy var firstBlock = PlannerButton("") { [weak self] in self?.onFirstBlock() }
    lazy var reviewToggle = PlannerButton("Repaso", label: "Mostrar u ocultar el repaso") { [weak self] in self?.toggleReview() }
    let rangeLabel = plannerLabel("", size: 13, weight: .semibold)
    let risk = PlannerRiskBanner()
    let header = PlannerDayHeader()
    /// Deadline flags pinned under the day titles, in their own row above the grid.
    let deadlines = PlannerDeadlineFlags()
    /// All-day Google events/blocks pinned above the grid (height = 0 when empty).
    let allDayStrip = PlannerAllDayStrip()
    let scroll = NSScrollView()
    let grid: PlannerGrid
    let legend = PlannerLegend()
    private(set) var review: PlannerReviewPanel?
    private(set) var dayReview: PlannerDayReviewPanel?
    var isDayReviewShown: Bool { state.mode != .week && dayReview != nil }
    /// Presentation only: the review starts docked when the calendar is wide enough for seven readable columns
    /// beside it; «Repaso» opens or closes it.
    private var reviewChoice: Bool?
    public var reviewOpen: Bool { reviewChoice ?? (bounds.width >= Self.compactWidth) }
    static let compactWidth: CGFloat = 720
    public override var isFlipped: Bool { true }

    public init(state: PlannerState) {
        self.state = state
        grid = PlannerGrid(state: state, palette: palette)
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: 640))
        modes.onSelect = { [weak self] index in self?.select(PlannerMode.allCases[index]) }
        for view in [modes, previous, next, today, rangeLabel, reviewToggle, risk, header, scroll, deadlines, allDayStrip, legend, firstBlock] as [NSView] { addSubview(view) }
        scroll.documentView = grid; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false; scroll.automaticallyAdjustsContentInsets = false
        deadlines.onOpen = { [weak self] id in self?.onOpenTask(id) }
        allDayStrip.onOpen = { [weak self] id in self?.showDetail(id) }
        grid.onQuickCreate = { [weak self] in self?.onQuickCreate() }
        grid.onStart = { [weak self] in self?.onStart($0) }; grid.onFinish = { [weak self] in self?.onFinish($0) }
        grid.onResume = { [weak self] in self?.onResume($0) }
        // A new drag folds the toast of the last one (and the caller's own, `onGestureBegan`).
        grid.onGestureBegan = { [weak self] in self?.hideToast(); self?.onGestureBegan() }
        grid.onToggleRoutine = { [weak self] in self?.onToggleRoutine($0) }; grid.onCreateBlock = { [weak self] in self?.onCreateBlock($0, $1, $2, $3) }
        grid.onLog = { [weak self] in self?.onLog($0, $1, $2, $3) }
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
        header.onUsage = { [weak self] index, rect in self?.toggleUsage(index, from: rect) }
        header.onDay = { [weak self] date in
            guard let self, self.state.mode != .day else { return }
            let top = position
            var next = self.state; next.mode = .day; next.anchor = date
            apply(next, scrollToNow: false); onRangeChange(.day, date)
            layoutSubtreeIfNeeded(); position = top
        }
        header.onOutside = { [weak self] in self?.closeUsage() }
        grid.onDropTask = { [weak self] in self?.onDropTask($0, $1) }
        grid.onCreateTaskInBlock = { [weak self] in self?.onCreateTaskInBlock($0, $1, $2) }
        grid.onDropTaskInBlock = { [weak self] in self?.onDropTaskInBlock($0, $1) }; grid.onChangeBlock = { [weak self] in self?.onChangeBlock($0, $1, $2) }
        for button in [previous, next, today, reviewToggle] { button.palette = palette }
        modes.palette = palette; risk.palette = palette; rangeLabel.textColor = palette.foreground
        setAccessibilityRole(.group); setAccessibilityLabel("Calendario")
        apply(state, scrollToNow: true)
    }
    required init?(coder: NSCoder) { fatalError() }

    private var pendingOpening = false
    public func update(_ state: PlannerState) { apply(state, scrollToNow: false) }
    /// «Sábado, 8 de noviembre» (Día) or «9 – 15 de noviembre» (3 días, Semana), for the window bar.
    public var rangeTitle: String { PlannerDates.rangeTitle(mode: state.mode, anchor: state.anchor, calendar: state.calendar) }
    /// The same title from the longest to the shortest form, for a bar that has to fit it («16 de noviembre», «lun 16 nov»).
    public var rangeTitles: [String] { PlannerDates.rangeTitles(mode: state.mode, anchor: state.anchor, calendar: state.calendar) }
    /// Back to where the visible day opens (`PlannerGeometry.openingHour`).
    public func scrollToOpening() { scroll(toHour: PlannerGeometry.openingHour(state)) }
    /// Shows `hour` at the top of the grid.
    public func scroll(toHour hour: Double) {
        let geometry = PlannerGeometry(state: state, width: 0)
        let y = min(max(0, geometry.y(hour: hour) - PlannerGeometry.topPadding), max(0, grid.frame.height - scroll.contentSize.height))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y)); scroll.reflectScrolledClipView(scroll.contentView)
    }
    /// The ▶ of a block as the pointer shows it (offscreen renders and checks).
    public func showHover(_ id: String?) { grid.hover(id: id) }

    private func apply(_ state: PlannerState, scrollToNow: Bool) {
        let modeChanged = state.mode != self.state.mode
        // Changing day or range goes back to where a day opens.
        let rangeChanged = modeChanged || state.anchor != self.state.anchor
        self.state = state
        modes.selected = PlannerMode.allCases.firstIndex(of: state.mode) ?? 0
        rangeLabel.stringValue = rangeTitle
        risk.update(state.risk)
        if let data = state.review {
            if let review { review.review = data } else {
                let panel = PlannerReviewPanel(review: data, palette: palette)
                review = panel; addSubview(panel)
            }
        } else { review?.removeFromSuperview(); review = nil }
        if let data = state.dayReview {
            if let dayReview { dayReview.review = data } else {
                let panel = PlannerDayReviewPanel(review: data)
                panel.onOverdue = { [weak self] in self?.onOverdue($0, $1) }
                panel.onSlot = { [weak self] in self?.onReviewSlot($0) }
                panel.onEstimate = { [weak self] in self?.onDeadlineEstimate($0, $1) }
                panel.onClose = { [weak self] in self?.onDayReviewClose() }
                dayReview = panel; addSubview(panel)
                if state.mode != .week { Motion.reveal(panel, rise: 0) }
            }
        } else { dayReview?.removeFromSuperview(); dayReview = nil }
        grid.update(state)
        markRelated()
        header.state = state
        // An open day's use follows new data (a late iPhone sync): rebuilt under its button, or closed when it is gone.
        if let card = usageCard {
            let index = grid.geometry.days.firstIndex(of: card.day)
            if rangeChanged || index.flatMap({ header.usages.indices.contains($0) ? header.usages[$0] : nil }) != card.usage {
                closeUsage()
                if !rangeChanged, let index, let rect = header.usageRect(index) { toggleUsage(index, from: rect) }
            }
        }
        deadlines.deadlines = state.deadlineFlags
        allDayStrip.items = state.allDay
        legend.isHidden = !showsLegend || !Self.showsReal(state)
        // Usage, distraction and routines are not shown any more: the legend explains only blocks and events.
        legend.swatches = [.deep, .shallow, .event]
        reviewToggle.emphasized = isReviewShown || isDayReviewShown
        needsLayout = true; layoutSubtreeIfNeeded()
        followModel()
        if let review, isReviewShown, modeChanged { Motion.reveal(review, rise: 0) }
        if scrollToNow || rangeChanged { pendingOpening = scroll.contentSize.height == 0; scrollToOpening() }
    }
    /// The legend explains the fills, so it shows when a visible day has begun.
    static func showsReal(_ state: PlannerState) -> Bool {
        let today = state.calendar.startOfDay(for: state.now)
        return PlannerGeometry.days(mode: state.mode, anchor: state.anchor, calendar: state.calendar).contains { $0 <= today }
    }
    var isReviewShown: Bool { state.mode == .week && review != nil && reviewOpen }
    /// The legend strip under the grid, in this view's coordinates; nil while it is hidden. A host's toast floats
    /// above it, so no legend text shows under the toast.
    public var legendFrame: NSRect? { legend.isHidden || legend.frame.height == 0 ? nil : legend.frame }

    /// The calendar's range in the window bar's selector.
    public func select(_ mode: PlannerMode) {
        guard mode != state.mode else { return }
        let top = position
        var next = state; next.mode = mode
        // Keep looking at the same days: a week opens on the week of the current anchor.
        next.anchor = PlannerGeometry.firstDay(mode: mode, anchor: mode == .week ? state.anchor : focusDay, calendar: state.calendar)
        apply(next, scrollToNow: false); onRangeChange(next.mode, next.anchor)
        layoutSubtreeIfNeeded(); position = top
    }
    /// Day kept when narrowing the range: today if visible, otherwise the first visible day.
    private var focusDay: Date {
        let days = PlannerGeometry.days(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
        let today = state.calendar.startOfDay(for: state.now)
        return days.contains(today) ? today : days[0]
    }
    /// ‹ › in the window bar.
    public func step(_ direction: Int) {
        var next = state
        let first = PlannerGeometry.firstDay(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
        next.anchor = state.calendar.date(byAdding: .day, value: direction * state.mode.days, to: first)!
        apply(next, scrollToNow: false); onRangeChange(next.mode, next.anchor)
    }
    /// «Hoy» in the window bar.
    public func goToToday() {
        var next = state; next.anchor = PlannerGeometry.firstDay(mode: state.mode, anchor: state.now, calendar: state.calendar)
        apply(next, scrollToNow: true); onRangeChange(next.mode, next.anchor)
    }
    func toggleReview() {
        guard state.mode == .week else { if isDayReviewShown { onDayReviewClose() } else { onDayReviewOpen() }; return }
        reviewChoice = !reviewOpen; reviewToggle.emphasized = isReviewShown; needsLayout = true; layoutSubtreeIfNeeded()
        if let review, isReviewShown { Motion.reveal(review, rise: 0) }
    }

    public override func setFrameSize(_ newSize: NSSize) {
        // The day's use is placed under its button; a new size moves the button, so it closes.
        if newSize != frame.size { closeUsage() }
        super.setFrameSize(newSize); needsLayout = true
    }
    public override func layout() {
        super.layout()
        let inset: CGFloat = 12, bar: CGFloat = 28, compact = bounds.width < Self.compactWidth
        for view in [modes, previous, next, today, rangeLabel] as [NSView] { view.isHidden = !showsToolbar }
        var y: CGFloat = showsToolbar ? 0 : topInset
        if showsToolbar {
            modes.frame = NSRect(x: inset, y: 10, width: modes.fittingWidth, height: bar)
            previous.frame = NSRect(x: modes.frame.maxX + 10, y: 10, width: 28, height: bar)
            next.frame = NSRect(x: previous.frame.maxX + 4, y: 10, width: 28, height: bar)
            today.frame = NSRect(x: next.frame.maxX + 6, y: 10, width: today.fittingWidth, height: bar)
            y = 48
        }
        reviewToggle.isHidden = !showsReviewToggle
        let toggleWidth = reviewToggle.isHidden ? 0 : reviewToggle.fittingWidth
        if !showsToolbar && !reviewToggle.isHidden && topInset == 0 { y = 48 }
        reviewToggle.frame = NSRect(x: bounds.width - inset - toggleWidth, y: topInset > 0 && !showsToolbar ? topInset - 8 - bar : 10, width: toggleWidth, height: bar)
        let titleX = today.frame.maxX + 12
        rangeLabel.frame = NSRect(x: titleX, y: 15, width: max(0, reviewToggle.frame.minX - 8 - titleX), height: 18)
        if let font = rangeLabel.font { rangeLabel.stringValue = PlannerDates.fitting(rangeTitles, width: rangeLabel.frame.width - 4, font: font) }
        risk.isHidden = state.risk == nil || !showsToolbar
        if !risk.isHidden { risk.frame = NSRect(x: inset, y: y, width: bounds.width - inset * 2, height: 36); y += 44 }
        let panelWidth: CGFloat = isReviewShown ? (compact ? 230 : 280) : isDayReviewShown ? (compact ? 260 : 320) : 0
        review?.isHidden = !isReviewShown
        review?.frame = NSRect(x: bounds.width - panelWidth, y: y, width: panelWidth, height: bounds.height - y)
        dayReview?.isHidden = !isDayReviewShown
        if isDayReviewShown { dayReview?.frame = NSRect(x: bounds.width - panelWidth, y: y, width: panelWidth, height: bounds.height - y) }
        let calendarWidth = bounds.width - panelWidth
        header.frame = NSRect(x: 0, y: y, width: calendarWidth, height: PlannerDayHeader.height); y += PlannerDayHeader.height
        let geometry = PlannerGeometry(state: state, width: 0), gridHeight = geometry.height
        let hasFlags = state.deadlineFlags.contains { geometry.days.contains($0.day) }
        let strip = hasFlags ? PlannerDeadlineFlags.top * 2 + PlannerDeadlineFlags.height : 0
        let allDayHeight = allDayStrip.height(for: geometry)
        y += strip + allDayHeight
        let legendHeight = legend.isHidden ? 0 : legend.height(width: calendarWidth)
        let viewport = max(0, min(bounds.height - y - legendHeight, gridHeight))
        scroll.frame = NSRect(x: 0, y: y, width: calendarWidth, height: viewport)
        firstBlock.isHidden = emptyAction == nil || !state.items.isEmpty || !state.allDay.isEmpty || !state.deadlines.isEmpty || !state.deadlineFlags.isEmpty
        if !firstBlock.isHidden {
            let width = min(max(0, calendarWidth - 24), firstBlock.fittingWidth)
            firstBlock.frame = NSRect(x: (calendarWidth - width) / 2, y: scroll.frame.minY + 36, width: width, height: 32)
        }
        grid.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: gridHeight)
        legend.frame = NSRect(x: 0, y: scroll.frame.maxY, width: calendarWidth, height: legendHeight)
        header.columns = grid.geometry
        deadlines.frame = NSRect(x: 0, y: header.frame.maxY, width: scroll.contentSize.width, height: strip)
        deadlines.columns = grid.geometry
        allDayStrip.frame = NSRect(x: 0, y: header.frame.maxY + strip, width: scroll.contentSize.width, height: allDayHeight)
        allDayStrip.columns = grid.geometry
        // Built before it has a size: the opening scroll waits for the first real viewport.
        if pendingOpening && viewport > 0 { pendingOpening = false; scrollToOpening() }
        layoutOverlays()
        if let card, let id = grid.selectedID, let item = grid.itemViews[id] { place(card, beside: item) }
    }
    // A flat colour is the layer's own: no bitmap the size of the planner is kept for it.
    public override var wantsUpdateLayer: Bool { true }
    public override func updateLayer() { layer?.backgroundColor = Theme.cgColor(palette.background, for: effectiveAppearance) }
    public override func draw(_ dirtyRect: NSRect) { palette.background.setFill(); bounds.fill() }

    // MARK: BloquePopover, the repeat dialog and the undo toast

    private(set) var card: PlannerBlockCard?
    private(set) var scopeDialog: PlannerScopeDialog?
    private(set) var scrim: PlannerScrim?
    private(set) var toast: PlannerToast?
    private var toastTimer: Timer?
    /// The block or event the shortcuts act on.
    public var selectedID: String? { grid.selectedID }
    public func select(_ id: String?) { grid.select(id) }
    public var position: CGFloat {
        get { scroll.contentView.bounds.minY }
        set {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, min(newValue, grid.frame.height - scroll.contentSize.height))))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    /// Independent from the block selected for moving, editing or deleting.
    public var relatedTask: String? { didSet { if relatedTask != oldValue { markRelated() } } }
    private func markRelated() {
        for view in grid.itemViews.values {
            view.related = relatedTask.map { id in view.item.taskID == id || view.item.parts.contains { $0.id == id } } ?? false
        }
    }
    /// Opens an inline block draft directly on the grid at `[start, end)` and scrolls it into view (used by ⌘N and `c`).
    public func beginQuickDraft(start: Date, end: Date, title: String = "") {
        closeDetail(); closeDuration()
        let hour = Double(state.calendar.component(.hour, from: start)) + Double(state.calendar.component(.minute, from: start)) / 60
        scroll(toHour: max(0, hour - 1))
        grid.beginDraft(start, end, title: title)
    }
    /// Opens BloquePopover beside the item (a click does it); nothing when the caller has no detail for it.
    /// Called again for the card already open (after a check, a task added or taken out), it updates that card in place:
    /// same view, same scroll offset, the focused row kept by task id. `focusing` (↵ or VoiceOver's press on the block)
    /// also moves the keyboard focus into the card, on its first useful control (`focusCard`); closing it gives the focus
    /// back to the block in the calendar.
    public func showDetail(_ id: String, focusing: Bool = false) {
        if let card, card.detail.id == id, grid.selectedID == id || allDayStrip.rect(for: id) != nil {
            guard let detail = detail(id) else { closeDetail(); return }
            card.update(detail)
            if let anchor = anchorRect(id) { place(card, beside: anchor) }
            if focusing { focusCard() }
            return
        }
        closeDetail()
        grid.select(id)
        guard let detail = detail(id), let anchorRect = anchorRect(id) else { return }
        let card = PlannerBlockCard(detail)
        card.calendar = state.calendar
        card.onClose = { [weak self] in self?.closeDetail() }
        card.onRetryMove = { [weak self] in self?.closeDetail(); self?.onRetryMove(id) }
        card.onEdit = { [weak self] in self?.closeDetail(); self?.onEdit(id) }
        card.onDuplicate = { [weak self] in self?.closeDetail(); self?.onDuplicate(id) }
        card.onDelete = { [weak self] in self?.closeDetail(); self?.onDelete(id) }
        card.onJoin = { [weak self] in self?.onJoinMeet($0) }
        card.onOpenTask = { [weak self] in self?.onOpenTask($0) }
        card.onAllow = { [weak self] in self?.closeDetail(); self?.onAllowApp(id, $0) }
        card.onAddTasks = { [weak self] in self?.onAddTasks(id) }
        card.onOutcome = { [weak self] task, outcome in self?.onBlockTaskOutcome(id, task, outcome) }
        card.onRemove = { [weak self] task in self?.onBlockTaskRemove(id, task) }
        card.onOpenRow = { [weak self] task in self?.onBlockTaskOpen(id, task) }
        card.onSwitch = { [weak self] task in self?.onBlockTaskSwitch(id, task) }
        self.card = card; addSubview(card)
        place(card, beside: anchorRect)
        if focusing { focusCard() }
    }
    /// The keyboard focus on the open card's first useful control: its first task row, else «+ Añadir tarea», the linked
    /// task, «Unirse con Google Meet», and ✕ last. VoiceOver follows it.
    func focusCard() {
        guard let card, let window else { return }
        let target: NSView = card.checks.first ?? [card.addTasks, card.task, card.join].first { $0.superview != nil } ?? card.close
        window.makeFirstResponder(target)
        NSAccessibility.post(element: target, notification: .focusedUIElementChanged)
    }
    /// The focus was inside the card that closes: back to its block in the calendar (still selected), for VoiceOver too.
    private func returnFocusToGrid() {
        guard let window else { return }
        window.makeFirstResponder(grid)
        if let id = grid.selectedID, let view = grid.itemViews[id] { NSAccessibility.post(element: view, notification: .focusedUIElementChanged) }
    }
    /// The open card and picker follow each new state (the caller sends one on every render): a card whose block is gone
    /// from the visible items closes, and one whose detail (`detail(id)`) changed updates in place — same view, controls,
    /// focus and scroll offset — and moves with its block. The picker closes with its block.
    private func followModel() {
        if let picker = taskPickerBlock, grid.itemViews[picker] == nil { closeTaskPicker() }
        guard let card else { return }
        let id = card.detail.id
        guard let anchor = anchorRect(id), let detail = detail(id) else { closeDetail(); return }
        if detail != card.detail { card.update(detail) }
        place(card, beside: anchor)
        if let pending = pendingRowFocus, pending.block == id, let row = card.control(for: pending.task) {
            pendingRowFocus = nil; window?.makeFirstResponder(row)
        }
    }
    /// The item's box (or its all-day chip) in this view's coordinates.
    private func anchorRect(_ id: String) -> NSRect? {
        grid.itemViews[id].map { convert($0.frame, from: grid) } ?? allDayStrip.rect(for: id).map { convert($0, from: allDayStrip) }
    }
    /// Beside the block, on the side with room (right first), kept inside the calendar; the arrow points at the block.
    /// Never taller than the calendar's visible height less 6 pt above and below: a longer card scrolls its rows.
    func place(_ card: PlannerBlockCard, beside item: NSView) {
        place(card, beside: convert(item.frame, from: grid))
    }
    func place(_ card: PlannerBlockCard, beside frame: NSRect) {
        card.maxHeight = cardRoom.height
        let width = PlannerBlockCard.width, height = card.frame.height
        let calendarWidth = scroll.frame.width
        let right = frame.maxX + 10 + width <= calendarWidth
        let x = right ? frame.maxX + 10 : max(8, frame.minX - 10 - width)
        let anchor = max(frame.minY, min(frame.maxY, frame.minY + 22))
        let y = max(cardRoom.minY, min(anchor - 40, cardRoom.maxY - height))
        card.frame = NSRect(x: x, y: y, width: width, height: height)
        // The arrow sits on the side facing the block.
        card.arrowRight = !right; card.arrowY = anchor - y
    }
    public func closeDetail() {
        let focused = card.map { card in (window?.firstResponder as? NSView)?.isDescendant(of: card) ?? false } ?? false
        card?.removeFromSuperview(); card = nil; pendingRowFocus = nil; closeTaskPicker(); closeUsage()
        if focused { returnFocusToGrid() }
    }
    /// Where the card may sit: from 6 pt under the day titles to 6 pt above the calendar's bottom edge.
    var cardRoom: NSRect {
        let top = header.frame.maxY + 6
        return NSRect(x: 0, y: top, width: scroll.frame.width, height: max(0, scroll.frame.maxY - 6 - top))
    }

    /// The day's use under its «iPhone · total ▾»; pressing the same button again closes it.
    private(set) var usageCard: PlannerUsageCard?
    func toggleUsage(_ index: Int, from rect: NSRect) {
        let columns = grid.geometry
        guard columns.days.indices.contains(index), let usage = header.usages[index] else { return }
        let day = columns.days[index], same = usageCard?.day == day
        closeDetail(); grid.select(nil)
        guard !same else { return }
        let card = PlannerUsageCard(usage, day: day, strip: state.showsUsageStrip, calendar: state.calendar)
        card.onStrip = { [weak self] in self?.closeUsage(); self?.onShowUsageStrip($0) }
        let anchor = convert(rect, from: header), width = PlannerUsageCard.width
        let x = max(8, min(anchor.maxX - width, scroll.frame.maxX - width - 8))
        card.frame = NSRect(x: x, y: anchor.maxY + 6, width: width, height: card.frame.height)
        usageCard = card; addSubview(card)
    }
    func closeUsage() { usageCard?.removeFromSuperview(); usageCard = nil }

    /// The duration of a dropped task: beside the slot at `start` (a new block) or beside block `blockID` (the task's
    /// attention inside it). `answer` gets the minutes, or nil when it is cancelled.
    public func askDuration(_ ask: PlannerDurationAsk, at start: Date? = nil, blockID: String? = nil, _ answer: @escaping (Int?) -> Void) {
        closeDetail(); closeDuration()
        let prompt = PlannerDurationPrompt(ask)
        prompt.onDone = { [weak self] minutes in self?.closeDuration(); answer(minutes) }
        prompt.onCancel = { [weak self] in self?.closeDuration(); answer(nil) }
        durationPrompt = prompt; addSubview(prompt)
        prompt.layoutSubtreeIfNeeded()
        var anchor = NSRect(x: scroll.frame.midX, y: scroll.frame.midY, width: 1, height: 1)
        if let blockID, let item = grid.itemViews[blockID] { anchor = convert(item.frame, from: grid) }
        else if let start, let day = grid.geometry.dayIndex(start) {
            let y = grid.geometry.y(start, day: day)
            anchor = convert(NSRect(x: grid.geometry.columnX(day), y: y, width: grid.geometry.columnWidth, height: 30), from: grid)
        }
        let width = PlannerDurationPrompt.width, height = prompt.frame.height
        let right = anchor.maxX + 10 + width <= scroll.frame.width
        let x = right ? anchor.maxX + 10 : max(8, anchor.minX - 10 - width)
        let point = max(scroll.frame.minY, min(scroll.frame.maxY, anchor.minY + 15))
        let y = max(scroll.frame.minY + 6, min(point - 40, scroll.frame.maxY - height - 6))
        prompt.frame = NSRect(x: x, y: y, width: width, height: height)
        prompt.arrowRight = !right; prompt.arrowY = point - y
        window?.makeFirstResponder(prompt.field.field)
    }
    public func closeDuration() { durationPrompt?.removeFromSuperview(); durationPrompt = nil }
    private(set) var durationPrompt: PlannerDurationPrompt?
    /// Answers the open duration prompt as ↵ would (checks and keyboard).
    public func confirmDuration(_ minutes: Int? = nil) {
        guard let durationPrompt else { return }
        if let minutes { durationPrompt.choose(minutes) }
        durationPrompt.commit()
    }
    /// «Añadir tareas al bloque» for block `id`, where its card was: the open tasks to add to it; `onAdd` gets the picks,
    /// each with `complete` false unless its «Hecha» was pressed. Closing it brings the block's card back: Cancelar (or
    /// esc, ✕) with the focus on its «+ Añadir tarea»; Añadir with the focus on the first added row of its list.
    /// `allowDone` false (a block that has not started) leaves out each row's «Hecha»: nothing can be completed yet.
    public func showTaskPicker(_ id: String, choices: [PlannerBlockDetail.Task], allowDone: Bool = true, onAdd: @escaping ([PlannerTaskPick]) -> Void) {
        card?.removeFromSuperview(); card = nil; closeTaskPicker()
        guard let item = grid.itemViews[id] else { return }
        let picker = PlannerTaskPicker(choices, allowDone: allowDone)
        picker.onCancel = { [weak self] in self?.cancelTaskPicker() }
        picker.onAdd = { [weak self] picks in
            self?.closeTaskPicker(); onAdd(picks)
            self?.returnToCard(id, focusing: picks.first?.id)
        }
        taskPicker = picker; taskPickerBlock = id; addSubview(picker)
        let frame = convert(item.frame, from: grid), width = PlannerTaskPicker.width, height = picker.frame.height
        let right = frame.maxX + 10 + width <= scroll.frame.width
        let x = right ? frame.maxX + 10 : max(8, frame.minX - 10 - width)
        let anchor = max(frame.minY, min(frame.maxY, frame.minY + 22))
        let y = max(scroll.frame.minY + 6, min(anchor - 40, scroll.frame.maxY - height - 6))
        picker.frame = NSRect(x: x, y: y, width: width, height: height)
        picker.arrowRight = !right; picker.arrowY = anchor - y
        window?.makeFirstResponder(picker.search.field)
    }
    public func closeTaskPicker() { taskPicker?.removeFromSuperview(); taskPicker = nil; taskPickerBlock = nil }
    /// Cancelar, esc or ✕ on the picker: back to the block's card, the focus on its «+ Añadir tarea».
    func cancelTaskPicker() {
        guard let id = taskPickerBlock else { closeTaskPicker(); return }
        closeTaskPicker()
        returnToCard(id, focusing: nil)
    }
    /// The card of block `id` again, with the focus on row `task` (the first added; once the caller's state has it, if it
    /// comes later) or on «+ Añadir tarea».
    private func returnToCard(_ id: String, focusing task: String?) {
        pendingRowFocus = nil
        showDetail(id)
        guard let card, card.detail.id == id else { window?.makeFirstResponder(grid); return }
        if let task, let row = card.control(for: task) { window?.makeFirstResponder(row); return }
        if let task { pendingRowFocus = (id, task) }
        window?.makeFirstResponder(card.addTasks.superview != nil ? card.addTasks : card)
    }
    /// A row to focus once a new state brings it into the open card (an add written after the picker closed).
    private var pendingRowFocus: (block: String, task: String)?
    private(set) var taskPicker: PlannerTaskPicker?
    private var taskPickerBlock: String?
    public var detailShown: Bool { card != nil }

    /// BloqueGestos 6 over the calendar: «Mover «X»» with Solo este / Este y los siguientes / Todos; nil on Cancelar.
    public func askScope(verb: String, title: String, _ answer: @escaping (PlannerScope?) -> Void) {
        closeScope()
        let scrim = PlannerScrim(), dialog = PlannerScopeDialog(verb: verb, title: title)
        dialog.onChoose = { [weak self] scope in self?.closeScope(); answer(scope) }
        dialog.onCancel = { [weak self] in self?.closeScope(); answer(nil) }
        scrim.onClick = { [weak self] in self?.closeScope(); answer(nil) }
        self.scrim = scrim; scopeDialog = dialog
        addSubview(scrim); addSubview(dialog)
        layoutOverlays()
    }
    func closeScope() { scrim?.removeFromSuperview(); scopeDialog?.removeFromSuperview(); scrim = nil; scopeDialog = nil }
    /// «"X" eliminado · Deshacer ⌘Z» at the bottom of the calendar for 8 s.
    public func showToast(_ message: String, undo: @escaping () -> Void) {
        hideToast()
        let toast = PlannerToast(message)
        toast.onUndo = { [weak self] in self?.hideToast(); undo() }
        self.toast = toast; addSubview(toast); layoutOverlays()
        toastTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.hideToast() } }
    }
    public func hideToast() { toastTimer?.invalidate(); toastTimer = nil; toast?.removeFromSuperview(); toast = nil }
    func layoutOverlays() {
        let area = NSRect(x: 0, y: header.frame.minY, width: scroll.frame.width, height: max(0, bounds.height - header.frame.minY))
        scrim?.frame = area
        scopeDialog?.frame = NSRect(x: area.midX - PlannerScopeDialog.width / 2, y: area.minY + 24, width: PlannerScopeDialog.width, height: PlannerScopeDialog.height)
        if let toast {
            let width = min(area.width - 24, max(407, toast.fittingWidth))
            toast.frame = NSRect(x: area.midX - width / 2, y: scroll.frame.maxY - 38 - 14, width: width, height: 38)
        }
    }
    /// Keys before the window's own shortcuts: the dialog and card first (esc, ↵), then the grid's (⌫ ⌘E ⌘D ⌘C ⌘V ⌥↑↓).
    public func handleKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        if let dialog = scopeDialog {
            if event.keyCode == 53 { dialog.onCancel(); return true }
            if event.keyCode == 36 || event.keyCode == 76 { dialog.onChoose(dialog.scope); return true }
            return false
        }
        // Typing elsewhere (a text field, the draft's title) keeps its keys; the draft still takes ⌘↵.
        if let text = window?.firstResponder as? NSTextView, !(grid.draft != nil && text.isDescendant(of: grid)) { return false }
        if taskPicker != nil, event.keyCode == 53 { cancelTaskPicker(); return true }
        if card != nil || usageCard != nil, event.keyCode == 53 { closeDetail(); return true }
        // While the card is open ⌫ never reaches the calendar: on a focused task row of an editable list it takes the task
        // out of the block (never the block itself); anywhere else it does nothing.
        if let card, event.keyCode == 51 || event.keyCode == 117 {
            if let control = window?.firstResponder as? BlockButton, control.isDescendant(of: card), let remove = control.onDeleteKey { remove(); return true }
            return false
        }
        // S on a focused row of the running block's card: «Cambiar a esta tarea».
        if let card, let control = window?.firstResponder as? BlockButton, control.isDescendant(of: card), BlockButton.isSwitchKey(event) {
            if let change = control.onSwitchKey { change(); return true }
            return false
        }
        // ⌘O or ⌘↩ on a focused task row of the card opens that task.
        if let card, let control = window?.firstResponder as? BlockButton, control.isDescendant(of: card), BlockButton.isOpenKey(event) {
            if let open = control.onOpenKey { open(); return true }
            return false
        }
        // Block shortcuts (⌘D, ⌘C, ⌫…) only while the calendar has the focus: the shell keeps its own elsewhere.
        if let window, window.firstResponder !== grid, grid.draft == nil { return false }
        return grid.handleKey(event)
    }
}

/// The dimmed calendar behind the repeat dialog; a click on it cancels.
final class PlannerScrim: NSView {
    var onClick: () -> Void = {}
    override func draw(_ dirtyRect: NSRect) { Theme.scrim.setFill(); bounds.fill() }
    override func mouseDown(with event: NSEvent) { onClick() }
}

final class PlannerRiskBanner: NSView {
    let text = plannerLabel("", size: 12, weight: .medium)
    var palette = PlannerPalette() { didSet { text.textColor = palette.foreground; needsDisplay = true } }
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame); addSubview(text)
        setAccessibilityElement(false); setAccessibilityRole(.group); setAccessibilityLabel("Aviso de tareas en riesgo")
    }
    required init?(coder: NSCoder) { fatalError() }
    func update(_ risk: PlannerRisk?) {
        text.stringValue = risk.map(Self.message) ?? ""; text.toolTip = risk?.tasks.joined(separator: "\n")
    }
    static func message(_ risk: PlannerRisk) -> String {
        risk.tasks.count == 1 ? "En riesgo: «\(risk.tasks[0])» vence hoy y no tiene hueco"
            : "En riesgo: \(risk.tasks.count) tareas vencen hoy y no tienen hueco"
    }
    override func layout() {
        super.layout()
        text.frame = NSRect(x: 12, y: 9, width: max(0, bounds.width - 24), height: 18)
    }
    override func draw(_ dirtyRect: NSRect) {
        palette.riskBackground.setFill(); NSBezierPath(continuousRect: bounds, radius: 10).fill()
    }
}

/// The day titles above the grid: «Hoy · sáb 8» (650, ink) and «dom 9» (500, muted), with the planned load.
final class PlannerDayHeader: NSView {
    /// 32 px of titles and the 1 px line under them.
    static let height: CGFloat = 33
    var state: PlannerState? { didSet { refreshUsage(); needsDisplay = true } }
    var columns: PlannerGeometry? { didSet { refreshUsage(); needsDisplay = true; updateAccessibility() } }
    /// Per visible day, its use («iPhone · 2 h 42 ▾» at the column's right) when something was used that day.
    private(set) var usages: [PlannerUsageDay?] = []
    /// «iPhone · total ▾» pressed: the day's index and the button's frame in this view.
    var onUsage: (Int, NSRect) -> Void = { _, _ in }
    /// A press elsewhere on the header: an open day's use closes.
    var onDay: (Date) -> Void = { _ in }
    var onOutside: () -> Void = {}
    static let usageFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private func refreshUsage() {
        guard let state, let columns else { usages = []; return }
        let today = state.calendar.startOfDay(for: state.now)
        usages = columns.days.map { $0 <= today ? PlannerUsageDay.make(state, day: $0) : nil }
    }
    /// The day's «iPhone · total ▾» button: 20 px tall at the column's right, only where the column also keeps its title.
    /// Narrower than 200 px (a small window's «3 días»), the button keeps only its total, «24 min ▾».
    func usageText(_ index: Int) -> String? {
        guard let columns, usages.indices.contains(index), let usage = usages[index], columns.columnWidth >= 110 else { return nil }
        return columns.columnWidth >= 200 ? usage.button : usage.compactButton
    }
    func usageRect(_ index: Int) -> NSRect? {
        guard let columns, let text = usageText(index) else { return nil }
        let width = PlannerText.width(text, Self.usageFont) + 16
        return NSRect(x: columns.columnX(index) + columns.columnWidth - 8 - width, y: (Self.height - 1 - 20) / 2, width: width, height: 20)
    }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = usages.indices.first(where: { usageRect($0)?.contains(point) ?? false }), let rect = usageRect(index) { onUsage(index, rect) }
        else {
            onOutside()
            if let columns, columns.days.count > 1, let index = columns.days.indices.first(where: { point.x >= columns.columnX($0) && point.x < columns.columnX($0) + columns.columnWidth }) {
                onDay(columns.days[index])
            }
        }
    }
    override func resetCursorRects() {
        if let columns, columns.days.count > 1 {
            let left = columns.columnX(0)
            addCursorRect(NSRect(x: left, y: 0, width: bounds.width - left, height: bounds.height), cursor: .pointingHand)
        }
        for index in usages.indices { if let rect = usageRect(index) { addCursorRect(rect, cursor: .pointingHand) } }
    }
    let palette = PlannerPalette()
    static let todayFont = NSFont.systemFont(ofSize: 13, weight: NSFont.Weight(0.35))
    static let dayFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let loadFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    static let laneFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
    override var isFlipped: Bool { true }
    /// A lane's SF Symbol at 12 pt in the muted ink.
    static func symbol(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular).applying(.init(paletteColors: [Theme.text2]))
        return NSImage(systemSymbolName: name, accessibilityDescription: name == "iphone" ? "iPhone" : "Mac")?.withSymbolConfiguration(config)
    }
    func titles() -> [String] {
        guard let state, let columns else { return [] }
        return columns.days.map { PlannerDates.dayTitle($0, state: state) }
    }
    func load(_ day: Date) -> String? { state?.dayLoads[day].map(PlannerText.duration) }
    /// Too narrow for «mar 10»: the day number alone, never a cut date (VoiceOver keeps the full title).
    func shown(_ title: String, day: Date, font: NSFont) -> String {
        guard let state, let columns, PlannerText.width(title, font) > columns.columnWidth - 16 else { return title }
        return String(state.calendar.component(.day, from: day))
    }
    private func updateAccessibility() {
        setAccessibilityElement(true); setAccessibilityRole(.staticText)
        let days = columns?.days ?? []
        let lanes = (columns?.activityWidth ?? 0) > 0 ? "; franja de uso: Mac e iPhone (los datos del iPhone pueden llegar con retraso)" : ""
        let usage = { (index: Int) in self.usages.indices.contains(index) ? self.usages[index].map { "iPhone " + PlannerText.duration($0.minutes) } : nil }
        let zoom: [NSAccessibilityCustomAction] = days.count < 2 ? [] : zip(titles(), days).map { title, day in
            NSAccessibilityCustomAction(name: "Ampliar " + title) { [weak self] in self?.onDay(day); return true }
        }
        setAccessibilityCustomActions(zoom + usages.indices.compactMap { index in
            guard usageRect(index) != nil, let rect = usageRect(index) else { return nil }
            return NSAccessibilityCustomAction(name: "Ver el uso del " + (titles().indices.contains(index) ? titles()[index] : "día")) { [weak self] in
                self?.onUsage(index, rect); return true
            }
        })
        setAccessibilityLabel(zip(titles(), days).enumerated().map { index, pair in [pair.0, load(pair.1), usage(index)].compactMap { $0 }.joined(separator: ", ") }.joined(separator: "; ") + lanes)
    }
    override func draw(_ dirtyRect: NSRect) {
        palette.background.setFill(); bounds.fill()
        guard let state, let columns else { return }
        let today = state.calendar.startOfDay(for: state.now), line = bounds.height - 1
        for (index, title) in titles().enumerated() {
            let day = columns.days[index], x = columns.columnX(index), width = columns.columnWidth
            palette.separator.setFill(); NSRect(x: x, y: 0, width: 1, height: line).fill()
            let isToday = day == today, font = isToday ? Self.todayFont : Self.dayFont
            let shown = shown(title, day: day, font: font), load = load(day)
            let titleWidth = PlannerText.width(shown, font), loadWidth = load.map { PlannerText.width($0, Self.loadFont) + 6 } ?? 0
            let usage = usageRect(index)
            // Centred, or moved left so it ends before the day's «iPhone · total ▾».
            let left = max(x + 9, min(x + 1 + (width - 1 - titleWidth - loadWidth) / 2, (usage?.minX ?? .greatestFiniteMagnitude) - 10 - titleWidth - loadWidth))
            if let usage, let text = usageText(index) {
                palette.soft.setFill(); NSBezierPath(roundedRect: usage, xRadius: 6, yRadius: 6).fill()
                PlannerText.draw(text, x: usage.minX + 8, top: usage.minY, height: usage.height, font: Self.usageFont, color: palette.muted)
            }
            PlannerText.draw(shown, x: left, top: 0, height: line, font: font, color: isToday ? palette.foreground : palette.muted)
            if let load { PlannerText.draw(load, x: left + titleWidth + 6, top: 0, height: line, font: Self.loadFont, color: palette.muted) }
            // The strip's two lanes named over them: the Mac's and the iPhone's, where the column reserves the strip.
            if columns.activityWidth(index) > 0, left > columns.activityX(index) + columns.activityWidth + 4 {
                for (iPhone, symbol) in [(false, "laptopcomputer"), (true, "iphone")] {
                    guard let image = Self.symbol(symbol) else { continue }
                    let laneX = columns.laneX(index, iPhone: iPhone)
                    let x = iPhone ? laneX + (PlannerGeometry.phoneLaneWidth - image.size.width) / 2 : laneX + 6
                    image.draw(in: NSRect(x: x, y: (line - image.size.height) / 2, width: image.size.width, height: image.size.height))
                    // The Mac's lane is wide enough to name itself; the iPhone's keeps only its symbol.
                    if !iPhone { PlannerText.draw("Mac", x: x + image.size.width + 4, top: 0, height: line, font: Self.laneFont, color: Theme.text2) }
                }
            }
        }
        palette.separator.setFill(); NSRect(x: 0, y: line, width: bounds.width, height: 1).fill()
    }
}

/// «Borde = lo previsto · relleno = lo que hiciste» and the six swatches (distraction as the red bar a task row shows), under the grid.
final class PlannerLegend: NSView {
    let palette = PlannerPalette()
    static let font = NSFont.systemFont(ofSize: 11)
    static let intro = "Borde = lo previsto · relleno = lo que hiciste"
    enum Swatch: CaseIterable { case deep, shallow, distraction, routine, event, iPhone }
    static func name(_ swatch: Swatch) -> String {
        switch swatch { case .deep: "Profundo"; case .shallow: "Superficial"; case .distraction: "Distracción"; case .routine: "Rutina hecha"; case .event: "Evento"; case .iPhone: "iPhone" }
    }
    override var isFlipped: Bool { true }
    /// The iPhone's swatch only while the usage strip shows its beads.
    var swatches: [Swatch] = Swatch.allCases { didSet { if swatches != oldValue { updateAccessibility(); needsDisplay = true } } }
    private func updateAccessibility() { setAccessibilityLabel(([Self.intro] + swatches.map(Self.name)).joined(separator: ", ")) }
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true); setAccessibilityRole(.staticText)
        updateAccessibility()
    }
    required init?(coder: NSCoder) { fatalError() }
    /// Items laid out as CSS flex-wrap: column gap 14, row gap 4, padding 6 × 14, at least 32 px of content.
    private func rows(width: CGFloat) -> [[(index: Int, width: CGFloat)]] {
        let widths = [PlannerText.width(Self.intro, Self.font)] + swatches.map { 15 + PlannerText.width(Self.name($0), Self.font) }
        var rows: [[(Int, CGFloat)]] = [[]], used: CGFloat = 0
        // Too narrow for one line: the sentence gets its own line and the swatches the next, never a stray swatch.
        let oneLine = widths.reduce(0, +) + 14 * CGFloat(widths.count - 1) <= width - 28
        for (index, itemWidth) in widths.enumerated() {
            if index == 1 && !oneLine { rows.append([(index, itemWidth)]); used = itemWidth; continue }
            let needed = rows[rows.count - 1].isEmpty ? itemWidth : used + 14 + itemWidth
            if needed > width - 28 && !rows[rows.count - 1].isEmpty { rows.append([(index, itemWidth)]); used = itemWidth }
            else { rows[rows.count - 1].append((index, itemWidth)); used = needed }
        }
        return rows
    }
    static let rowHeight: CGFloat = ceil(font.ascender - font.descender + font.leading)
    func height(width: CGFloat) -> CGFloat {
        let count = CGFloat(rows(width: width).count)
        return 1 + 12 + max(32, count * Self.rowHeight + (count - 1) * 4)
    }
    override func draw(_ dirtyRect: NSRect) {
        palette.background.setFill(); bounds.fill()
        palette.separator.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        let rows = rows(width: bounds.width)
        let content = CGFloat(rows.count) * Self.rowHeight + CGFloat(rows.count - 1) * 4
        var top = 1 + 6 + (max(32, content) - content) / 2
        for row in rows {
            var x: CGFloat = 14
            for (index, width) in row {
                if index == 0 { PlannerText.draw(Self.intro, x: x, top: top, height: Self.rowHeight, font: Self.font, color: palette.muted) }
                else {
                    let swatch = swatches[index - 1]
                    drawSwatch(swatch, NSRect(x: x, y: top + (Self.rowHeight - 10) / 2, width: 10, height: 10))
                    PlannerText.draw(Self.name(swatch), x: x + 15, top: top, height: Self.rowHeight, font: Self.font, color: palette.muted)
                }
                x += width + 14
            }
            top += Self.rowHeight + 4
        }
    }
    private func drawSwatch(_ swatch: Swatch, _ rect: NSRect) {
        let radius: CGFloat = swatch == .routine ? 5 : 3
        let shape = NSBezierPath(continuousRect: rect, radius: radius)
        switch swatch {
        case .deep: palette.fill(.deep).setFill(); shape.fill()
        case .shallow: palette.fill(.shallow).setFill(); shape.fill()
        case .routine: palette.routineDone.setFill(); shape.fill()
        case .distraction: palette.distractionMark.setFill(); NSBezierPath(continuousRect: NSRect(x: rect.minX, y: rect.midY - 1.5, width: rect.width, height: 3), radius: 1.5).fill(); return
        case .event: break
        // The iPhone lane's bead, as the strip draws a glance.
        case .iPhone: palette.muted.setFill(); NSBezierPath(ovalIn: NSRect(x: rect.midX - 4, y: rect.midY - 4, width: 8, height: 8)).fill(); return
        }
        let stroke: NSColor = switch swatch { case .deep: palette.outline(.deep); case .shallow: palette.outline(.shallow); case .routine, .event, .iPhone: palette.event; case .distraction: palette.distraction }
        let border = NSBezierPath(continuousRect: rect.insetBy(dx: 0.5, dy: 0.5), radius: radius - 0.5)
        border.lineWidth = 1; stroke.setStroke(); border.stroke()
    }
}

enum PlannerDates {
    private struct FormatterKey: Hashable { let format: String, calendar: Calendar }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var formatters: [FormatterKey: DateFormatter] = [:]
    /// One formatter per format and calendar: every render titles each visible day, and building a formatter costs
    /// far more than using it. Callers only format with it.
    static func formatter(_ format: String, _ calendar: Calendar) -> DateFormatter {
        lock.lock(); defer { lock.unlock() }
        let key = FormatterKey(format: format, calendar: calendar)
        if let known = formatters[key] { return known }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es_ES"); formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone; formatter.dateFormat = format
        if formatters.count >= 32 { formatters.removeAll() }
        formatters[key] = formatter
        return formatter
    }
    /// «lun 9».
    static func dayTitle(_ day: Date, calendar: Calendar) -> String {
        formatter("EEE d", calendar).string(from: day).replacingOccurrences(of: ".", with: "")
    }
    /// «Hoy · sáb 8», «Mañana · dom 9» (Día only) or «dom 9»; just «Hoy» / «Mañana» with `shortDayTitles`.
    static func dayTitle(_ day: Date, state: PlannerState) -> String {
        let calendar = state.calendar, today = calendar.startOfDay(for: state.now), short = dayTitle(day, calendar: calendar)
        let relative: String? = day == today ? "Hoy"
            : state.mode == .day && day == calendar.date(byAdding: .day, value: 1, to: today) ? "Mañana" : nil
        guard let relative else { return short }
        return state.shortDayTitles ? relative : relative + PlannerText.separator + short
    }
    /// «Lunes, 9 de noviembre», «9 – 15 de noviembre», «30 nov – 6 dic».
    static func rangeTitle(mode: PlannerMode, anchor: Date, calendar: Calendar) -> String {
        rangeTitles(mode: mode, anchor: anchor, calendar: calendar)[0]
    }
    /// The range's title from the longest to the shortest form: «Lunes, 9 de noviembre», «9 de noviembre»,
    /// «lun 9 nov»; «9 – 15 de noviembre», «9 – 15 nov»; «30 nov – 6 dic».
    static func rangeTitles(mode: PlannerMode, anchor: Date, calendar: Calendar) -> [String] {
        let days = PlannerGeometry.days(mode: mode, anchor: anchor, calendar: calendar)
        let first = days[0], last = days[days.count - 1]
        let short = { (format: String, day: Date) in formatter(format, calendar).string(from: day).replacingOccurrences(of: ".", with: "") }
        if mode == .day {
            return [formatter("EEEE, d 'de' MMMM", calendar).string(from: first).capitalizedFirst,
                    formatter("d 'de' MMMM", calendar).string(from: first), short("EEE d MMM", first)]
        }
        if !calendar.isDate(first, equalTo: last, toGranularity: .year) {
            return [short("d MMM yyyy", first) + " – " + short("d MMM yyyy", last),
                    short("d/M/yy", first) + " – " + short("d/M/yy", last)]
        }
        if calendar.component(.month, from: first) == calendar.component(.month, from: last) {
            return [formatter("d", calendar).string(from: first) + " – " + formatter("d 'de' MMMM", calendar).string(from: last),
                    formatter("d", calendar).string(from: first) + " – " + short("d MMM", last)]
        }
        return [short("d MMM", first) + " – " + short("d MMM", last)]
    }
    /// The first title that fits `width`; the shortest cut with «…» as a last resort.
    static func fitting(_ titles: [String], width: CGFloat, font: NSFont) -> String {
        titles.first { PlannerText.width($0, font) <= width } ?? PlannerText.ellipsized(titles.last ?? "", width: width, font: font)
    }
}

extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
