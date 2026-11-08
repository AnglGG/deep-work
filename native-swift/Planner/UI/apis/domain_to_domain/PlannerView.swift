import AppKit

/// The calendar of the organizer window: Día / 3 días / Semana, the layers of «Plan = borde, real = relleno»,
/// the risk notice and, in Semana, the docked «Semana · Repaso» panel. Inputs are plain values (`update`);
/// every user intent leaves through a callback. It never writes anywhere by itself.
public final class PlannerView: NSView {
    /// New mode or first day after the selector, ‹ ›, or «Ir a hoy»; the caller supplies that range's items.
    public var onRangeChange: (PlannerMode, Date) -> Void = { _, _ in }
    /// ▶ on a block (its item id).
    public var onStart: (String) -> Void = { _ in }
    /// ⌥ + click on ▶: open the current session panel for that block.
    public var onOpenSession: (String) -> Void = { _ in }
    public var onToggleRoutine: (String) -> Void = { _ in }
    /// Double click on a free slot (one hour) or drag across free time: start and end, snapped to 15 min.
    public var onCreateBlock: (Date, Date) -> Void = { _, _ in }
    /// A task dropped from the tasks column (`PlannerPasteboard.task`): task id and snapped start.
    public var onDropTask: (String, Date) -> Void = { _, _ in }
    /// An own item moved or resized: id, new start and end.
    public var onChangeBlock: (String, Date, Date) -> Void = { _, _, _ in }
    /// «Replanificar el resto del día» on the risk notice.
    public var onReplan: () -> Void = {}
    /// Question typed in the review panel.
    public var onAskHistory: (String) -> Void = { _ in }

    public private(set) var state: PlannerState
    var palette: PlannerPalette
    let modes = PlannerSegments(PlannerMode.allCases.map(\.title), selected: 0, label: "Vista del calendario")
    lazy var previous = PlannerButton("‹", label: "Anterior") { [weak self] in self?.step(-1) }
    lazy var next = PlannerButton("›", label: "Siguiente") { [weak self] in self?.step(1) }
    lazy var today = PlannerButton("Ir a hoy") { [weak self] in self?.goToToday() }
    lazy var reviewToggle = PlannerButton("Repaso", label: "Mostrar u ocultar el repaso") { [weak self] in self?.toggleReview() }
    let rangeTitle = plannerLabel("", size: 13, weight: .semibold)
    let risk = PlannerRiskBanner()
    let header = PlannerDayHeader()
    let scroll = NSScrollView()
    let grid: PlannerGrid
    private(set) var review: PlannerReviewPanel?
    /// Presentation only: the review starts docked when the calendar is wide enough for seven readable columns
    /// beside it; «Repaso» opens or closes it.
    private var reviewChoice: Bool?
    public var reviewOpen: Bool { reviewChoice ?? (bounds.width >= Self.compactWidth) }
    static let compactWidth: CGFloat = 720
    public override var isFlipped: Bool { true }

    public init(state: PlannerState, dark: Bool = false) {
        self.state = state; palette = PlannerPalette(dark: dark)
        grid = PlannerGrid(state: state, palette: palette)
        super.init(frame: NSRect(x: 0, y: 0, width: 900, height: 640))
        modes.onSelect = { [weak self] index in self?.select(PlannerMode.allCases[index]) }
        for view in [modes, previous, next, today, rangeTitle, reviewToggle, risk, header, scroll] as [NSView] { addSubview(view) }
        scroll.documentView = grid; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false; scroll.automaticallyAdjustsContentInsets = false
        risk.button.handler = { [weak self] in self?.onReplan() }
        grid.onStart = { [weak self] in self?.onStart($0) }; grid.onOpenSession = { [weak self] in self?.onOpenSession($0) }
        grid.onToggleRoutine = { [weak self] in self?.onToggleRoutine($0) }; grid.onCreateBlock = { [weak self] in self?.onCreateBlock($0, $1) }
        grid.onDropTask = { [weak self] in self?.onDropTask($0, $1) }; grid.onChangeBlock = { [weak self] in self?.onChangeBlock($0, $1, $2) }
        setAccessibilityRole(.group); setAccessibilityLabel("Calendario")
        apply(state, scrollToNow: true)
    }
    required init?(coder: NSCoder) { fatalError() }

    public func update(_ state: PlannerState) { apply(state, scrollToNow: false) }
    public func setDark(_ value: Bool) {
        palette = PlannerPalette(dark: value); applyPalette()
    }
    /// Shows `hour` at the top of the grid.
    public func scroll(toHour hour: Double) {
        // A little above the hour so its label is not cut.
        let y = min(max(0, CGFloat(hour) * PlannerGeometry.hourHeight - 12), max(0, grid.frame.height - scroll.contentSize.height))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y)); scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func apply(_ state: PlannerState, scrollToNow: Bool) {
        let modeChanged = state.mode != self.state.mode
        self.state = state
        modes.selected = PlannerMode.allCases.firstIndex(of: state.mode) ?? 0
        rangeTitle.stringValue = PlannerDates.rangeTitle(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
        risk.update(state.risk)
        if let data = state.review {
            if let review { review.review = data } else {
                let panel = PlannerReviewPanel(review: data, palette: palette); panel.onAsk = { [weak self] in self?.onAskHistory($0) }
                review = panel; addSubview(panel)
            }
        } else { review?.removeFromSuperview(); review = nil }
        grid.update(state)
        header.state = state
        applyPalette()
        needsLayout = true; layoutSubtreeIfNeeded()
        if let review, isReviewShown, modeChanged { Motion.reveal(review, rise: 0) }
        if scrollToNow {
            let parts = state.calendar.dateComponents([.hour, .minute], from: state.now)
            scroll(toHour: max(0, Double(parts.hour ?? 8) + Double(parts.minute ?? 0) / 60 - 2))
        }
    }
    private func applyPalette() {
        for button in [previous, next, today, reviewToggle] { button.palette = palette }
        modes.palette = palette; risk.palette = palette; header.palette = palette; grid.palette = palette; review?.palette = palette
        rangeTitle.textColor = palette.foreground
        reviewToggle.emphasized = isReviewShown
        func invalidate(_ view: NSView) { view.needsDisplay = true; view.subviews.forEach(invalidate) }
        invalidate(self)
    }
    var isReviewShown: Bool { state.mode == .week && review != nil && reviewOpen }

    func select(_ mode: PlannerMode) {
        guard mode != state.mode else { return }
        var next = state; next.mode = mode
        // Keep looking at the same days: a week opens on the week of the current anchor.
        next.anchor = PlannerGeometry.firstDay(mode: mode, anchor: mode == .week ? state.anchor : focusDay, calendar: state.calendar)
        apply(next, scrollToNow: false); onRangeChange(next.mode, next.anchor)
    }
    /// Day kept when narrowing the range: today if visible, otherwise the first visible day.
    private var focusDay: Date {
        let days = PlannerGeometry.days(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
        let today = state.calendar.startOfDay(for: state.now)
        return days.contains(today) ? today : days[0]
    }
    func step(_ direction: Int) {
        var next = state
        let first = PlannerGeometry.firstDay(mode: state.mode, anchor: state.anchor, calendar: state.calendar)
        next.anchor = state.calendar.date(byAdding: .day, value: direction * state.mode.days, to: first)!
        apply(next, scrollToNow: false); onRangeChange(next.mode, next.anchor)
    }
    func goToToday() {
        var next = state; next.anchor = PlannerGeometry.firstDay(mode: state.mode, anchor: state.now, calendar: state.calendar)
        apply(next, scrollToNow: true); onRangeChange(next.mode, next.anchor)
    }
    func toggleReview() {
        reviewChoice = !reviewOpen; applyPalette(); needsLayout = true; layoutSubtreeIfNeeded()
        if let review, isReviewShown { Motion.reveal(review, rise: 0) }
    }

    public override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); needsLayout = true }
    public override func layout() {
        super.layout()
        let inset: CGFloat = 12, bar: CGFloat = 28, compact = bounds.width < Self.compactWidth
        modes.frame = NSRect(x: inset, y: 10, width: modes.fittingWidth, height: bar)
        previous.frame = NSRect(x: modes.frame.maxX + 10, y: 10, width: 28, height: bar)
        next.frame = NSRect(x: previous.frame.maxX + 4, y: 10, width: 28, height: bar)
        today.frame = NSRect(x: next.frame.maxX + 6, y: 10, width: today.fittingWidth, height: bar)
        reviewToggle.isHidden = state.mode != .week || review == nil
        let toggleWidth = reviewToggle.isHidden ? 0 : reviewToggle.fittingWidth
        reviewToggle.frame = NSRect(x: bounds.width - inset - toggleWidth, y: 10, width: toggleWidth, height: bar)
        let titleX = today.frame.maxX + 12
        rangeTitle.frame = NSRect(x: titleX, y: 15, width: max(0, reviewToggle.frame.minX - 8 - titleX), height: 18)
        var y: CGFloat = 48
        risk.isHidden = state.risk == nil
        if !risk.isHidden { risk.frame = NSRect(x: inset, y: y, width: bounds.width - inset * 2, height: 36); y += 44 }
        reviewToggle.emphasized = isReviewShown
        let panelWidth: CGFloat = isReviewShown ? (compact ? 230 : 280) : 0
        review?.isHidden = !isReviewShown
        review?.frame = NSRect(x: bounds.width - panelWidth, y: y, width: panelWidth, height: bounds.height - y)
        let calendarWidth = bounds.width - panelWidth
        // Día already names its day in the title.
        header.isHidden = state.mode == .day
        if !header.isHidden { header.frame = NSRect(x: 0, y: y, width: calendarWidth, height: 34); y += 34 }
        scroll.frame = NSRect(x: 0, y: y, width: calendarWidth, height: bounds.height - y)
        grid.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: PlannerGeometry(state: state, width: 0).height)
        header.columns = grid.geometry
    }
    public override func draw(_ dirtyRect: NSRect) { palette.background.setFill(); bounds.fill() }
}

final class PlannerRiskBanner: NSView {
    let text = plannerLabel("", size: 12, weight: .medium)
    let button = PlannerButton("Replanificar el resto del día") {}
    var palette = PlannerPalette(dark: false) { didSet { text.textColor = palette.foreground; button.palette = palette; needsDisplay = true } }
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame); addSubview(text); addSubview(button); button.emphasized = true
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
        let width = min(button.fittingWidth, bounds.width * 0.55)
        button.frame = NSRect(x: bounds.width - width - 4, y: 4, width: width, height: 28)
        text.frame = NSRect(x: 12, y: 9, width: max(0, button.frame.minX - 20), height: 18)
    }
    override func draw(_ dirtyRect: NSRect) {
        palette.riskBackground.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }
}

final class PlannerDayHeader: NSView {
    var state: PlannerState? { didSet { needsDisplay = true } }
    var columns: PlannerGeometry? { didSet { needsDisplay = true; updateAccessibility() } }
    var palette = PlannerPalette(dark: false) { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    func titles() -> [String] {
        guard let state, let columns else { return [] }
        return columns.days.map { PlannerDates.dayTitle($0, long: state.mode == .day, calendar: state.calendar) }
    }
    /// Too narrow for «mar 10»: the day number alone, never a cut date (VoiceOver keeps the full title).
    func shown(_ title: String, day: Date, font: NSFont) -> String {
        guard let state, let columns, PlannerText.width(title, font) > columns.columnWidth - 16 else { return title }
        return String(state.calendar.component(.day, from: day))
    }
    private func updateAccessibility() { setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel(titles().joined(separator: ", ")) }
    override func draw(_ dirtyRect: NSRect) {
        palette.background.setFill(); bounds.fill()
        guard let state, let columns else { return }
        let today = state.calendar.startOfDay(for: state.now)
        for (index, title) in titles().enumerated() {
            let x = columns.columnX(index), width = columns.columnWidth
            let isToday = columns.days[index] == today
            let font = NSFont.systemFont(ofSize: 12, weight: isToday ? .semibold : .regular)
            let shown = shown(title, day: columns.days[index], font: font)
            let size = (shown as NSString).size(withAttributes: [.font: font])
            let origin = NSPoint(x: x + (width - size.width) / 2, y: (bounds.height - size.height) / 2)
            if isToday {
                palette.foreground.setFill()
                NSBezierPath(roundedRect: NSRect(x: origin.x - 8, y: origin.y - 3, width: size.width + 16, height: size.height + 6), xRadius: (size.height + 6) / 2, yRadius: (size.height + 6) / 2).fill()
            }
            (shown as NSString).draw(at: origin, withAttributes: [.font: font, .foregroundColor: isToday ? palette.background : palette.muted])
        }
        palette.line.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }
}

enum PlannerDates {
    static func formatter(_ format: String, _ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es_ES"); formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone; formatter.dateFormat = format; return formatter
    }
    /// «lun 9»; in Día «lunes 9 de noviembre».
    static func dayTitle(_ day: Date, long: Bool, calendar: Calendar) -> String {
        formatter(long ? "EEEE d 'de' MMMM" : "EEE d", calendar).string(from: day).replacingOccurrences(of: ".", with: "")
    }
    /// «Lunes, 9 de noviembre», «9 – 15 de noviembre», «30 nov – 6 dic».
    static func rangeTitle(mode: PlannerMode, anchor: Date, calendar: Calendar) -> String {
        let days = PlannerGeometry.days(mode: mode, anchor: anchor, calendar: calendar)
        let first = days[0], last = days[days.count - 1]
        if mode == .day { return formatter("EEEE, d 'de' MMMM", calendar).string(from: first).capitalizedFirst }
        if calendar.component(.month, from: first) == calendar.component(.month, from: last) {
            return formatter("d", calendar).string(from: first) + " – " + formatter("d 'de' MMMM", calendar).string(from: last)
        }
        let short = formatter("d MMM", calendar)
        return (short.string(from: first) + " – " + short.string(from: last)).replacingOccurrences(of: ".", with: "")
    }
}

extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
