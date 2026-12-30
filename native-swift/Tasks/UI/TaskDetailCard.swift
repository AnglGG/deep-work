import AppKit

/// TareaPopover: the card a click on a task opens beside the column, like the planner's block card. The whole title
/// (the row cuts it), when it is planned, the project and origin, the deadline, priority, labels and
/// postponements, the description (plain text, cut at 8 lines), the subtasks with their checkboxes and the sync state; «Preparar bloque», pencil (Editar), ✕ and «Abrir en
/// Todoist ↗». Values come from the row; every action leaves through the closures.
final class TaskDetailCard: NSView {
    static let width: CGFloat = 340
    let item: TaskItem, children: [TaskItem], state: TaskRowState?, active: Bool, project: TaskProject?
    let today: Date, calendar: Calendar, style: TaskStyle
    /// The description: the task's own (Todoist) or the one read when the card opened (Notion page body).
    let notes: String?
    var onClose: () -> Void = {}, onEdit: () -> Void = {}, onStart: () -> Void = {}, onOpen: () -> Void = {}
    /// The bin: deletes the task (with the column's usual undo).
    var onDelete: () -> Void = {}
    var onToggle: () -> Void = {}
    /// «Asignarme», on one of nobody's: until it is his there is nothing else to do with it here.
    var onTake: () -> Void = {}
    let free: Bool
    /// A subtask's checkbox: its id and whether it is done now.
    var onToggleChild: (String, Bool) -> Void = { _, _ in }
    /// Not in the system's popover: it draws its own ground and arrow.
    var floats = true { didSet { close.isHidden = !floats; needsLayout = true; needsDisplay = true } }
    /// Where the arrow points (y in the card), on the card's left side.
    var arrowY: CGFloat = 0 { didSet { needsDisplay = true } }

    private(set) var checkbox: TaskButton?
    private(set) var childBoxes: [TaskButton] = []
    let edit: TaskButton, close: TaskButton, delete: TaskButton
    private(set) var start: TaskButton?
    private(set) var open: TaskButton?

    static let titleFont = NSFont.systemFont(ofSize: 17, weight: .semibold), titleLine: CGFloat = 22
    static let bodyFont = NSFont.systemFont(ofSize: 13), smallFont = NSFont.systemFont(ofSize: 12)
    static let headFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    /// Content column: 8 card padding + 12 inner + 18 icon + 14 gap, as BloquePopover.
    static let textX: CGFloat = 8 + 12 + 18 + 14
    var textWidth: CGFloat { Self.width - Self.textX - 20 }
    static let maxChildren = 8
    static let maxNoteLines = 8

    init(item: TaskItem, children: [TaskItem], state: TaskRowState?, active: Bool, project: TaskProject?,
         today: Date, calendar: Calendar, style: TaskStyle, notes: String? = nil, switching: Bool = false, free: Bool = false) {
        self.free = free
        self.item = item; self.children = children; self.state = state; self.active = active; self.project = project
        self.today = today; self.calendar = calendar; self.style = style
        self.notes = (item.notes ?? notes).flatMap(Self.plain)
        edit = TaskButton(.icon(.pencil), label: "Editar (↵)", style: style) {}
        close = TaskButton(.icon(.x), label: "Cerrar (esc)", style: style) {}
        delete = TaskButton(.icon(.trash), label: "Eliminar «\(item.title)»", style: style) {}
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        edit.handler = { [weak self] in self?.onEdit() }; edit.toolTip = "Editar (↵)"
        close.handler = { [weak self] in self?.onClose() }; close.toolTip = "Cerrar (esc)"
        delete.handler = { [weak self] in self?.onDelete() }; delete.toolTip = "Eliminar la tarea (se puede deshacer)"
        if !free { addSubview(delete); addSubview(edit) }
        addSubview(close)
        let box = TaskButton(.checkbox(done: item.completed, small: false),
                             label: item.completed ? "Marcar como pendiente «\(item.title)»" : "Completar «\(item.title)»", style: style) { [weak self] in self?.onToggle() }
        if !free { addSubview(box); checkbox = box }
        for child in children.prefix(Self.maxChildren) {
            let box = TaskButton(.checkbox(done: child.completed, small: true),
                                 label: child.completed ? "Marcar como pendiente «\(child.title)»" : "Completar «\(child.title)»", style: style) { [weak self] in
                self?.onToggleChild(child.id, child.completed)
            }
            addSubview(box); childBoxes.append(box)
        }
        if free {
            let button = TaskButton(.take(whole: true), title: "Asignarme", label: "Asignarme «\(item.title)»", style: style) { [weak self] in self?.onTake() }
            addSubview(button); start = button
        } else if !item.completed && !active {
            // With a block's session open, «Preparar bloque» would read as a second start: the task joins the block instead.
            let button = TaskButton(.start(switching: switching), title: switching ? "Cambiar a esta tarea" : "Preparar bloque",
                                    label: switching ? "Cambiar a «\(item.title)» en el bloque en curso" : "Preparar un bloque con «\(item.title)»",
                                    style: style) { [weak self] in self?.onStart() }
            addSubview(button); start = button
        }
        if !item.url.isEmpty {
            let title = "Abrir en \(TaskText.origin(item.origin))"
            let button = TaskButton(.link, title: title, label: title, style: style) { [weak self] in self?.onOpen() }
            addSubview(button); open = button
        }
        setAccessibilityElement(true); setAccessibilityRole(.popover); setAccessibilityLabel(item.title)
        if let notes = self.notes { setAccessibilityHelp(notes) }
        frame.size.height = (rows().last.map { $0.y + $0.height } ?? 60) + 16
        layout()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    // MARK: Content

    var titleLines: [String] { TaskText.wrap(item.title, width: textWidth, font: Self.titleFont) }
    /// «Hoy · 10:00», «Viernes 21 nov · sin hora», «Sin fecha».
    var whenText: String {
        // Of nobody's, where it stands in its board; its date only if it has one.
        if free, let status = item.status, !status.isEmpty { return ([status] + (item.due.map { [TaskText.longDay($0, today: today, calendar: calendar)] } ?? [])).joined(separator: " · ") }
        var parts = [TaskText.longDay(item.due, today: today, calendar: calendar)]
        if let due = item.due { parts.append(due.time.map(TaskText.clock) ?? "sin hora") }
        return parts.joined(separator: " · ")
    }
    var overdue: Bool { !item.completed && (item.due.map { $0.date < TaskText.dayKey(today, calendar) } ?? false) }
    /// «Personal · Todoist» (the project and its origin), or the origin and its list.
    var projectText: String {
        (project.map { [$0.name, TaskText.origin(item.origin)] } ?? [TaskText.origin(item.origin), item.project].filter { !$0.isEmpty })
            .joined(separator: " · ")
    }
    var deadlineText: String? { item.deadline.map { "Vence " + TaskText.longDay(TaskDue(date: $0), today: today, calendar: calendar).lowercased() } }
    /// «Prioridad 1 · Esperando a alguien · #casa · aplazada 3 veces».
    var detailsText: String? {
        let labels = item.labels.filter { !free || $0 != TaskLabels.someday }.map { label -> String in
            switch label {
            case TaskLabels.someday: "Algún día"
            case TaskLabels.waiting: "Esperando a alguien"
            default: "#" + label
            }
        }
        let parts = [(1...3).contains(item.priority) ? "Prioridad \(item.priority)" : nil] + labels.map(Optional.some)
            + [TaskText.postponed(item.postponedCount), active ? "En curso" : nil, item.completed ? "Hecha" : nil]
        let text = parts.compactMap { $0 }.joined(separator: " · ")
        return text.isEmpty ? nil : text
    }

    /// Markdown as plain text: links keep their words, emphasis and code marks go, headings and «- » items read as lines
    /// and bullets. nil when nothing is left.
    static func plain(_ markdown: String) -> String? {
        var text = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        for (pattern, template) in [(#"!?\[([^\]]*)\]\([^)]*\)"#, "$1"), (#"(\*\*|__|~~|`)"#, ""),
                                    (#"(?<!\w)[*_](\S[^*_\n]*?)[*_](?!\w)"#, "$1"),
                                    (#"(?m)^\s{0,3}#{1,6}\s+"#, ""), (#"(?m)^(\s*)[-*+]\s+\[ \]\s+"#, "$1☐ "),
                                    (#"(?m)^(\s*)[-*+]\s+\[[xX]\]\s+"#, "$1☑ "), (#"(?m)^(\s*)[-*+]\s+"#, "$1• "),
                                    (#"\n{3,}"#, "\n\n")] {
            text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
    /// The description wrapped to the column, at most 8 lines; a longer one ends in «…».
    var noteLines: [String] {
        guard let notes else { return [] }
        var lines: [String] = []
        for paragraph in notes.components(separatedBy: "\n") {
            let trimmed = paragraph.trimmingCharacters(in: .whitespaces)
            lines += trimmed.isEmpty ? [""] : TaskText.wrap(trimmed, width: textWidth, font: Self.smallFont)
            if lines.count > Self.maxNoteLines { break }
        }
        guard lines.count > Self.maxNoteLines else { return lines }
        lines = Array(lines.prefix(Self.maxNoteLines))
        var last = lines[lines.count - 1]
        func fits(_ s: String) -> Bool { (s as NSString).size(withAttributes: [.font: Self.smallFont]).width <= textWidth }
        while !last.isEmpty && !fits(last + "…") { last = String(last.dropLast()) }
        lines[lines.count - 1] = last.trimmingCharacters(in: .whitespaces) + "…"
        return lines
    }

    enum Row { case head, project, deadline, details, notes, subtasks, state, actions }
    /// Each row's top and height: rows 12 apart under the 28 pt toolbar and a 10 gap.
    func rows() -> [(row: Row, y: CGFloat, height: CGFloat)] {
        var result: [(Row, CGFloat, CGFloat)] = [], y: CGFloat = 8 + 28 + 10
        func add(_ row: Row, _ height: CGFloat) { result.append((row, y, height)); y += height + 12 }
        add(.head, CGFloat(titleLines.count) * Self.titleLine + 4 + 17)
        add(.project, 18)
        if deadlineText != nil { add(.deadline, 18) }
        if let details = detailsText { add(.details, CGFloat(TaskText.wrap(details, width: textWidth, font: Self.smallFont).count) * 17) }
        if !noteLines.isEmpty { add(.notes, CGFloat(noteLines.count) * 17) }
        if !children.isEmpty { add(.subtasks, 18 + 4 + CGFloat(childRows) * 24) }
        if state != nil { add(.state, 17) }
        if start != nil || open != nil { add(.actions, 30) }
        return result
    }
    var childRows: Int { min(children.count, Self.maxChildren) + (children.count > Self.maxChildren ? 1 : 0) }

    override func layout() {
        super.layout()
        close.frame = NSRect(x: Self.width - 8 - 28, y: 8, width: 28, height: 28)
        edit.frame = NSRect(x: (floats ? close.frame.minX - 2 : Self.width - 8) - 28, y: 8, width: 28, height: 28)
        delete.frame = NSRect(x: edit.frame.minX - 2 - 28, y: 8, width: 28, height: 28)
        for row in rows() {
            switch row.row {
            case .head: checkbox?.frame = NSRect(x: 8 + 12 - 3, y: row.y - 1, width: 24, height: 24)
            case .subtasks:
                for (index, box) in childBoxes.enumerated() {
                    box.frame = NSRect(x: Self.textX - 4, y: row.y + 18 + 4 + CGFloat(index) * 24, width: 24, height: 24)
                }
            case .actions:
                var x = Self.textX
                if let start {
                    let width = start.fittingWidth
                    start.frame = NSRect(x: x, y: row.y + 1, width: width, height: 28); x = start.frame.maxX + 16
                }
                if let open {
                    open.frame = NSRect(x: x - (start == nil ? 6 : 8), y: row.y + 3, width: open.fittingWidth, height: 24)
                }
            default: break
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if floats { Theme.drawPopover(NSBezierPath(continuousRect: bounds.insetBy(dx: 1, dy: 1), radius: 16)) }
        // The arrow towards the task, on the left.
        if floats, arrowY > 14 && arrowY < bounds.height - 14 {
            let arrow = NSBezierPath(); arrow.move(to: NSPoint(x: bounds.minX + 1, y: arrowY - 7))
            arrow.line(to: NSPoint(x: bounds.minX + 1 - 6, y: arrowY)); arrow.line(to: NSPoint(x: bounds.minX + 1, y: arrowY + 7)); arrow.close()
            Theme.popBackground.setFill(); arrow.fill()
        }
        let iconX: CGFloat = 8 + 12
        for row in rows() {
            let icon = NSRect(x: iconX, y: row.y, width: 18, height: 18)
            switch row.row {
            case .head:
                var y = row.y
                for line in titleLines {
                    style.line(line, x: Self.textX, top: y, width: textWidth, height: Self.titleLine, font: Self.titleFont,
                               color: item.completed ? style.muted : style.foreground)
                    y += Self.titleLine
                }
                style.line(whenText, x: Self.textX, top: y + 4, width: textWidth, height: 17, font: Self.bodyFont,
                           color: overdue ? style.overdue : style.foreground)
            case .project:
                if let project, project.logo != nil {
                    project.draw(in: NSRect(x: iconX + 2, y: row.y + 2, width: 14, height: 14), radius: 4)
                } else {
                    style.origin(item.origin).setFill()
                    NSBezierPath(ovalIn: NSRect(x: iconX + 5.5, y: row.y + 5.5, width: 7, height: 7)).fill()
                }
                style.line(projectText, x: Self.textX, top: row.y, width: textWidth, height: 18, font: Self.smallFont, color: style.foreground)
            case .deadline:
                ThemeIcon.calendar.draw(in: icon, color: style.muted)
                style.line(deadlineText ?? "", x: Self.textX, top: row.y, width: textWidth, height: 18, font: Self.smallFont, color: style.foreground)
            case .details:
                ThemeIcon.layers.draw(in: icon, color: style.muted)
                var y = row.y
                for line in TaskText.wrap(detailsText ?? "", width: textWidth, font: Self.smallFont) {
                    style.line(line, x: Self.textX, top: y, width: textWidth, height: 17, font: Self.smallFont, color: style.foreground); y += 17
                }
            case .notes:
                ThemeIcon.alignLeft.draw(in: icon, color: style.muted)
                var y = row.y
                for line in noteLines {
                    style.line(line, x: Self.textX, top: y, width: textWidth, height: 17, font: Self.smallFont, color: style.foreground); y += 17
                }
            case .subtasks:
                ThemeIcon.check.draw(in: icon, color: style.muted)
                style.line("Subtareas · \(children.filter(\.completed).count)/\(children.count)", x: Self.textX, top: row.y,
                           width: textWidth, height: 18, font: Self.headFont, color: style.foreground)
                var y = row.y + 18 + 4
                for child in children.prefix(Self.maxChildren) {
                    style.line(child.title, x: Self.textX + 26, top: y, width: textWidth - 26, height: 24, font: Self.smallFont,
                               color: child.completed || item.completed ? style.muted : style.foreground)
                    y += 24
                }
                if children.count > Self.maxChildren {
                    style.line("y \(children.count - Self.maxChildren) más", x: Self.textX + 26, top: y, width: textWidth - 26, height: 24,
                               font: Self.smallFont, color: style.muted)
                }
            case .state:
                if let state {
                    style.line(TaskText.state(state, origin: item.origin), x: Self.textX, top: row.y, width: textWidth, height: 17,
                               font: Self.smallFont, color: state == .pending ? style.muted : style.danger)
                }
            case .actions: break
            }
        }
    }
    override func cancelOperation(_ sender: Any?) { onClose() }
}

