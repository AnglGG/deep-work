import AppKit

/// One task as TaskRow.dc.html draws it: checkbox, title, the origin's dot with «origin · project · time · note»,
/// the estimate with «EN CURSO» or «aplazada N veces» under it, ▶ on hover and the subtasks inside. Done
/// tasks are dimmed, never struck through.
public final class TaskRowView: NSView, NSDraggingSource, NSTextFieldDelegate, PointerCursor {
    public private(set) var item: TaskItem
    /// ⌘K: padding 8 and no checkbox (TaskRow.dc.html `compact`).
    public let compact: Bool
    public var onComplete: (String) -> Void = { _ in }
    public var onEdit: (String, [TaskChange]) -> Void = { _, _ in }
    /// Task id and its estimate in minutes (nil: the composition picks the duration).
    public var onStart: (String, Int?) -> Void = { _, _ in }
    public var onKeepMine: (String) -> Void = { _ in }
    var onResize: () -> Void = {}
    var onMove: (Int) -> Void = { _ in }
    /// A click (no drag) on the card: its detail card beside the column.
    var onShowDetail: () -> Void = {}
    /// Esc on the row: true when it closed the detail card.
    var onDismissDetail: () -> Bool = { false }

    private(set) var children: [TaskItem] = []
    private(set) var state: TaskRowState?
    /// The task of the block in progress.
    private(set) var active = false
    /// «Todoist · Personal · del jueves».
    private(set) var meta: [String] = []
    var today: Date
    var calendar: Calendar
    let style: TaskStyle

    private(set) var checkbox: TaskButton?
    private var _playButton: TaskButton?
    private var _moreButton: TaskButton?
    /// Created on first hover/focus (or direct test inspection) so idle offscreen rows don't retain two hidden NSButtons.
    var playButton: TaskButton {
        if let button = _playButton { return button }
        let button = TaskButton(.play, label: "", style: style) { [weak self] in self?.start() }
        configurePlayButton(button)
        button.isHidden = !showsPlay
        button.frame = playButtonFrame()
        addSubview(button)
        _playButton = button
        return button
    }
    /// «⋯»: the row's actions (Para hoy, Algún día, Eliminar…), also on right click and on the row's keys.
    var moreButton: TaskButton {
        if let button = _moreButton { return button }
        let button = TaskButton(.more, label: "", style: style) { [weak self] in self?.showActions() }
        configureMoreButton(button)
        button.isHidden = !showsMore
        button.frame = moreButtonFrame()
        addSubview(button)
        _moreButton = button
        return button
    }
    private(set) var keepButton: TaskButton?
    private(set) var childBoxes: [TaskButton] = []
    /// `base` is the task as it was when editing began: only fields the user changed are emitted, so a refresh
    /// that arrives meanwhile is never reverted.
    /// «Editores relajados» (21/12/2026): the same card as the quick capture, title, project and priority, and
    /// «Guardar ↵»; tasks carry no date here (Ángel: «prioridad y ya, yo las asigno cuando quiera»), so a due the
    /// origin already has stays as it is. Esc cancels.
    struct Editor {
        let title: NSTextField; let base: TaskItem; var error: String?
        let project: EditorChip, priority: EditorChip, save: EditorSaveButton
        var chosenPriority: Int
        var fields: [NSTextField] { [title] }
        var buttons: [NSView] { [project, priority, save] }
    }
    private(set) var editor: Editor?
    var hovered = false {
        // Hover only shows ▶ and «⋯»: the row keeps its height, so nothing below it moves while the list scrolls under the pointer.
        didSet { if hovered != oldValue { hoverChanged() } }
    }
    /// While the list scrolls, rows pass under a still pointer: none shows its hover (fill, ▶, «⋯») until the scroll
    /// settles, so the actions never hop from row to row and no title shortens mid-scroll. The pointer's own
    /// enter/exit keep `hovered` true to where it is; it shows again once this ends.
    var hoverSuspended = false { didSet { if hoverSuspended != oldValue { hoverChanged() } } }
    /// The hover as drawn: the pointer's, unless the list is scrolling.
    var showsHover: Bool { hovered && !hoverSuspended }
    private var shownHover = false
    private func hoverChanged() {
        guard showsHover != shownHover else { return }
        shownHover = showsHover
        if shownHover || _feedback != nil {
            let fb = _feedback ?? {
                let value = ControlFeedback(self, scales: false, tracks: false)
                _feedback = value
                return value
            }()
            fb.hover(shownHover)
        }
        syncPlay(); needsDisplay = true
    }
    /// The hover fill eases in and out like every control's; created only on first hover.
    private var _feedback: ControlFeedback?
    private var dragStart: NSPoint?
    /// Hover that came from the pointer (not `showHover`), so a stale one can be checked against the pointer.
    private var pointerInside = false

    public convenience init(item: TaskItem, today: Date, calendar: Calendar = .current, compact: Bool = false) {
        self.init(item: item, today: today, calendar: calendar, compact: compact, style: TaskStyle())
    }
    init(item: TaskItem, today: Date, calendar: Calendar, compact: Bool, style: TaskStyle) {
        self.item = item; self.today = today; self.calendar = calendar; self.compact = compact; self.style = style
        super.init(frame: NSRect(x: 0, y: 0, width: 304, height: 56))
        // All content, including the focus ring, fits inside the card. This lets AppKit
        // skip the entire subtree when scrolling an offscreen card past the viewport.
        clipsToBounds = true
        // AppKit follows the visible part of the row as the clip view moves.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
        meta = TaskRowView.defaultMeta(item)
        rebuild()
    }
    required init?(coder: NSCoder) { fatalError() }
    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }
    static func defaultMeta(_ item: TaskItem) -> [String] { [TaskText.origin(item.origin), item.project].filter { !$0.isEmpty } }

    /// The task's project (TaskRowV2): its 14 px logo starts the meta line. Nil while projects are shown: a grey
    /// dot; nil otherwise (no project list, ⌘K): the origin's coloured dot.
    private(set) var project: TaskProject?
    private(set) var projectsShown = false
    /// A task of the day's list that is not loaded: its title dimmed, nothing to complete, edit, start or drag.
    private(set) var placeholder = false
    /// A block's session is open: ▶ becomes ⇄ «Cambiar a esta tarea» (the block's active task, no second session).
    private(set) var switching = false
    /// The project header the row sits under («Budgy»): not drawn again, but VoiceOver still says it.
    private(set) var header: String?

    func configure(item: TaskItem, children: [TaskItem], state: TaskRowState?, active: Bool, meta: [String],
                   project: TaskProject? = nil, projectsShown: Bool = false, placeholder: Bool = false, switching: Bool = false,
                   header: String? = nil) {
        guard item != self.item || children != self.children || state != self.state || active != self.active || meta != self.meta
            || project != self.project || projectsShown != self.projectsShown || placeholder != self.placeholder
            || switching != self.switching || header != self.header else { return }
        self.item = item; self.children = children; self.state = state; self.active = active; self.meta = meta
        self.project = project; self.projectsShown = projectsShown; self.placeholder = placeholder; self.switching = switching
        self.header = header
        rebuild()
    }
    /// Where the meta text starts after its logo (14 + 6) or dot (7 + 6).
    var metaIndent: CGFloat { project == nil ? 13 : 20 }
    /// The ⌘K palette's meta line («Bandeja», «dom 8:30», «Algún día» after the project).
    public func setMeta(_ parts: [String]) {
        configure(item: item, children: children, state: state, active: active, meta: parts, project: project, projectsShown: projectsShown,
                  placeholder: placeholder, switching: switching, header: header)
    }

    // MARK: Layout (TaskRow.dc.html)

    var padding: CGFloat { compact ? 8 : 12 }
    /// Text starts after the 24 px check wrap (margins −5 and −4) and a 10 px gap.
    var textX: CGFloat { compact ? Self.inset : Self.inset + 15 + 10 }
    /// The card's horizontal inset (its vertical one is `padding`).
    static let inset: CGFloat = 14
    static let titleFont = NSFont.systemFont(ofSize: 14, weight: .semibold), titleLine: CGFloat = 18
    static let childHeight: CGFloat = 24, stateHeight: CGFloat = 20, editorHeight: CGFloat = 96
    /// The editor's title field and its line of chips and «Guardar» (under the error when there is one).
    static let editorTitleRect = (y: CGFloat(12), height: CGFloat(32))
    var editorButtonsY: CGFloat { editor?.error == nil ? 54 : 74 }
    var badge: (text: String, font: NSFont, color: NSColor, kern: CGFloat)? {
        // «aplazada N veces» goes in the meta line (TaskText.details), never beside the title it would cut.
        if active { return ("AHORA", style.font(10, .semibold), style.active, 0.4) }
        return nil
    }
    func tagWidth(_ tag: (text: String, font: NSFont, color: NSColor, kern: CGFloat)) -> CGFloat {
        ceil((tag.text as NSString).size(withAttributes: [.font: tag.font, .kern: tag.kern]).width)
    }
    // Intrinsic widths change only with the row content. Layout, hover and drawing share them.
    private var measuredTitle: CGFloat = 0, measuredRight: CGFloat = 0
    var rightWidth: CGFloat { measuredRight }
    var rightHeight: CGFloat { badge == nil ? 0 : (active ? 12 : 13) }
    var showsPlay: Bool { !compact && !placeholder && editor == nil && !item.completed && !active && (showsHover || window?.firstResponder === self) }
    var showsMore: Bool { !compact && !placeholder && editor == nil && (showsHover || window?.firstResponder === self) }
    /// Room the hover buttons take on the title line: ▶ 28 and «⋯» 26, each with its gap.
    var buttonsWidth: CGFloat { (showsPlay ? 38 : 0) + (showsMore ? 32 : 0) }
    /// ▶ can show on hover or focus: its 28 px are part of the title line's height at rest too.
    var canPlay: Bool { !compact && !placeholder && editor == nil && !item.completed && !active }
    var textWidth: CGFloat { width(buttons: compact || placeholder ? 0 : (canPlay ? 70 : 32)) }
    // Keep at most one wrap per row, invalidated on a content change or resize.
    private var wrappedTitle: (width: CGFloat, lines: [String])?
    var titleLines: [String] {
        guard !compact, measuredTitle > textWidth else { return [item.title] }
        let room = width(buttons: 0)
        if let wrappedTitle, wrappedTitle.width == room { return wrappedTitle.lines }
        let lines = TaskText.wrap(item.title, width: room, font: Self.titleFont)
        let visible = lines.count > 2 ? [lines[0], lines.dropFirst().joined(separator: " ")]
            : (lines.isEmpty ? [item.title] : lines)
        wrappedTitle = (room, visible)
        return visible
    }
    var lowerActions: Bool { !compact && !placeholder && measuredTitle > textWidth }
    var titleHeight: CGFloat { CGFloat(titleLines.count) * Self.titleLine }
    private func width(buttons: CGFloat) -> CGFloat {
        let right = rightWidth > 0 ? rightWidth + 10 : 0
        return max(20, bounds.width - textX - Self.inset - right - buttons)
    }
    /// The meta line(s) sit under the title; with no badge the estimate stays on the title line, so they may run under it.
    /// They wrap at their resting width whatever the hover: ▶ and «⋯» never change the row's height (the list would
    /// move under the pointer); while they show, the lines beside them end in «…» instead.
    var metaWidth: CGFloat { badge == nil ? max(20, bounds.width - textX - Self.inset) : width(buttons: 0) }
    var metaText: String { meta.joined(separator: " · ") }
    func metaLines(width: CGFloat) -> [String] { TaskText.wrap(metaText, width: width, font: metaFont) }
    /// The meta line: 12 px, 5 below the title, in the list's cards; the compact rows of ⌘K keep 11 px, 3 below.
    var metaFont: NSFont { NSFont.systemFont(ofSize: compact ? 11 : 11.5) }
    var metaLine: CGFloat { compact ? 13 : 15 }
    var metaGap: CGFloat { compact ? 3 : 5 }
    var metaHeight: CGFloat { meta.isEmpty ? 0 : CGFloat(max(1, metaLines(width: metaWidth - metaIndent).count)) * metaLine }
    var middleHeight: CGFloat {
        titleHeight + (lowerActions ? metaGap + max(20, metaHeight) : (meta.isEmpty ? 0 : metaGap + metaHeight))
    }
    var topHeight: CGFloat { max(middleHeight, compact ? 0 : 21, rightHeight, canPlay ? 28 : 0) }
    var childrenHeight: CGFloat { children.isEmpty ? 0 : 8 + CGFloat(children.count) * Self.childHeight + CGFloat(children.count - 1) * 4 }
    public var preferredHeight: CGFloat {
        if let editor { return Self.editorHeight + (editor.error == nil ? 0 : 20) }
        return padding + topHeight + childrenHeight + stateBlockHeight + padding
    }
    /// State line; a conflict whose text and «Quedarme con esta» do not fit side by side puts the button below.
    var stateBlockHeight: CGFloat { state == nil ? 0 : conflictStacked ? Self.stateHeight + 26 : Self.stateHeight }
    var conflictStacked: Bool {
        guard state == .conflict else { return false }
        let text = style.width(TaskText.state(.conflict, origin: item.origin), style.font(11))
        return text + style.width("Quedarme con esta", style.font(11, .medium)) + 20 + 16 > bounds.width - textX - 8
    }

    private func configurePlayButton(_ button: TaskButton) {
        let title = item.title
        button.kind = switching ? .switchTask : .play
        button.setAccessibilityLabel(switching ? "Cambiar a «\(title)» en el bloque en curso" : "Empezar «\(title)»")
        button.toolTip = switching ? "Cambiar a esta tarea (el bloque en curso sigue; no empieza otra sesión)"
            : "Hacer ahora (crea su bloque desde ya)"
    }
    private func configureMoreButton(_ button: TaskButton) {
        button.setAccessibilityLabel("Acciones de «\(item.title)»")
        button.toolTip = "Hoy, mañana, otro día, Algún día, prioridad, eliminar…"
    }
    private func playButtonFrame() -> NSRect {
        let w = bounds.width, p = padding
        let right = rightWidth > 0 ? rightWidth + 10 : 0
        let actionY = p + (lowerActions ? titleHeight + metaGap + 10 : topHeight / 2)
        return NSRect(x: w - Self.inset - right - 28, y: actionY - 14, width: 28, height: 28)
    }
    private func moreButtonFrame() -> NSRect {
        let w = bounds.width, p = padding
        let right = rightWidth > 0 ? rightWidth + 10 : 0
        let actionY = p + (lowerActions ? titleHeight + metaGap + 10 : topHeight / 2)
        let moreRight = showsPlay ? (w - Self.inset - right - 28) - 6 : w - Self.inset - right
        return NSRect(x: moreRight - 26, y: actionY - 13, width: 26, height: 26)
    }

    func rebuild() {
        wrappedTitle = nil
        measuredTitle = compact ? 0 : style.width(item.title, Self.titleFont)
        measuredRight = badge.map(tagWidth) ?? 0
        for view in [keepButton].compactMap({ $0 }) + childBoxes { view.removeFromSuperview() }
        keepButton = nil; childBoxes = []
        let title = item.title
        if !compact && !placeholder {
            let label = item.completed ? "Marcar como pendiente «\(title)»" : "Completar «\(title)»"
            let kind: TaskButton.Kind = .checkbox(done: item.completed, small: false)
            if let box = checkbox {
                box.kind = kind; box.setAccessibilityLabel(label)
            } else {
                let box = TaskButton(kind, label: label, style: style) { [weak self] in self?.toggleComplete() }
                addSubview(box); checkbox = box
            }
            for child in children {
                let box = TaskButton(.checkbox(done: child.completed, small: true),
                                     label: child.completed ? "Marcar como pendiente «\(child.title)»" : "Completar «\(child.title)»", style: style) { [weak self] in
                    child.completed ? self?.onEdit(child.id, [.uncomplete]) : self?.onComplete(child.id)
                }
                addSubview(box); childBoxes.append(box)
            }
        } else if let box = checkbox {
            box.removeFromSuperview(); checkbox = nil
        }
        if state == .conflict {
            let button = TaskButton(.text(prominent: true), title: "Quedarme con esta", label: "Quedarme con esta", style: style) { [weak self] in
                guard let self else { return }; onKeepMine(item.id)
            }
            addSubview(button); keepButton = button
        }
        if let button = _playButton { configurePlayButton(button) }
        if let button = _moreButton { configureMoreButton(button) }
        toolTip = item.title
        setAccessibilityElement(true); setAccessibilityRole(.group)
        setAccessibilityLabel(TaskText.accessibility(item, children: children, state: state, today: today, calendar: calendar,
                                                  meta: header.map { [$0] + meta } ?? meta, active: active))
        frame.size.height = preferredHeight
        needsLayout = true; needsDisplay = true; syncPlay()
    }

    public override func layout() {
        super.layout()
        let w = bounds.width, p = padding
        checkbox?.frame = NSRect(x: Self.inset - 5, y: p - 3, width: 24, height: 24)
        if let button = _playButton { button.frame = playButtonFrame() }
        if let button = _moreButton { button.frame = moreButtonFrame() }
        let childTop = p + topHeight + 8
        for (index, box) in childBoxes.enumerated() {
            box.frame = NSRect(x: Self.inset + 25 - 4, y: childTop + CGFloat(index) * (Self.childHeight + 4), width: 24, height: 24)
        }
        if let button = keepButton {
            let width = style.width(button.title, style.font(11, .medium)) + 20, top = p + topHeight + childrenHeight
            button.frame = conflictStacked ? NSRect(x: textX - 4, y: top + 22, width: width, height: 24)
                : NSRect(x: w - 8 - width, y: top - 2, width: width, height: 24)
        }
        if let editor {
            let left: CGFloat = 12, right = w - 12
            editor.title.frame = NSRect(x: left + 10, y: Self.editorTitleRect.y + 7, width: right - left - 20, height: 19)
            let y = editorButtonsY, h = EditorTokens.chipHeight
            let save = editor.save.intrinsicContentSize.width
            editor.save.frame = NSRect(x: right - save, y: y, width: save, height: h)
            let priority = editor.priority.intrinsicContentSize.width
            let room = editor.save.frame.minX - EditorTokens.chipGap - left
            let project = min(editor.project.intrinsicContentSize.width, room - priority - EditorTokens.chipGap)
            editor.project.frame = NSRect(x: left, y: y, width: max(60, project), height: h)
            editor.priority.frame = NSRect(x: editor.project.frame.maxX + EditorTokens.chipGap, y: y, width: priority, height: h)
        }
    }

    // MARK: Drawing

    static let radius: CGFloat = 14
    public override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, p = padding
        let focused = window?.firstResponder === self
        let shape = NSBezierPath(continuousRect: bounds, radius: Self.radius)
        // Each row is a filled card; the hover deepens it.
        if active { style.activeBackground.setFill(); shape.fill() }
        else {
            if !compact { style.card.withAlphaComponent(0.65).setFill(); shape.fill() }
            if editor != nil { EditorTokens.card.setFill(); shape.fill() } else { _feedback?.fill(shape) }
        }
        // Apple-style outline, only where it says something: the task in progress, the row under the pointer, and every
        // row with «Aumentar contraste» (the fill alone carries the card otherwise: fewer lines on screen).
        if active || (!compact && (showsHover || Theme.systemIncreasesContrast)) {
            let line = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: Self.radius - 0.5); line.lineWidth = 1
            let strong = Theme.systemIncreasesContrast
            let ink = active ? style.active : Theme.cardBorder(style.card)
            (active || strong ? ink : ink.withAlphaComponent(ink.alphaComponent * 0.55)).setStroke()
            line.stroke()
        }
        if focused {
            style.active.setStroke()
            let ring = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.75, dy: 0.75), radius: Self.radius - 0.75); ring.lineWidth = 1.5; ring.stroke()
        }
        if let editor { drawEditor(editor, width: w); return }

        let titleColor = item.completed || placeholder ? style.muted : style.foreground
        for (index, line) in titleLines.enumerated() {
            style.line(line, x: textX, top: p + CGFloat(index) * Self.titleLine,
                       width: lowerActions ? width(buttons: 0) : textWidth, height: Self.titleLine, font: Self.titleFont, color: titleColor)
        }
        if !meta.isEmpty {
            let top = p + titleHeight + metaGap, lines = metaLines(width: metaWidth - metaIndent)
            if let project {
                project.draw(in: NSRect(x: textX, y: top + (metaLine - 14) / 2, width: 14, height: 14), radius: 4)
            } else {
                (projectsShown ? Theme.muted : style.origin(item.origin)).setFill()
                NSBezierPath(ovalIn: NSRect(x: textX, y: top + (metaLine - 7) / 2, width: 7, height: 7)).fill()
            }
            // ▶ and «⋯» live on the title line and reach into the first meta line: it keeps its resting wrap (the
            // row's height never changes) but ends in «…» before them, never under them.
            for (index, line) in lines.enumerated() {
                let shown = (index == 0 || (lowerActions && index == 1)) && buttonsWidth > 0 ? min(metaWidth, width(buttons: buttonsWidth) - 4) : metaWidth
                style.line(line, x: textX + metaIndent, top: top + CGFloat(index) * metaLine, width: shown - metaIndent, height: metaLine, font: metaFont, color: style.muted)
            }
        }
        let y = p
        if let tag = badge {
            let height: CGFloat = active ? 12 : 13, width = tagWidth(tag)
            let natural = tag.font.ascender - tag.font.descender + tag.font.leading
            (tag.text as NSString).draw(at: NSPoint(x: w - Self.inset - width, y: y + (height - natural) / 2),
                                        withAttributes: [.font: tag.font, .foregroundColor: tag.color, .kern: tag.kern])
        }
        if !children.isEmpty {
            let top = p + topHeight + 8
            for (index, child) in children.enumerated() {
                let rowTop = top + CGFloat(index) * (Self.childHeight + 4), x: CGFloat = compact ? 39 : 39 + 16 + 8
                style.line(child.title, x: x, top: rowTop, width: w - x - Self.inset, height: Self.childHeight, font: style.font(12),
                           color: child.completed || item.completed ? style.muted : style.foreground)
            }
        }
        if let state {
            let text = TaskText.state(state, origin: item.origin), top = p + topHeight + childrenHeight + 2
            let right = conflictStacked ? w - 10 : keepButton.map { $0.frame.minX - 8 } ?? (w - 10)
            style.line(text, x: textX, top: top, width: right - textX, height: 16, font: style.font(11),
                       color: state == .pending ? style.muted : style.danger)
        }
    }

    private func drawEditor(_ editor: Editor, width w: CGFloat) {
        // The card's edge (only in dark and with more contrast), then the title in its quiet field: no border until focused.
        let edge = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: Self.radius - 0.5)
        edge.lineWidth = 1; EditorTokens.hairline.setStroke(); edge.stroke()
        let box = NSRect(x: 12, y: Self.editorTitleRect.y, width: w - 24, height: Self.editorTitleRect.height)
        EditorTokens.drawField(box, focused: window?.firstResponder === editor.title.currentEditor(), radius: 10)
        if let error = editor.error {
            style.line(error, x: 14, top: 52, width: w - 28, height: 16, font: style.font(11), color: style.danger)
        }
    }

    // MARK: Actions

    func toggleComplete() {
        guard !compact, !placeholder else { return }
        item.completed ? onEdit(item.id, [.uncomplete]) : onComplete(item.id)
    }
    func start() { onStart(item.id, nil) }

    /// ▶ and «⋯» take room from the title line, so the meta can wrap: the row then takes its new height too
    /// (focus alone, without hover, used to leave the subtasks over the meta and the last one cut).
    private func syncPlay() {
        if showsPlay { playButton.isHidden = false } else { _playButton?.isHidden = true }
        if showsMore { moreButton.isHidden = false } else { _moreButton?.isHidden = true }
        needsLayout = true; needsDisplay = true
        if frame.height != preferredHeight { onResize() }
    }

    var onPlan: (() -> Void)?
    /// Blocks not ended yet the task can join (the composition's, through the column): the keyboard and VoiceOver
    /// equivalent of dropping the row on a block. Empty hides «Añadir a un bloque».
    var blockOptions: () -> [TaskBlockOption] = { [] }
    var onAddToBlock: (String) -> Void = { _ in }
    var onFocus: () -> Void = {}
    var actions: [TaskAction] {
        guard !compact, !placeholder else { return [] }
        let base = TaskActions.available(item, today: today, calendar: calendar)
        return onPlan != nil && !item.completed ? [.plan] + base : base
    }

    /// Runs a row action: a day or a bucket is written at once; «Editar» and «Elegir día…» open the editor.
    func perform(_ action: TaskAction) {
        switch action {
        case .plan: onPlan?()
        case .edit: beginEditing()
        default:
            guard let changes = TaskActions.changes(action, item, today: today, calendar: calendar), !changes.isEmpty else { return }
            onEdit(item.id, changes)
        }
    }

    /// The menu under «⋯» (also «k» on a focused row).
    func showActions() {
        rowMenu().popUp(positioning: nil, at: NSPoint(x: moreButton.frame.minX, y: moreButton.frame.maxY + 4), in: self)
    }
    public override func menu(for event: NSEvent) -> NSMenu? {
        guard editor == nil, !actions.isEmpty else { return nil }
        return rowMenu()
    }
    /// The actions, with «Añadir a un bloque ▸» (each block not ended yet) after the days.
    func rowMenu() -> NSMenu {
        let menu = TaskActions.menu(actions) { [weak self] in self?.perform($0) }
        let blocks = item.completed || placeholder ? [] : blockOptions()
        guard !blocks.isEmpty else { return menu }
        let parent = NSMenuItem(title: "Añadir a un bloque", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: "Añadir a un bloque"); submenu.autoenablesItems = false
        for block in blocks {
            submenu.addItem(TaskMenuAction(title: block.label, keyEquivalent: "") { [weak self] in self?.onAddToBlock(block.id) })
        }
        parent.submenu = submenu
        let index = menu.items.firstIndex(where: \.isSeparatorItem) ?? menu.items.count
        menu.insertItem(parent, at: index)
        return menu
    }
    public override func becomeFirstResponder() -> Bool { onFocus(); needsDisplay = true; DispatchQueue.main.async { [weak self] in self?.syncPlay() }; return true }
    public override func resignFirstResponder() -> Bool { needsDisplay = true; DispatchQueue.main.async { [weak self] in self?.syncPlay() }; return true }

    /// VoiceOver actions are built on demand so offscreen rows don't retain dozens of closures and action objects.
    func refreshActions() {}
    public override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { customActions() }

    private func customActions() -> [NSAccessibilityCustomAction] {
        var actions: [NSAccessibilityCustomAction] = []
        guard !placeholder else { return actions }
        if !item.completed && !active {
            actions.append(NSAccessibilityCustomAction(name: switching ? "Cambiar a esta tarea" : "Empezar") { [weak self] in self?.start(); return true })
        }
        if !compact { actions.append(NSAccessibilityCustomAction(name: "Editar") { [weak self] in self?.beginEditing(); return true }) }
        if !compact { actions.append(NSAccessibilityCustomAction(name: "Ver detalles") { [weak self] in self?.onShowDetail(); return true }) }
        if !compact {
            actions.append(NSAccessibilityCustomAction(name: item.completed ? "Marcar como pendiente" : "Completar") { [weak self] in self?.toggleComplete(); return true })
        }
        for action in self.actions {
            actions.append(NSAccessibilityCustomAction(name: action.title) { [weak self] in self?.perform(action); return true })
        }
        if !item.completed {
            for block in blockOptions() {
                actions.append(NSAccessibilityCustomAction(name: "Añadir al bloque " + block.label) { [weak self] in self?.onAddToBlock(block.id); return true })
            }
        }
        if state == .conflict { actions.append(NSAccessibilityCustomAction(name: "Quedarme con esta") { [weak self] in
            guard let self else { return false }; onKeepMine(item.id); return true }) }
        return actions
    }

    // MARK: Mouse and keyboard

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // A row that moves or resizes under a still pointer (the hovered row grows and pushes the rest) gets no
        // mouseExited: it would keep its hover and ▶. Ask where the pointer is now.
        settleHover()
    }
    /// Drops a hover the pointer already left (no mouseExited came): after a move, a resize or a scroll.
    func settleHover() {
        if pointerInside, let window, let point = Self.pointer(window), !bounds.contains(convert(point, from: nil)) {
            pointerInside = false; hovered = false
        }
    }
    /// The pointer in window coordinates; nil when unknown (tests drive hover with their own events).
    static var pointer: (NSWindow) -> NSPoint? = { $0.mouseLocationOutsideOfEventStream }
    public override func mouseEntered(with event: NSEvent) { pointerInside = true; hovered = true }
    public override func mouseExited(with event: NSEvent) { pointerInside = false; hovered = false }
    public override func cursorUpdate(with event: NSEvent) { Pointer.update(event) }
    /// The card is clicked (focus, double click to edit) and dragged: the hand, except while it is being edited.
    public func pointerCursor(at point: NSPoint) -> NSCursor? { editor == nil && !placeholder ? .pointingHand : nil }

    public override func mouseDown(with event: NSEvent) {
        if placeholder { window?.makeFirstResponder(self); return }
        if event.clickCount == 2 { dragStart = nil; _ = onDismissDetail(); beginEditing(); return }
        dragStart = convert(event.locationInWindow, from: nil)
        if editor == nil { window?.makeFirstResponder(self) }
    }
    public override func mouseDragged(with event: NSEvent) {
        guard editor == nil, let start = dragStart else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
        dragStart = nil
        let dragging = NSDraggingItem(pasteboardWriter: pasteboardItem())
        dragging.setDraggingFrame(bounds, contents: snapshot())
        beginDraggingSession(with: [dragging], event: event, source: self)
    }
    /// A plain click opens (or closes) the detail card; a drag or a double click does not.
    public override func mouseUp(with event: NSEvent) {
        let clicked = dragStart != nil && event.clickCount == 1
        dragStart = nil
        if clicked && editor == nil && !compact { onShowDetail() }
    }

    /// What a drag carries: the task id under `TasksUI.dragType`, and the title as plain text.
    public func pasteboardItem() -> NSPasteboardItem {
        let value = NSPasteboardItem()
        value.setString(item.id, forType: TasksUI.dragType)
        value.setString(item.title, forType: .string)
        return value
    }
    public func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.copy, .generic] : []
    }
    private func snapshot() -> NSImage {
        let image = NSImage(size: bounds.size)
        if let rep = bitmapImageRepForCachingDisplay(in: bounds) { cacheDisplay(in: bounds, to: rep); image.addRepresentation(rep) }
        return image
    }

    public override func keyDown(with event: NSEvent) {
        if placeholder, ![125, 126].contains(event.keyCode) { super.keyDown(with: event); return }
        switch event.keyCode {
        case 36, 76: beginEditing()
        case 49: toggleComplete()
        case 53: if editor != nil { cancelEditing() } else if !onDismissDetail() { super.keyDown(with: event) }
        case 125: onMove(1)
        case 126: onMove(-1)
        default:
            let plain = event.modifierFlags.intersection([.command, .control, .option]).isEmpty
            if plain, editor == nil, !actions.isEmpty, event.charactersIgnoringModifiers?.lowercased() == "k" { showActions(); return }
            if plain, let action = TaskActions.action(forKey: event.charactersIgnoringModifiers ?? "", keyCode: event.keyCode),
               actions.contains(action) { perform(action) } else { super.keyDown(with: event) }
        }
    }

    // MARK: Inline editing (title, project, priority); Intro saves, Esc cancels

    public func beginEditing() {
        guard !compact, !placeholder, editor == nil else { return }
        let field = NSTextField(string: item.title)
        field.isBordered = false; field.isBezeled = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 14, weight: .semibold); field.textColor = EditorTokens.ink
        field.placeholderAttributedString = NSAttributedString(string: "¿Qué hay que hacer?",
            attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: EditorTokens.faint])
        field.setAccessibilityLabel("Título"); field.delegate = self; field.cell?.lineBreakMode = .byTruncatingTail
        addSubview(field)
        let origin = TaskText.origin(item.origin)
        // The project the task lives in, and where that is: moving it to another one is the quick capture's
        // «Se guarda en» (the place write), not this editor's yet.
        let name = project?.name ?? (item.project.isEmpty ? "Sin proyecto" : item.project)
        let mark: EditorChip.Mark = project?.logo.map { .picture($0) } ?? .dot(style.origin(item.origin))
        let projectChip = EditorChip(name, mark: mark, label: "Proyecto: \(name), se guarda en \(origin)")
        projectChip.toolTip = "Se guarda en \(origin)"
        projectChip.isEnabled = false
        let priorityChip = EditorChip(Self.priorityTitle(item.priority), mark: .flag(priority: item.priority), label: "Prioridad")
        priorityChip.setAccessibilityValue(Self.priorityName(item.priority))
        let save = EditorSaveButton("Guardar", shortcut: "↵") { [weak self] in self?.commitEditing() }
        save.toolTip = "Guarda en \(origin) (↵) · esc descarta"
        let editor = Editor(title: field, base: item, project: projectChip, priority: priorityChip, save: save, chosenPriority: item.priority)
        priorityChip.items = { [weak self] in
            (1...4).map { value in
                EditorChip.Item(value == 4 ? "Sin prioridad" : "Prioridad \(value)", key: "\(value)",
                                on: self?.editor?.chosenPriority == value, mark: .flag(priority: value)) { self?.choosePriority(value) }
            }
        }
        for view in editor.buttons { addSubview(view) }
        priorityChip.onBlur = { [weak self] in self?.saveIfFocusLeft() }
        save.onBlur = { [weak self] in self?.saveIfFocusLeft() }
        // ⇥ runs through the title, the chips and «Guardar», back to the title (⇧⇥ the other way).
        let loop: [NSView] = [field, priorityChip, save]
        for (index, view) in loop.enumerated() { view.nextKeyView = loop[(index + 1) % loop.count] }
        self.editor = editor
        // The card is the editor's alone while it is open: no checkbox under the title.
        checkbox?.isHidden = true; childBoxes.forEach { $0.isHidden = true }
        frame.size.height = preferredHeight; syncPlay(); needsLayout = true; needsDisplay = true
        onResize()
        layoutSubtreeIfNeeded()
        for (index, view) in editor.buttons.enumerated() { Motion.showEditorField(view, delay: Double(index) * 0.03) }
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }
    /// «P1»…«P3»; no priority is the empty flag alone (VoiceOver still says «Sin prioridad»).
    static func priorityTitle(_ value: Int) -> String { value >= 4 ? "" : "P\(value)" }
    static func priorityName(_ value: Int) -> String { value >= 4 ? "Sin prioridad" : "Prioridad \(value)" }
    /// ⌘1–4 in the editor, or a row of the flag's menu: the chip shows it at once; it is written with «Guardar».
    func choosePriority(_ value: Int) {
        guard var editor else { return }
        editor.chosenPriority = value; self.editor = editor
        editor.priority.title = Self.priorityTitle(value); editor.priority.mark = .flag(priority: value)
        editor.priority.setAccessibilityValue(Self.priorityName(value))
        needsLayout = true
    }

    /// Saves the edited fields. `refocus` puts the cursor back on a wrong field; when focus has already gone elsewhere
    /// (a click outside) the error only shows, and «Cancelar» or esc remain.
    func commitEditing(refocus: Bool = true) {
        guard var editor else { return }
        do {
            var changes = try TaskText.changes(editor.base, title: editor.title.stringValue)
            if editor.chosenPriority != editor.base.priority { changes.append(.setPriority(editor.chosenPriority)) }
            endEditing()
            if !changes.isEmpty { onEdit(item.id, changes) }
        } catch let error as TaskText.EditError {
            let grew = editor.error == nil
            editor.error = TaskText.message(error); self.editor = editor; needsDisplay = true
            if grew { frame.size.height = preferredHeight; needsLayout = true; onResize() }
            if refocus { window?.makeFirstResponder(editor.title) }
        } catch {}
    }

    func cancelEditing() { endEditing() }

    private func endEditing() {
        guard let editor else { return }
        let hadFocus = editor.fields.contains { window?.firstResponder === $0.currentEditor() }
            || editor.buttons.contains { window?.firstResponder === $0 }
        for field in editor.fields { field.delegate = nil; field.removeFromSuperview() }
        for button in editor.buttons { button.removeFromSuperview() }
        self.editor = nil
        checkbox?.isHidden = false; childBoxes.forEach { $0.isHidden = false }
        frame.size.height = preferredHeight; needsLayout = true; needsDisplay = true
        if hadFocus || window?.firstResponder == nil || window?.firstResponder === window { window?.makeFirstResponder(self) }
        syncPlay(); onResize()
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): commitEditing(); return true
        case #selector(NSResponder.cancelOperation(_:)): cancelEditing(); return true
        default: return false
        }
    }
    /// ⌘1–4 choose the priority while the editor is open, as the quick capture does.
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if editor != nil, event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           let digit = event.charactersIgnoringModifiers.flatMap(Int.init), (1...4).contains(digit) {
            choosePriority(digit); return true
        }
        return super.performKeyEquivalent(with: event)
    }
    public func controlTextDidBeginEditing(_ notification: Notification) { needsDisplay = true }
    /// A click outside the editor (another task, the card, the planner) saves it, like leaving a field in Todoist;
    /// moving between its own fields with ⇥ does not. Checked once focus has settled.
    public func controlTextDidEndEditing(_ notification: Notification) { needsDisplay = true; saveIfFocusLeft() }
    /// Saves once focus has settled outside the title, the chips and «Guardar» (also when it leaves from a chip).
    func saveIfFocusLeft() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let editor, let window else { return }
            let responder = window.firstResponder
            let inside = editor.fields.contains { responder === $0 || responder === $0.currentEditor() }
                || editor.buttons.contains { responder === $0 }
            if !inside { commitEditing(refocus: false) }
        }
    }
}
