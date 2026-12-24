import AppKit

/// One task: circle, title (two lines at most), «project · origin» under it and its date at the right. ▶ and «⋯» show on
/// hover beside the second line, so nothing moves. Done tasks are dimmed, never struck through. This file holds what a row
/// is and how it looks; `TaskRowInput` the mouse, the keys and its menu; `TaskRowEditor` the editing in place.
public final class TaskRowView: NSView {
    public private(set) var item: TaskItem
    var onComplete: (String) -> Void = { _ in }
    var onEdit: (String, [TaskChange]) -> Void = { _, _ in }
    var onStart: (String) -> Void = { _ in }
    var onKeepMine: (String) -> Void = { _ in }
    /// «Abrir»: the link saved with the task.
    var onOpenLink: (String) -> Void = { _ in }
    var onResize: () -> Void = {}
    var onMove: (Int) -> Void = { _ in }
    /// A click (no drag): its detail card, or this task for the gap being filled.
    var onClick: () -> Void = {}
    /// Esc on the row: true when it closed something.
    var onEscape: () -> Bool = { false }
    var onFocus: () -> Void = {}
    /// Runs what takes this task out of the open ones; with the keyboard on it, the next one takes the keyboard at once.
    var onAnswer: (() -> Void) -> Void = { $0() }
    var onPlan: (() -> Void)?
    /// Blocks the task can join: the keyboard and VoiceOver way of dropping the row on one. Empty hides «Añadir a un bloque».
    var blockOptions: () -> [TaskBlockOption] = { [] }
    var onAddToBlock: (String) -> Void = { _ in }
    /// Whether the task's origin can keep a date.
    var keepsDates: () -> Bool = { true }

    /// Everything a row shows besides its task.
    struct Look: Equatable {
        var children: [TaskItem] = []
        var state: TaskRowState?
        /// The task of the block in progress.
        var active = false
        /// Listed under «Hoy»: it says only its hour.
        var underToday = false
        /// «Universidad · Todoist».
        var meta: [String] = []
        var project: TaskProject?
        /// A task of the day's list that is not loaded: dimmed, nothing to complete, edit, start or drag.
        var placeholder = false
        /// A block's session is open: ▶ becomes ⇄ «Cambiar a esta tarea» (no second session).
        var switching = false
        /// A gap of the day is being filled: a click puts the task there, and ▶ and «⋯» stay away.
        var filling = false
        /// The suggestion: filled with the colour of this hour, with its reason instead of the meta line.
        var highlight: Highlight?
    }
    struct Highlight: Equatable { var hour: Double, reason: String }
    private(set) var look = Look()

    let style: TaskStyle, calendar: Calendar
    private(set) var today: Date
    /// Each update of the list brings its instant. The next day «hoy» is no longer today, with the same task and the same look; the
    /// list asks the calendar once for all its rows.
    func follow(_ today: Date, sameDay: Bool) { self.today = today; if !sameDay { rebuild() } }
    private(set) var checkbox: TaskButton!
    let dateButton: TaskButton
    /// ▶ and «⋯», made on the first hover or focus: most rows of a long list never need them.
    private var hoverButtons: (play: TaskButton, more: TaskButton)?
    var playButton: TaskButton { makeHoverButtons().play }
    var moreButton: TaskButton { makeHoverButtons().more }
    private(set) var keepButton: TaskButton?
    private(set) var openButton: TaskButton?
    private(set) var childBoxes: [TaskButton] = []
    var editor: TaskRowEditor?
    var dragStart: NSPoint?
    /// Hover that came from the pointer, so a stale one can be checked against it.
    var pointerInside = false
    var hovered = false { didSet { if hovered != oldValue { hoverChanged() } } }
    /// While the list scrolls, rows pass under a still pointer: none shows its hover until the scroll settles.
    var hoverSuspended = false { didSet { if hoverSuspended != oldValue { hoverChanged() } } }
    var showsHover: Bool { hovered && !hoverSuspended }
    private lazy var feedback = ControlFeedback(self, scales: false, tracks: false)
    /// The pointer in window coordinates; nil when unknown (the checks drive hover with their own events).
    static var pointer: (NSWindow) -> NSPoint? = { $0.mouseLocationOutsideOfEventStream }

    init(item: TaskItem, today: Date, calendar: Calendar, style: TaskStyle) {
        self.item = item; self.today = today; self.calendar = calendar; self.style = style
        dateButton = TaskButton(.date, label: "", style: style) {}
        super.init(frame: NSRect(x: 0, y: 0, width: 304, height: 56))
        // All content fits inside the row, so AppKit skips the whole subtree of one scrolled past the viewport.
        clipsToBounds = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
        checkbox = TaskButton(.checkbox(done: false, small: false), label: "", style: style) { [weak self] in self?.toggleComplete() }
        dateButton.handler = { [weak self] in self?.showDates() }
        addSubview(checkbox); addSubview(dateButton)
        rebuild()
    }
    required init?(coder: NSCoder) { fatalError() }
    public override var isFlipped: Bool { true }

    func configure(item: TaskItem, look: Look) {
        guard item != self.item || look != self.look else { return }
        self.item = item; self.look = look
        rebuild()
    }

    // MARK: Layout

    static let leading: CGFloat = 12, trailing: CGFloat = 8, padding: CGFloat = 6, radius: CGFloat = 12
    static let circle: CGFloat = 22, textX: CGFloat = 12 + 22 + 13
    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .medium), titleLine: CGFloat = 20
    /// Where the title's first line stands, from the top of its line box.
    static let titleBaseline = (titleLine - titleFont.ascender + titleFont.descender - titleFont.leading) / 2 + NSLayoutManager().defaultBaselineOffset(for: titleFont)
    static let metaFont = NSFont.systemFont(ofSize: 13), metaLine: CGFloat = 17
    static let childHeight: CGFloat = 26, stateHeight: CGFloat = 20

    /// «hoy», «del viernes»; «ahora» for the task being worked on; nil without a date.
    var dateText: String? {
        if look.highlight != nil || look.placeholder { return nil }
        if look.active { return "ahora" }
        return item.completed ? nil : item.due.map { TaskText.when($0, today: today, calendar: calendar) }
    }
    /// What of it is seen: VoiceOver and the menus always say it whole.
    var shownDate: String? {
        guard look.underToday, !look.active, let dateText, dateText.hasPrefix("hoy") else { return dateText }
        let hour = dateText.dropFirst(4); return hour.isEmpty ? nil : String(hour)
    }
    private var dateColor: NSColor {
        if look.active { return style.active }
        let key = TaskText.dayKey(today, calendar), date = item.due?.date ?? "9999"
        return date < key ? style.overdue : date == key ? style.dueToday : style.muted
    }
    private var dateFont: NSFont { style.font(13, dateColor == style.muted ? .regular : .semibold) }
    /// The room of the date; a task without one keeps the calendar's place, shown on hover.
    private(set) var dateWidth: CGFloat = 0
    private var canDate: Bool { !item.completed && !look.placeholder && look.highlight == nil }
    var textWidth: CGFloat { max(20, wholeWidth - (dateWidth > 0 ? dateWidth + 10 : 0)) }
    /// Only the title's first line shares its room with the date.
    private var wholeWidth: CGFloat { max(20, bounds.width - Self.textX - Self.trailing) }
    /// The title in two lines at most; the second ends in «…».
    var titleLines: [String] {
        let lines = TaskText.wrap(item.title, width: textWidth, rest: wholeWidth, font: Self.titleFont)
        return lines.count > 2 ? [lines[0], lines.dropFirst().joined(separator: " ")] : lines.isEmpty ? [item.title] : lines
    }
    var metaText: String { look.highlight?.reason ?? look.meta.joined(separator: " · ") }
    var titleHeight: CGFloat { CGFloat(titleLines.count) * Self.titleLine }
    var topHeight: CGFloat { titleHeight + (metaText.isEmpty ? 0 : Self.metaLine) }
    var childrenHeight: CGFloat { look.children.isEmpty ? 0 : 4 + CGFloat(look.children.count) * Self.childHeight }
    /// The state line; a conflict's «Quedarme con esta» goes below it.
    var stateBlockHeight: CGFloat { look.state == nil ? 0 : Self.stateHeight + (look.state == .conflict ? 28 : 0) }
    var preferredHeight: CGFloat { editor?.height ?? 2 * Self.padding + topHeight + childrenHeight + stateBlockHeight }

    private var focused: Bool { window?.firstResponder === self }
    var showsMore: Bool { !look.placeholder && !look.filling && editor == nil && (showsHover || focused) }
    var showsPlay: Bool { showsMore && !item.completed && !look.active }

    static let openWidth: CGFloat = 50
    /// The second line ends in «…» before «Abrir», ▶ and «⋯», never under them.
    var metaWidth: CGFloat {
        let room = bounds.width - Self.trailing - Self.textX - (showsPlay ? 58 : showsMore ? 30 : 0)
        return openButton == nil ? room : min(style.width(metaText, Self.metaFont) + 1, room - Self.openWidth - 5)
    }

    private func rebuild() {
        for view in childBoxes + [keepButton, openButton].compactMap({ $0 }) { view.removeFromSuperview() }
        childBoxes = []; keepButton = nil; openButton = nil
        let title = item.title, tint = highlightInk, choice = look.filling ? "Poner «\(title)» en el hueco" : nil
        dateWidth = !canDate ? 0 : shownDate.map { style.width($0, dateFont) } ?? 22
        checkbox.changes { checkbox.answers = look.filling; checkbox.kind = .checkbox(done: item.completed, small: false); checkbox.tint = tint }
        checkbox.setAccessibilityLabel(choice ?? (item.completed ? "Marcar como pendiente «\(title)»" : "Completar «\(title)»"))
        checkbox.isHidden = look.placeholder || editor != nil
        if let hoverButtons { name(hoverButtons) }
        dateButton.changes { dateButton.answers = look.filling; dateButton.title = shownDate ?? ""; dateButton.tint = dateColor }
        dateButton.setAccessibilityLabel(choice ?? (item.due == nil ? "Poner fecha a «\(title)»" : "Cambiar la fecha de «\(title)», \(dateText ?? "")"))
        for child in look.placeholder ? [] : look.children {
            let box = TaskButton(.checkbox(done: child.completed, small: true),
                                 label: choice ?? (child.completed ? "Marcar como pendiente «\(child.title)»" : "Completar «\(child.title)»"), style: style) { [weak self] in
                if self?.look.filling == true { self?.choose(); return }
                child.completed ? self?.onEdit(child.id, [.uncomplete]) : self?.onComplete(child.id)
            }
            box.answers = look.filling; box.isHidden = editor != nil; box.tint = tint
            addSubview(box); childBoxes.append(box)
        }
        if look.state == .conflict {
            let button = TaskButton(.text, title: "Quedarme con esta", label: "Quedarme con esta", style: style) { [weak self] in
                guard let self else { return }; onKeepMine(item.id)
            }
            addSubview(button); keepButton = button
        }
        // On the second line, after the project: it costs no height and is there only when there is something to open.
        if let link = item.link, !metaText.isEmpty, !look.placeholder, !look.filling {
            let button = TaskButton(.open, title: "Abrir", label: "Abrir \(TaskLink.name(link)), de «\(title)»", style: style) { [weak self] in
                guard let self else { return }; onOpenLink(item.id)
            }
            button.toolTip = TaskLink.name(link); button.tint = tint; button.isHidden = editor != nil
            addSubview(button); openButton = button
        }
        toolTip = title
        setAccessibilityElement(true); setAccessibilityRole(.group)
        setAccessibilityLabel(TaskText.accessibility(item, children: look.children, state: look.state, today: today, calendar: calendar,
                                                  meta: look.highlight.map { [$0.reason] } ?? look.meta, active: look.active))
        frame.size.height = preferredHeight
        refreshControls()
    }

    private func makeHoverButtons() -> (play: TaskButton, more: TaskButton) {
        if let hoverButtons { return hoverButtons }
        let made = (play: TaskButton(.play, label: "", style: style) { [weak self] in self?.start() }, more: TaskButton(.more, label: "", style: style) { [weak self] in self?.showActions() })
        made.more.toolTip = "Fecha, prioridad, Algún día, eliminar…"
        hoverButtons = made
        name(made)
        // Under the date, which reaches 3 pt into them: a press on its edge never starts the task.
        for button in [made.play, made.more] { addSubview(button, positioned: .below, relativeTo: dateButton) }
        refreshControls()
        return made
    }
    private func name(_ buttons: (play: TaskButton, more: TaskButton)) {
        buttons.play.kind = look.switching ? .switchTask : .play
        buttons.play.setAccessibilityLabel(look.switching ? "Cambiar a «\(item.title)» en el bloque en curso" : "Empezar «\(item.title)»")
        buttons.play.toolTip = look.switching ? "Cambiar a esta tarea (el bloque en curso sigue; no empieza otra sesión)" : "Hacer ahora (crea su bloque desde ya)"
        buttons.more.setAccessibilityLabel("Acciones de «\(item.title)»")
    }

    private func hoverChanged() { feedback.hover(showsHover); refreshControls() }
    /// What shows on hover or focus; it never changes the row's height, so nothing moves under the pointer.
    func refreshControls() {
        if showsMore, hoverButtons == nil { _ = makeHoverButtons(); return }
        hoverButtons?.play.isHidden = !showsPlay; hoverButtons?.more.isHidden = !showsMore
        dateButton.isHidden = !canDate || editor != nil || (shownDate == nil && !showsMore)
        dateButton.lively = showsMore; openButton?.lively = showsMore
        needsLayout = true; needsDisplay = true
    }

    public override func layout() {
        super.layout()
        let right = bounds.width - Self.trailing
        checkbox.frame = NSRect(x: Self.leading - 4, y: Self.padding - 4, width: Self.circle + 8, height: Self.circle + 8)
        // Its words stand where the title's do, and in the same place with the bezel (which insets them 6 pt) and without it: the pointer
        // moves nothing. With no date yet, its symbol keeps clear of ▶.
        let baseline = dateButton.firstBaselineOffsetFromTop + (24 - dateButton.intrinsicContentSize.height) / 2  // Without its bezel it is shorter, in the middle.
        let stand = shownDate == nil ? -5 : ((Self.titleBaseline - baseline) * 2).rounded() / 2
        dateButton.frame = NSRect(x: right - dateWidth - (showsMore ? 6 : 12), y: Self.padding + stand, width: dateWidth + 12, height: 24)
        let lower = Self.padding + titleHeight + Self.metaLine / 2 + 2.5
        hoverButtons?.play.frame = NSRect(x: right - 24, y: lower - 12, width: 24, height: 24)
        hoverButtons?.more.frame = NSRect(x: right - (showsPlay ? 52 : 24), y: lower - 12, width: 24, height: 24)
        for (index, box) in childBoxes.enumerated() {
            box.frame = NSRect(x: Self.textX - 4, y: Self.padding + topHeight + 4 + CGFloat(index) * Self.childHeight, width: 26, height: Self.childHeight)
        }
        openButton?.frame = NSRect(x: Self.textX + metaWidth + 5, y: Self.padding + titleHeight - 3, width: Self.openWidth, height: Self.metaLine + 6)
        keepButton?.frame = NSRect(x: Self.textX - 2, y: Self.padding + topHeight + childrenHeight + Self.stateHeight, width: keepButton.map { style.width($0.title, style.font(12, .medium)) + 24 } ?? 0, height: 24)
        editor?.layout(in: bounds.width)
    }

    // MARK: Drawing

    private var highlightFill: NSColor? { look.highlight.map { style.hour($0.hour) } }
    private var highlightInk: NSColor? { look.highlight.map { style.inkOnHour($0.hour) } }

    public override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(continuousRect: bounds, radius: Self.radius)
        if let editor { editor.draw(in: shape); return }
        if let fill = highlightFill { fill.setFill(); shape.fill(); feedback.fill(shape) }
        else { style.hover.withAlphaComponent(feedback.amount).setFill(); shape.fill() }
        let right = bounds.width - Self.trailing, dim = item.completed || look.placeholder
        let ink = highlightInk ?? (dim ? style.muted : style.foreground), quiet = highlightInk ?? style.muted
        for (index, line) in titleLines.enumerated() {
            style.line(line, x: Self.textX, top: Self.padding + CGFloat(index) * Self.titleLine, width: index == 0 ? textWidth : wholeWidth, height: Self.titleLine, font: Self.titleFont, color: ink)
        }
        style.line(metaText, x: Self.textX, top: Self.padding + titleHeight, width: metaWidth, height: Self.metaLine, font: Self.metaFont, color: quiet)
        for (index, child) in look.children.enumerated() {
            let x = Self.textX + 27
            style.line(child.title, x: x, top: Self.padding + topHeight + 4 + CGFloat(index) * Self.childHeight, width: right - x, height: Self.childHeight,
                       font: style.font(14), color: child.completed ? quiet : ink)
        }
        if let state = look.state {
            style.line(TaskText.state(state, origin: item.origin), x: Self.textX, top: Self.padding + topHeight + childrenHeight + 2, width: right - Self.textX,
                       height: 16, font: style.font(12), color: highlightInk ?? (state == .pending ? style.muted : style.danger))
        }
        if focused { KeyboardFocus.outline(bounds, radius: Self.radius) }
    }
}
