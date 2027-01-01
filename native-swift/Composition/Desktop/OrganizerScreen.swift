import AppKit
import TasksUI
import PlannerUI
import MotionSystem

/// The visible range as the window's one title: «Lunes 21» over a quiet «diciembre», or «14 – 20 de diciembre» in one line.
/// Pressed, it goes from the day to its week and back.
final class OrganizerTitle: NSView {
    static let size: CGFloat = 40, line: CGFloat = 44
    /// What it says whole («Lunes, 21 de diciembre»), for VoiceOver.
    var text = "" { didSet { if text != oldValue { setAccessibilityLabel(text) } } }
    var ink = "" { didSet { if ink != oldValue { needsDisplay = true } } }
    var quiet = "" { didSet { if quiet != oldValue { needsDisplay = true } } }
    /// The quiet part under the ink one; beside it in a week.
    var stacked = true { didSet { if stacked != oldValue { needsDisplay = true } } }
    /// The column draws the date over its list: here it is only what is pressed.
    var clear = false { didSet { if clear != oldValue { needsDisplay = true } } }
    var week = false { didSet { let help = week ? "Ver el día (⌘1)" : "Ver la semana (⌘3)"; toolTip = help; setAccessibilityHelp(help) } }
    var handler: () -> Void = {}
    private(set) var feedback: ControlFeedback!
    override init(frame: NSRect) {
        super.init(frame: frame)
        feedback = ControlFeedback(self, cursor: nil)
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("")
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    /// Reached with ⇥; a click presses it and leaves the focus where it was, as the system's buttons.
    override var acceptsFirstResponder: Bool { NSApp.currentEvent?.type != .leftMouseDown }
    /// Around the text, inside the view: the room between the words and the focus ring.
    static let air: CGFloat = 8
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(continuousRect: bounds, radius: 10).fill() }
    var height: CGFloat { stacked ? 2 * Self.line : Self.line }
    private func attributes(_ size: CGFloat, _ color: NSColor) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold), .foregroundColor: color, .kern: -0.028 * size]
    }
    private func width(_ size: CGFloat) -> CGFloat {
        let ink = (ink as NSString).size(withAttributes: attributes(size, Theme.text)).width, quiet = (quiet as NSString).size(withAttributes: attributes(size, Theme.text2)).width
        return stacked ? max(ink, quiet) : ink + (self.quiet.isEmpty ? 0 : size * 0.24 + quiet)
    }
    /// The title's own width: the empty band beside it still moves the window.
    var fittingWidth: CGFloat {
        if let measured, measured.ink == ink, measured.quiet == quiet, measured.stacked == stacked { return measured.width }
        let width = ceil(width(Self.size)) + 2 + 2 * Self.air
        measured = (ink, quiet, stacked, width)
        return width
    }
    private var measured: (ink: String, quiet: String, stacked: Bool, width: CGFloat)?
    /// The size it is drawn at: smaller only where the whole title does not fit.
    var shownSize: CGFloat { min(Self.size, Self.size * (bounds.width - 2 * Self.air) / max(1, fittingWidth - 2 * Self.air)) }
    override func draw(_ dirtyRect: NSRect) {
        guard !clear else { return }
        let size = shownSize, font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold), inset = (Self.line - (font.ascender - font.descender)) / 2
        let first = ink as NSString; first.draw(at: NSPoint(x: Self.air, y: inset), withAttributes: attributes(size, Theme.text))
        let at = stacked ? NSPoint(x: Self.air, y: Self.line + inset) : NSPoint(x: Self.air + first.size(withAttributes: attributes(size, Theme.text)).width + size * 0.24, y: inset)
        (quiet as NSString).draw(at: at, withAttributes: attributes(size, Theme.text2))
    }
    override func mouseDown(with event: NSEvent) { feedback.press(true) }
    override func mouseUp(with event: NSEvent) { feedback.press(false); if bounds.contains(convert(event.locationInWindow, from: nil)) { handler() } }
    override func keyDown(with event: NSEvent) { if [" ", "\r"].contains(event.charactersIgnoringModifiers ?? "") { handler() } else { super.keyDown(with: event) } }
    override func accessibilityPerformPress() -> Bool { handler(); return true }
}

/// The organizer window content («Cielo»): the date, the list on black under it and the day at its right; a week takes the
/// whole width. Pure layout; the composition sets values and handles every callback.
final class OrganizerScreen: NSView {
    /// The band of the window buttons and the notice; empty, it moves the window.
    static let barHeight: CGFloat = 52
    /// The column (the date and the list under it), and where the text inside it starts.
    static let columnX: CGFloat = 36, columnWidth: CGFloat = 336, textX: CGFloat = 52
    static let titleTop: CGFloat = 82, bottom: CGFloat = 26
    /// Where the hours start: 8:00 lies `PlannerGeometry.topPadding` under it.
    static let dayTop: CGFloat = 66, rangeTop: CGFloat = 54, weekTop: CGFloat = 156

    let column: TaskColumnView
    let planner: PlannerView
    let title = OrganizerTitle()
    let notice = OrganizerButton("", kind: .notice)
    /// «Día» and «Tablero»: the two ways of seeing what there is to do.
    let views = NSSegmentedControl(labels: ["Día", "Tablero"], trackingMode: .selectOne, target: nil, action: nil)
    var onView: (_ board: Bool) -> Void = { _ in }
    var board = false { didSet { if board != oldValue { views.selectedSegment = board ? 1 : 0; column.board = board; needsLayout = true } } }
    let detailBox = OrganizerStatusDetail()
    /// Reconectar: the popover under «Reconectar Google» (and «Abriendo Google…», to try again).
    let reconnectBox = OrganizerReconnect()
    var reconnectOpen = false { didSet { if reconnectOpen != oldValue { present(reconnectBox, reconnectOpen) { [weak self] in self?.reconnectOpen = false } } } }
    private var popover: SystemPopover?
    /// `box` in the system's popover under the notice; in the checks' windows (never on screen), laid over the screen itself.
    private func present(_ box: NSView, _ open: Bool, closed: @escaping () -> Void) {
        popover?.close(); popover = nil
        needsLayout = true
        guard open else { box.isHidden = true; if box.superview !== self { box.removeFromSuperview(); addSubview(box) }; return }
        box.isHidden = false
        guard window?.isVisible == true else { return }
        func plain(_ floats: Bool) { detailBox.floats = floats; reconnectBox.floats = floats }
        plain(false); layoutSubtreeIfNeeded()
        box.frame.size = box === reconnectBox ? NSSize(width: OrganizerReconnect.width, height: reconnectBox.height) : NSSize(width: 340, height: detailBox.height(width: 340))
        box.removeFromSuperview()
        let popover = SystemPopover(box, behavior: .transient, onClose: closed)
        self.popover = popover
        if !popover.show(beside: notice.bounds, of: notice, edge: .maxY) { self.popover = nil }
    }
    /// The sync detail as text (VoiceOver and checks).
    var detail: String { detailBox.lines.map(\.text).joined(separator: "\n") }
    /// BloqueEditor: the full block editor while it is open, as the system's sheet; in the checks' windows, over the organizer.
    var blockEditor: PlannerBlockEditor? {
        didSet {
            oldValue?.onResize = { _ in }; oldValue?.removeFromSuperview()
            if let sheet = editorSheet { editorSheet = nil; window?.endSheet(sheet) }
            guard let blockEditor else { return }
            guard let window, window.isVisible else { addSubview(blockEditor, positioned: .above, relativeTo: nil); needsLayout = true; return }
            blockEditor.inSheet = true
            let size = blockEditor.sheetSize
            let sheet = Self.sheet(size)
            blockEditor.frame = NSRect(origin: .zero, size: size); blockEditor.autoresizingMask = [.width, .height]
            sheet.contentView = blockEditor; editorSheet = sheet
            blockEditor.onResize = { [weak sheet] size in
                guard let sheet else { return }
                // It grows downwards, as every sheet of the system.
                let frame = sheet.frame, next = sheet.frameRect(forContentRect: NSRect(origin: .zero, size: size)).size
                sheet.setFrame(NSRect(x: frame.minX, y: frame.maxY - next.height, width: next.width, height: next.height), display: true, animate: true)
            }
            window.beginSheet(sheet)
        }
    }
    private var editorSheet: NSWindow?
    static func sheet(_ size: NSSize) -> NSWindow {
        let sheet = EditorSheetWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
        sheet.isReleasedWhenClosed = false; sheet.titleVisibility = .hidden; sheet.titlebarAppearsTransparent = true
        sheet.appearance = NSAppearance(named: .darkAqua); sheet.title = "Bloque"
        // ⌘Q goes on with it open: what he has written is on disk (`editor.json`) and opens again with the app.
        sheet.preventsApplicationTerminationWhenModal = false
        return sheet
    }
    /// Captures ⌥↑/⌥↓ before AppKit's text system turns ⌥↑ into two commands in `doCommandBy`.
    private final class EditorSheetWindow: NSWindow {
        override func sendEvent(_ event: NSEvent) {
            if event.type == .keyDown,
               event.modifierFlags.intersection([.command, .option, .control, .shift]) == .option,
               event.keyCode == 125 || event.keyCode == 126,
               (contentView as? PlannerBlockEditor)?.handleKey(event) == true {
                return
            }
            super.sendEvent(event)
        }
    }
    /// Offscreen renders draw the window buttons the real title bar shows in this band.
    var drawsWindowButtons = false { didSet { needsDisplay = true } }
    /// A week keeps the list beside it only while a search result is shown in it.
    var keepsColumn = false { didSet { if keepsColumn != oldValue { needsLayout = true } } }

    var detailOpen = false { didSet { if detailOpen != oldValue { present(detailBox, detailOpen) { [weak self] in self?.detailOpen = false } } } }
    /// What the notice slot says; nil hides it.
    var barNotice: OrganizerNotice? { didSet { if barNotice != oldValue { applyNotice() } } }

    var onNotice: (OrganizerNotice) -> Void = { _ in }
    var onRetry: () -> Void = {}
    /// Opens or closes Ajustes (⌘,).
    var onSettings: () -> Void = {}
    /// The date pressed.
    var onDate: () -> Void = {}

    init(column: TaskColumnView, planner: PlannerView) {
        self.column = column; self.planner = planner
        super.init(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        notice.handler = { [weak self] in
            guard let self, let barNotice, barNotice != .syncing else { return }
            switch barNotice {
            case .error, .missing: detailOpen.toggle()
            default: reconnectOpen.toggle()
            }
            onNotice(barNotice)
        }
        title.handler = { [weak self] in self?.onDate() }
        views.selectedSegment = 0; views.target = self; views.action = #selector(viewChosen); views.segmentStyle = .automatic
        views.setToolTip("Ver el día (⌘1)", forSegment: 0); views.setToolTip("Ver el tablero (⌘4)", forSegment: 1); views.setAccessibilityLabel("Vista")
        detailBox.retry.handler = { [weak self] in self?.detailOpen = false; self?.onRetry() }
        detailBox.isHidden = true
        reconnectBox.isHidden = true
        reconnectBox.later.handler = { [weak self] in self?.reconnectOpen = false }
        for view in [planner, column, title, notice, views, detailBox, reconnectBox] as [NSView] { addSubview(view) }
        column.surface = Theme.canvas
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Organizador")
        applyNotice()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    @objc private func viewChosen() { onView(views.selectedSegment == 1) }

    private func applyNotice() {
        notice.isHidden = barNotice == nil
        notice.title = barNotice?.title ?? ""
        notice.quietSymbol = barNotice == .missing ? "calendar.badge.exclamationmark" : OrganizerButton.waiting
        notice.quiet = barNotice == .opening || barNotice == .syncing || barNotice == .missing
        notice.toolTip = barNotice == .syncing || barNotice == .missing ? nil : "El acceso a Google caduca cada 7 días mientras la app está en modo de prueba"
        switch barNotice { case .error?, .missing?: break; default: detailOpen = false }
        if barNotice != .reconnect && barNotice != .opening { reconnectOpen = false }
        needsLayout = true
    }

    func setStatus(_ lines: [OrganizerStatusLine]) {
        detailBox.lines = lines
        if detailBox.superview !== self { detailBox.frame.size.height = detailBox.height(width: 340); popover?.follow() }
        needsLayout = true
    }

    /// The date of the planner's range.
    func syncBar() {
        title.text = planner.rangeTitle
        (title.ink, title.quiet) = planner.rangeWords
        (column.heading, column.subheading) = board ? ("Tareas", nil) : (title.ink, title.quiet)
        title.stacked = planner.state.mode != .week; title.week = planner.state.mode == .week
        needsLayout = true
    }
    var showsColumn: Bool { board || planner.state.mode != .week || keepsColumn }

    override func layout() {
        super.layout()
        if !notice.isHidden {
            let size = notice.intrinsicContentSize
            notice.frame = NSRect(x: bounds.width - 16 - views.intrinsicContentSize.width - 12 - size.width, y: (Self.barHeight - size.height) / 2, width: size.width, height: size.height)
        }
        let choice = views.intrinsicContentSize
        views.frame = NSRect(x: bounds.width - 16 - choice.width, y: ((Self.barHeight - choice.height) / 2).rounded(), width: choice.width, height: choice.height)
        let week = !showsColumn, left = (week ? 51 : Self.textX) - OrganizerTitle.air
        title.frame = NSRect(x: left, y: Self.titleTop, width: min(title.fittingWidth, week ? bounds.width - left : Self.columnX + Self.columnWidth - left), height: title.height)
        // While a free slot asks, the column's heading is the question, not the date.
        title.clear = !week; title.isHidden = board || !week && (column.filling != nil || column.showsFree)
        // The list leaves with its keyboard: the calendar, which stays, takes it.
        if week, !column.isHidden, let focused = window?.firstResponder as? NSView, focused.isDescendant(of: column) { window?.makeFirstResponder(planner.firstFocus) }
        if board, !planner.isHidden, let focused = window?.firstResponder as? NSView, focused.isDescendant(of: planner) { window?.makeFirstResponder(column.keyStops.first) }
        column.isHidden = week; planner.isHidden = board
        column.frame = NSRect(x: Self.columnX, y: Self.titleTop, width: board ? max(0, bounds.width - 2 * Self.columnX) : Self.columnWidth, height: max(0, bounds.height - Self.titleTop - Self.bottom))
        let rest = week ? 0 : Self.columnX + Self.columnWidth, dayTop = week ? Self.weekTop : planner.state.mode == .day ? Self.dayTop : Self.rangeTop
        planner.frame = NSRect(x: rest, y: dayTop, width: max(0, bounds.width - rest), height: max(0, bounds.height - dayTop - Self.bottom + 12))
        let width: CGFloat = 340, margin = detailBox.margin
        // Closed, they are not measured; opening one lays the screen out.
        if detailBox.superview === self, !detailBox.isHidden {
            detailBox.frame = NSRect(x: min(bounds.width - 16, notice.frame.maxX) - width - margin, y: Self.barHeight + 6 - margin, width: width + 2 * margin, height: detailBox.height(width: width))
        }
        if reconnectBox.superview === self, !reconnectBox.isHidden {
            reconnectBox.frame = NSRect(x: min(bounds.width - 8 - OrganizerReconnect.width - margin, notice.frame.midX - OrganizerReconnect.width / 2 - margin),
                                        y: notice.frame.maxY + 10 - margin, width: OrganizerReconnect.width + 2 * margin, height: reconnectBox.height)
        }
        if editorSheet == nil { blockEditor?.frame = NSRect(x: 0, y: Self.barHeight, width: bounds.width, height: bounds.height - Self.barHeight) }
    }

    // In the window the ground is the layer's colour (no bitmap the size of the window); offscreen renders draw.
    override var wantsUpdateLayer: Bool { !drawsWindowButtons }
    override func updateLayer() { layer?.backgroundColor = Theme.cgColor(Theme.canvas, for: effectiveAppearance) }
    override func draw(_ dirtyRect: NSRect) {
        Theme.canvas.setFill(); bounds.fill()
        if drawsWindowButtons {
            for (index, color) in OrganizerStyle.windowButtons.enumerated() {
                color.setFill(); NSBezierPath(ovalIn: NSRect(x: 16 + CGFloat(index) * 22, y: 20, width: 12, height: 12)).fill()
            }
        }
    }

    /// The empty bar is the window's title bar (fullSizeContentView puts it under this view): a press-drag moves the
    /// window, a double click does what macOS's «Hacer doble clic en la barra de título» says. The buttons keep their own
    /// clicks (they take the mouse-down), so a double click on them never zooms.
    enum TitleBarAction: Equatable { case zoom, minimize, none
        /// AppleActionOnDoubleClick: «Maximize»/«Fill» (and unset) zoom, «Minimize» minimizes, «None» does nothing.
        init(preference: String?) {
            switch preference { case "Minimize": self = .minimize; case "None", "No Action": self = .none; default: self = .zoom }
        }
    }
    var titleBarPreference: () -> String? = { UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") }
    var performTitleBar: (TitleBarAction, NSWindow) -> Void = OrganizerScreen.perform
    /// What the system's title bar does for each answer: the window's own zoom (and back) and minimize.
    static func perform(_ action: TitleBarAction, _ window: NSWindow) {
        switch action { case .zoom: window.performZoom(nil); case .minimize: window.miniaturize(nil); case .none: break }
    }
    var dragWindow: (NSWindow, NSEvent) -> Void = { window, event in window.performDrag(with: event) }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard point.y < Self.barHeight, let window else { super.mouseDown(with: event); return }
        if event.clickCount == 2 { performTitleBar(TitleBarAction(preference: titleBarPreference()), window) }
        else if event.clickCount == 1 { dragWindow(window, event) }
    }

    /// The column's N also with the focus on the calendar or the date; ⇥ and ⇧⇥ go round the date, the list and the calendar. AppKit fixes its own order when the window opens, before the tasks
    /// are there, and never found them. A row being edited keeps its own round.
    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard event.keyCode == 48, flags.isSubset(of: .shift), let from = window?.firstResponder as? NSView, let next = keyStop(after: from, by: flags == .shift ? -1 : 1) else {
            if !column.takesKey(event) { super.keyDown(with: event) }
            return
        }
        window?.makeFirstResponder(next)
        if next !== planner.firstFocus { next.scrollToVisible(next.bounds) }
    }
    private func keyStop(after view: NSView, by step: Int) -> NSView? {
        let stops = ([title, notice] as [NSView]).filter { !$0.isHidden } + (column.isHidden ? [] : column.keyStops) + (planner.isHidden ? [] : [planner.composeTitleField].compactMap { $0 } + planner.keyStops)
        let at = column.keyStop(of: view) ?? view
        return stops.firstIndex { $0 === at }.map { stops[($0 + step + stops.count) % stops.count] }
    }

    override func accessibilityChildren() -> [Any]? { [title, notice, views, column, planner, detailBox, reconnectBox].filter { !$0.isHidden } }
}
