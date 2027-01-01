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
    /// «Asignarme», and its page in its board, on a row of nobody's.
    var onTake: (String) -> Void = { _ in }, onOpen: (String) -> Void = { _ in }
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
    var onPause: () -> Void = {}
    /// «En curso» and «Siguiente», from its menu.
    var onPlace: (TaskBucket) -> Void = { _ in }
    /// ← and →: the column of the board at that side.
    var onLane: (Int) -> Void = { _ in }
    /// «42:10», of the block in progress.
    var clock = "" { didSet { if clock != oldValue, look.clock { setNeedsDisplay(clockRect) } } }
    /// Whether the task's origin can keep a date.
    var keepsDates: () -> Bool = { true }
    var places: (TaskItem) -> [TaskPlace] = { _ in [] }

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
        /// A block is being composed: square checkbox marks/unmarks the task, ▶ and «⋯» stay away.
        var filling = false
        /// Checked for the block being composed.
        var picked = false
        /// Hour colour of the block being composed (for the checked card border & tint).
        var pickedHour: Double?
        /// Suggestion reason kept on the meta line even after the first task is checked (when `highlight` turns off).
        var reason: String?
        /// The suggestion: filled with the colour of this hour, with its reason instead of the meta line.
        var highlight: Highlight?
        /// Words on the ground, without a card: his list and his board. `bucket`: where it stands, the colour of its circle.
        var plain = false, bucket: TaskBucket?
        /// Minutes worked on it so far.
        var worked: Int?
        /// The one in progress says its time and stops here (on the board, where its block is not in sight).
        var clock = false, paused = false
        /// Nobody's: its project's logo where his have the circle, the whole title, and «Asignarme».
        var free = false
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
    private(set) var takeButton: TaskButton?, pauseButton: TaskButton?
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

    static let leading: CGFloat = 12, trailing: CGFloat = 12, padding: CGFloat = 9, radius: CGFloat = 12
    static let circle: CGFloat = 22, textX: CGFloat = 12 + 22 + 12
    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .medium), titleLine: CGFloat = 20
    /// Where the title's first line stands, from the top of its line box.
    static let titleBaseline = (titleLine - titleFont.ascender + titleFont.descender - titleFont.leading) / 2 + NSLayoutManager().defaultBaselineOffset(for: titleFont)
    static let metaGap: CGFloat = 6, metaFont = NSFont.systemFont(ofSize: 13), metaLine: CGFloat = 18
    static let projectIconSize: CGFloat = 14, originSize: CGFloat = 15
    static let clockHeight: CGFloat = 50, clockFont = NSFont.monospacedDigitSystemFont(ofSize: 36, weight: .bold)
    private var clockRect: NSRect { NSRect(x: Self.leading, y: metaTop + Self.metaLine + 6, width: max(0, bounds.width - 2 * Self.leading), height: Self.clockHeight - 6) }
    /// «P1», before the project.
    private var priorityText: String? { look.plain && (1...3).contains(item.priority) && look.highlight == nil ? "P\(item.priority)" : nil }
    var metaX: CGFloat { Self.textX + (priorityText.map { style.width($0, style.font(13, .bold)) + 7 } ?? 0) }
    static let childHeight: CGFloat = 26, stateHeight: CGFloat = 20

    /// «hoy», «del viernes»; «ahora» for the task being worked on; nil without a date.
    var dateText: String? {
        if look.highlight != nil || look.placeholder { return nil }
        if look.active { return "ahora" }
        if item.completed { return nil }
        if let due = item.due { return deadlined ? TaskText.deadline(due, today: today, calendar: calendar) : TaskText.when(due, today: today, calendar: calendar) }
        return look.plain ? item.deadline.map { TaskText.deadline(TaskDue(date: $0), today: today, calendar: calendar) } : nil
    }
    /// Among what can be done now its day ahead is when it is due.
    private var deadlined: Bool { look.bucket.map { [.next, .doing].contains($0) } ?? false && item.due.map { $0.date > TaskText.dayKey(today, calendar) } ?? false }
    /// What of it is seen: VoiceOver and the menus always say it whole.
    var shownDate: String? {
        if look.clock { return nil }
        guard look.underToday, !look.active, let dateText, dateText.hasPrefix("hoy") else { return dateText }
        let hour = dateText.dropFirst(4); return hour.isEmpty ? nil : String(hour)
    }
    private var dateColor: NSColor {
        if let highlightInk { return highlightInk }
        if look.active { return style.active }
        let key = TaskText.dayKey(today, calendar), date = item.due?.date ?? item.deadline ?? "9999"
        return date < key ? style.overdue : date == key ? style.dueToday : style.muted
    }
    private var dateFont: NSFont { style.font(13, dateColor == style.muted ? .regular : .semibold) }
    /// The room of the date; a task without one keeps the calendar's place, shown on hover.
    private(set) var dateWidth: CGFloat = 0
    private var canDate: Bool { !item.completed && !look.placeholder && look.highlight == nil && !look.free }
    private var showsOriginBadge: Bool { !look.placeholder && look.highlight == nil && !look.free && !look.plain }
    private var originRoom: CGFloat { showsOriginBadge ? Self.originSize + 6 : 0 }
    private var projectLabel: String { look.project?.name ?? item.project }
    /// The title gets the card's full width; the date lives on the footer line beside the origin logo.
    var textWidth: CGFloat { wholeWidth }
    private var wholeWidth: CGFloat { max(20, bounds.width - Self.textX - Self.trailing) }
    /// The title in two lines at most; the second ends in «…».
    var titleLines: [String] {
        let lines = TaskText.wrap(item.title, width: textWidth, rest: wholeWidth, font: Self.titleFont)
        // Nobody's is read to decide: a line more.
        let most = look.free ? 3 : 2
        return lines.count > most ? Array(lines.prefix(most - 1)) + [lines.dropFirst(most - 1).joined(separator: " ")] : lines.isEmpty ? [item.title] : lines
    }
    var metaText: String {
        if let reason = look.highlight?.reason ?? look.reason { return reason }
        if look.plain {
            let place = projectLabel.isEmpty ? look.placeholder ? "sin cargar" : TaskText.origin(item.origin) : projectLabel
            return [place, look.worked.map { $0 >= 60 ? "\($0 / 60) h" + ($0 % 60 == 0 ? "" : " \($0 % 60)") : "\($0) min" }].compactMap { $0 }.joined(separator: " · ")
        }
        if look.free, let due = item.due.map({ TaskText.when($0, today: today, calendar: calendar) }) { return [projectLabel, due].filter { !$0.isEmpty }.joined(separator: " · ") }
        if !projectLabel.isEmpty { return projectLabel }
        if look.placeholder { return "sin cargar" }
        return TaskText.origin(item.origin)
    }
    var titleHeight: CGFloat { CGFloat(titleLines.count) * Self.titleLine }
    private var metaTop: CGFloat { Self.padding + titleHeight + Self.metaGap }
    var topHeight: CGFloat { titleHeight + Self.metaGap + Self.metaLine + (look.clock ? Self.clockHeight : 0) }
    var childrenHeight: CGFloat { look.children.isEmpty ? 0 : 4 + CGFloat(look.children.count) * Self.childHeight }
    /// The state line; a conflict's «Quedarme con esta» goes below it.
    var stateBlockHeight: CGFloat { look.state == nil ? 0 : Self.stateHeight + (look.state == .conflict ? 28 : 0) }
    var preferredHeight: CGFloat { editor?.height ?? 2 * Self.padding + topHeight + childrenHeight + stateBlockHeight }

    private var focused: Bool { window?.firstResponder === self }
    var showsMore: Bool { !look.placeholder && !look.filling && !look.free && editor == nil && (showsHover || focused) }
    var showsPlay: Bool { showsMore && !item.completed && !look.active }

    static let openWidth: CGFloat = 50
    /// The footer's left text ends in «…» before «Abrir», the date and the origin logo (and never under ▶ / «⋯»).
    var metaWidth: CGFloat {
        let right = bounds.width - Self.trailing
        let dateTaken: CGFloat = canDate && (shownDate != nil || showsMore) ? dateWidth + 10 : 0
        let footerLimit = right - originRoom - dateTaken
        if let takeButton { return max(0, right - takeButton.fittingWidth - 8 - metaX) }
        let hoverLimit = showsPlay ? right - 56 : showsMore ? right - 28 : right
        let room = max(0, min(footerLimit, hoverLimit) - metaX)
        return openButton == nil ? room : max(0, min(style.width(metaText, Self.metaFont) + 1, room - Self.openWidth - 5))
    }

    private func rebuild() {
        for view in childBoxes + [keepButton, openButton, takeButton, pauseButton].compactMap({ $0 }) { view.removeFromSuperview() }
        childBoxes = []; keepButton = nil; openButton = nil; takeButton = nil; pauseButton = nil
        let title = item.title, tint = highlightInk, pickTint = look.pickedHour.map(style.hour)
        dateWidth = !canDate ? 0 : shownDate.map { style.width($0, dateFont) } ?? 22
        if look.filling {
            checkbox.changes { checkbox.answers = false; checkbox.kind = .pick(look.picked); checkbox.tint = tint ?? (look.picked ? pickTint : nil) }
            let place = projectLabel.isEmpty ? "" : ", " + projectLabel
            checkbox.setAccessibilityLabel("\(title)\(place)")
            checkbox.setAccessibilityHelp(look.picked ? "En el bloque" : "Se añadirá al bloque")
        } else {
            checkbox.changes { checkbox.answers = false; checkbox.kind = .checkbox(done: item.completed, small: false); checkbox.tint = tint ?? (item.completed ? nil : look.bucket.map(style.bucket)) }
            checkbox.setAccessibilityLabel(item.completed ? "Marcar como pendiente «\(title)»" : "Completar «\(title)»")
            checkbox.setAccessibilityHelp(nil)
        }
        checkbox.isHidden = look.placeholder || editor != nil || look.free
        if let hoverButtons { name(hoverButtons) }
        let choice = look.filling ? (look.picked ? "Quitar «\(title)» del bloque" : "Añadir «\(title)» al bloque") : nil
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
        if look.clock {
            let button = TaskButton(.pause, title: look.paused ? "Seguir" : "Pausar", label: look.paused ? "Seguir con el bloque" : "Pausar el bloque", style: style) { [weak self] in self?.onPause() }
            button.isHidden = editor != nil
            addSubview(button); pauseButton = button
        }
        if look.free {
            let button = TaskButton(.take(whole: false), title: "Asignarme", label: "Asignarme «\(title)»", style: style) { [weak self] in self?.take() }
            addSubview(button); takeButton = button
        }
        // On the second line, after the project: it costs no height and is there only when there is something to open.
        if let link = item.link, !metaText.isEmpty, !look.placeholder, !look.filling, !look.free {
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
        buttons.play.setAccessibilityLabel(look.switching ? "Cambiar a «\(item.title)» en el bloque en curso" : "Preparar un bloque con «\(item.title)»")
        buttons.play.toolTip = look.switching ? "Cambiar a esta tarea dentro del bloque en curso" : "Preparar bloque con esta tarea"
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
        let upper = Self.padding + Self.titleLine / 2
        hoverButtons?.play.frame = NSRect(x: right - 24, y: (upper - 12).rounded(), width: 24, height: 24)
        hoverButtons?.more.frame = NSRect(x: right - (showsPlay ? 52 : 24), y: (upper - 12).rounded(), width: 24, height: 24)
        // Date sits on the footer line right beside the origin logo; its words stay put with or without the hover bezel.
        let dateRight = right - originRoom
        dateButton.frame = NSRect(x: dateRight - dateWidth - (showsMore ? 6 : 12), y: (metaTop + (Self.metaLine - 24) / 2).rounded(), width: dateWidth + 12, height: 24)
        for (index, box) in childBoxes.enumerated() {
            box.frame = NSRect(x: Self.textX - 4, y: Self.padding + topHeight + 4 + CGFloat(index) * Self.childHeight, width: 26, height: Self.childHeight)
        }
        if let pauseButton { let width = pauseButton.fittingWidth + 28; pauseButton.frame = NSRect(x: right - width, y: (clockRect.midY - 14).rounded(), width: width, height: 28) }
        openButton?.frame = NSRect(x: metaX + metaWidth + 5, y: metaTop - 3, width: Self.openWidth, height: Self.metaLine + 6)
        if let takeButton { let width = takeButton.fittingWidth; takeButton.frame = NSRect(x: right - width + 4, y: (metaTop + (Self.metaLine - 22) / 2).rounded(), width: width, height: 22) }
        keepButton?.frame = NSRect(x: Self.textX - 2, y: Self.padding + topHeight + childrenHeight + Self.stateHeight, width: keepButton.map { style.width($0.title, style.font(12, .medium)) + 24 } ?? 0, height: 24)
        editor?.layout(in: bounds.width)
    }

    // MARK: Drawing

    /// The task in progress, filled: the one thing of the list with a colour behind.
    private var lit: Bool { look.plain && look.active && !look.filling && !item.completed }
    private var highlightFill: NSColor? { look.highlight.map { style.hour($0.hour) } ?? (lit ? style.doing : nil) }
    private var highlightInk: NSColor? { look.highlight.map { style.inkOnHour($0.hour) } ?? (lit ? Theme.black : nil) }

    public override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(continuousRect: bounds, radius: Self.radius)
        if let editor { editor.draw(in: shape); return }
        if let fill = highlightFill { fill.setFill(); shape.fill(); feedback.fill(shape) }
        else if look.picked, let hourColor = look.pickedHour.map(style.hour) {
            style.card.setFill(); shape.fill()
            hourColor.withAlphaComponent(0.16).setFill(); shape.fill()
            if feedback.amount > 0 { style.cardHover.withAlphaComponent(feedback.amount * 0.6).setFill(); shape.fill() }
            let ring = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: Self.radius - 0.5)
            ring.lineWidth = 1; hourColor.setStroke(); ring.stroke()
        } else if look.plain {
            if feedback.amount > 0 { style.card.withAlphaComponent(feedback.amount).setFill(); shape.fill() }
        } else {
            style.card.setFill(); shape.fill()
            if feedback.amount > 0 { style.cardHover.withAlphaComponent(feedback.amount).setFill(); shape.fill() }
            let ring = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: Self.radius - 0.5)
            ring.lineWidth = 1; style.cardBorder.withAlphaComponent(0.6).setStroke(); ring.stroke()
        }
        let right = bounds.width - Self.trailing, dim = item.completed || look.placeholder
        let ink = highlightInk ?? (dim ? style.muted : style.foreground), quiet = highlightInk ?? style.muted
        let line0Width = showsMore ? max(20, wholeWidth - (showsPlay ? 60 : 32)) : wholeWidth
        for (index, line) in titleLines.enumerated() {
            style.line(line, x: Self.textX, top: Self.padding + CGFloat(index) * Self.titleLine, width: index == 0 ? line0Width : wholeWidth, height: Self.titleLine, font: Self.titleFont, color: ink)
        }
        if showsMore, highlightFill == nil {
            let pillWidth: CGFloat = showsPlay ? 58 : 30
            let pill = NSBezierPath(continuousRect: NSRect(x: right - pillWidth + 3, y: (Self.padding + Self.titleLine / 2 - 13).rounded(), width: pillWidth, height: 26), radius: 8)
            style.cardHover.withAlphaComponent(0.95).setFill(); pill.fill()
        }
        if look.highlight == nil, !look.plain, !projectLabel.isEmpty {
            let iconRect = look.free ? NSRect(x: Self.leading, y: Self.padding - 1, width: Self.circle, height: Self.circle) : NSRect(x: Self.leading + (Self.circle - Self.projectIconSize) / 2, y: metaTop + (Self.metaLine - Self.projectIconSize) / 2, width: Self.projectIconSize, height: Self.projectIconSize)
            drawProjectIcon(in: iconRect, quiet: quiet)
        }
        if let priorityText {
            let color = highlightInk ?? (item.priority == 1 && !dim ? style.foreground : style.muted)
            style.line(priorityText, x: Self.textX, top: metaTop, width: metaX - Self.textX, height: Self.metaLine, font: style.font(13, item.priority == 3 ? .medium : .bold), color: color)
        }
        if let pauseButton, !pauseButton.isHidden { Theme.black.setFill(); NSBezierPath(roundedRect: pauseButton.frame, xRadius: 14, yRadius: 14).fill() }
        if look.clock { style.line(clock, x: clockRect.minX, top: clockRect.minY, width: clockRect.width, height: clockRect.height, font: Self.clockFont, color: quiet) }
        style.line(metaText, x: metaX, top: metaTop, width: metaWidth, height: Self.metaLine, font: Self.metaFont, color: quiet)
        if showsOriginBadge {
            let badgeRect = NSRect(x: right - Self.originSize, y: metaTop + (Self.metaLine - Self.originSize) / 2, width: Self.originSize, height: Self.originSize)
            drawOriginBadge(in: badgeRect)
        }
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

    private func drawProjectIcon(in rect: NSRect, quiet: NSColor) {
        if let project = look.project {
            project.draw(in: rect, radius: rect.width / 4)
            return
        }
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .regular).applying(.init(paletteColors: [quiet]))
        if let icon = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            let size = icon.size
            icon.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
        }
    }

    private func drawOriginBadge(in rect: NSRect) {
        let shape = NSBezierPath(continuousRect: rect, radius: 3.5)
        switch item.origin {
        case .todoist:
            style.origin(.todoist).setFill(); shape.fill()
            let checks = NSBezierPath(); checks.lineWidth = 1.3; checks.lineCapStyle = .round; checks.lineJoinStyle = .round
            for row in 0..<3 {
                let dy = CGFloat(row) * rect.height * 0.22
                checks.move(to: NSPoint(x: rect.minX + rect.width * 0.16, y: rect.minY + rect.height * 0.29 + dy))
                checks.line(to: NSPoint(x: rect.minX + rect.width * 0.36, y: rect.minY + rect.height * 0.41 + dy))
                checks.line(to: NSPoint(x: rect.minX + rect.width * 0.80, y: rect.minY + rect.height * 0.17 + dy))
            }
            style.badgeInk.setStroke(); checks.stroke()
        case .notion:
            style.cardHover.setFill(); shape.fill()
            let ring = NSBezierPath(continuousRect: rect.insetBy(dx: 0.5, dy: 0.5), radius: 3)
            ring.lineWidth = 1; style.origin(item.origin).setStroke(); ring.stroke()
            let font = NSFont(name: "Georgia-Bold", size: 10) ?? style.font(10, .bold)
            style.line("N", x: rect.minX, top: rect.minY, width: rect.width, height: rect.height, font: font, color: style.foreground, alignment: .center)
        case .reminders:
            style.origin(.reminders).setFill(); shape.fill()
            style.badgeInk.setFill(); style.badgeInk.setStroke()
            let lines = NSBezierPath(); lines.lineWidth = 1.3; lines.lineCapStyle = .round
            for row in 0..<3 {
                let y = rect.minY + rect.height * (0.27 + CGFloat(row) * 0.23)
                NSBezierPath(ovalIn: NSRect(x: rect.minX + rect.width * 0.18, y: y - 1, width: 2, height: 2)).fill()
                lines.move(to: NSPoint(x: rect.minX + rect.width * 0.38, y: y))
                lines.line(to: NSPoint(x: rect.minX + rect.width * 0.80, y: y))
            }
            lines.stroke()
        }
    }
}
