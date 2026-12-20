import AppKit

/// BloquePopover: the card a click on a block or event opens beside it. Pencil, duplicate and trash only on own
/// blocks; «Unirse con Google Meet», guests with their answers, description, the linked task («Abrir ↗») and the
/// calendar with its reminder. Values come worded by the caller; actions leave through the closures.
final class PlannerBlockCard: NSView {
    static let width: CGFloat = 384
    let detail: PlannerBlockDetail
    var onRetryMove: () -> Void = {}
    lazy var retry = BlockButton("Reintentar", style: .link, label: "Reintentar el cambio de hora en Google Calendar") { [weak self] in self?.onRetryMove() }
    var onEdit: () -> Void = {}, onDuplicate: () -> Void = {}, onDelete: () -> Void = {}, onClose: () -> Void = {}
    var onJoin: (String) -> Void = { _ in }, onOpenTask: (String) -> Void = { _ in }
    /// «+ Añadir» on «Tareas hechas».
    var onAddTasks: () -> Void = {}
    lazy var addTasks = BlockButton("+ Añadir", style: .link, label: "Añadir tareas hechas en este bloque") { [weak self] in self?.onAddTasks() }
    /// «Tareas hechas» (legacy Google notes): shown only when already noted or on a non-work editable event.
    var showsDoneTasks: Bool { !detail.doneTasks.isEmpty || (detail.editable && !detail.tasksEditable) }
    var doneTaskRows: Int { min(detail.doneTasks.count, 8) + (detail.doneTasks.count > 8 ? 1 : 0) }
    /// «Tareas»: shown on every own editable work block (to add/pick/manage tasks) or wherever tasks are listed.
    var showsBlockTasks: Bool { detail.tasksEditable || !detail.blockTasks.isEmpty }
    var onOutcome: (String, PlannerBlockTask.Outcome) -> Void = { _, _ in }
    var onToggleTask: (String) -> Void = { _ in }
    var onFocusTask: (String) -> Void = { _ in }
    var onMoveTask: (String, Int) -> Void = { _, _ in }
    var onRemoveTask: (String) -> Void = { _ in }
    var onPickTasks: () -> Void = {}
    var onAddTask: (String) -> Void = { _ in }
    lazy var pickTasks = BlockButton("Elegir…", style: .link, label: "Elegir tareas abiertas para este bloque") { [weak self] in self?.onPickTasks() }
    lazy var addTaskInput: BlockInput = {
        let input = BlockInput("", placeholder: "+ Añadir tarea…", label: "Añadir tarea al bloque")
        input.onEnter = { [weak self] in
            guard let self else { return }
            let title = self.addTaskInput.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return }
            self.addTaskInput.text = ""
            self.onAddTask(title)
        }
        return input
    }()
    var blockTaskHeight: CGFloat { 28 }
    struct TaskRowControls {
        let check: BlockButton
        let focus: BlockButton?
        let up: BlockButton?
        let down: BlockButton?
        let remove: BlockButton
    }
    /// Per task on an editable work block: 1-click checkbox, optional ▶ focus (when running/in progress), ↑/↓ reorder
    /// (when 2+ tasks), and × remove. Zero per-task planned time controls.
    lazy var taskControls: [TaskRowControls] = detail.tasksEditable ? detail.blockTasks.enumerated().map { index, task in
        let check = BlockButton("", style: .check(task.done),
                                label: task.done ? "Marcar «\(task.title)» como pendiente" : "Completar «\(task.title)»") { [weak self] in
            self?.onToggleTask(task.id)
        }
        let focus: BlockButton? = detail.focusable && !task.done && !task.active ? {
            let button = BlockButton("▶", style: .link, label: "Enfocar «\(task.title)» ahora") { [weak self] in self?.onFocusTask(task.id) }
            button.toolTip = "Enfocar ahora"; button.centered = true
            return button
        }() : nil
        let reorder = detail.blockTasks.count > 1
        let up: BlockButton? = reorder ? {
            let button = BlockButton("↑", style: .link, label: "Subir «\(task.title)»") { [weak self] in self?.onMoveTask(task.id, -1) }
            button.isEnabled = index > 0; button.toolTip = "Subir"; button.centered = true; button.alphaValue = index > 0 ? 1 : 0.3
            return button
        }() : nil
        let down: BlockButton? = reorder ? {
            let button = BlockButton("↓", style: .link, label: "Bajar «\(task.title)»") { [weak self] in self?.onMoveTask(task.id, 1) }
            button.isEnabled = index + 1 < detail.blockTasks.count; button.toolTip = "Bajar"; button.centered = true
            button.alphaValue = index + 1 < detail.blockTasks.count ? 1 : 0.3
            return button
        }() : nil
        let remove = BlockButton("", style: .icon(.x), label: "Quitar «\(task.title)» del bloque") { [weak self] in self?.onRemoveTask(task.id) }
        return TaskRowControls(check: check, focus: focus, up: up, down: down, remove: remove)
    } : []
    /// Right-to-left trailing actions layout for an editable task row, returning the rightmost x available for text.
    func taskRowTrailing(_ controls: TaskRowControls, y: CGFloat) -> CGFloat {
        var right = Self.width - 20
        controls.remove.frame = NSRect(x: right - 22, y: y + 3, width: 22, height: 22); right -= 24
        if let down = controls.down { down.frame = NSRect(x: right - 15, y: y + 3, width: 15, height: 22); right -= 16 }
        if let up = controls.up { up.frame = NSRect(x: right - 15, y: y + 3, width: 15, height: 22); right -= 17 }
        if let focus = controls.focus { focus.frame = NSRect(x: right - 16, y: y + 3, width: 16, height: 22); right -= 18 }
        return right - 6
    }
    /// Factual real time worked on a task («ahora · 12 min» while active, «12 min» when worked; nil before any).
    static func worked(_ task: PlannerBlockTask) -> String? { task.active ? "ahora · " + (task.real ?? "0 min") : task.real }
    /// «Permitir aquí» on a distraction of «Lo hecho»: the app's name.
    var onAllow: (String) -> Void = { _ in }
    /// The «Lo hecho» rows shown (at most five) and the «Permitir aquí» link of each distraction among them.
    var doneRows: [PlannerApp] { Array(detail.done.filter { $0.minutes > 0 }.prefix(5)) }
    lazy var allow: [BlockButton] = doneRows.filter(\.distraction).map { app in
        BlockButton("Permitir aquí", style: .link, label: "Permitir \(app.name) en este bloque") { [weak self] in self?.onAllow(app.name) }
    }
    /// Where the arrow points (y in the card), and on which side of the card it sits.
    var arrowY: CGFloat = 0 { didSet { needsDisplay = true } }
    var arrowRight = true { didSet { needsDisplay = true } }
    lazy var edit = BlockButton("", style: .icon(.pencil), label: "Editar (⌘E)") { [weak self] in self?.onEdit() }
    lazy var duplicate = BlockButton("", style: .icon(.copy), label: "Duplicar (⌘D)") { [weak self] in self?.onDuplicate() }
    lazy var delete = BlockButton("", style: .icon(.trash), label: "Eliminar (⌫)") { [weak self] in self?.onDelete() }
    lazy var close = BlockButton("", style: .icon(.x), label: "Cerrar (esc)") { [weak self] in self?.onClose() }
    lazy var join = BlockButton("Unirse con Google Meet", style: .primary) { [weak self] in
        guard let self, let url = self.detail.meetURL else { return }; self.onJoin(url)
    }
    lazy var task = BlockButton("", style: .link, label: "Localizar en la lista de tareas") { [weak self] in
        guard let self, let id = self.detail.task?.id else { return }; self.onOpenTask(id)
    }
    override var isFlipped: Bool { true }

    static let titleFont = NSFont.systemFont(ofSize: 18, weight: .semibold), bodyFont = NSFont.systemFont(ofSize: 13)
    static let smallFont = NSFont.systemFont(ofSize: 12), tinyFont = NSFont.systemFont(ofSize: 11)
    static let guestsFont = NSFont.systemFont(ofSize: 13, weight: .semibold), taskFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    /// Content column: 8 card padding + 12 inner + 18 icon + 14 gap.
    static let textX: CGFloat = 8 + 12 + 18 + 14
    var textWidth: CGFloat { Self.width - Self.textX - 8 - 12 }

    init(_ detail: PlannerBlockDetail) {
        self.detail = detail
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        for button in [edit, duplicate, delete, close] { addSubview(button); button.isHidden = !detail.editable && button !== close }
        if detail.meetURL != nil { addSubview(join) }
        if detail.task != nil { addSubview(task) }
        if showsDoneTasks, detail.editable { addSubview(addTasks) }
        if detail.canRetryMove { addSubview(retry) }
        for button in allow { addSubview(button) }
        if detail.tasksEditable { addSubview(pickTasks) }
        if detail.canCreateTasks { addSubview(addTaskInput) }
        for row in taskControls {
            addSubview(row.check)
            if let focus = row.focus { addSubview(focus) }
            if let up = row.up { addSubview(up) }
            if let down = row.down { addSubview(down) }
            addSubview(row.remove)
        }
        setAccessibilityElement(true); setAccessibilityRole(.popover); setAccessibilityLabel(detail.title)
        layout(); frame.size.height = rows().last.map { $0.y + $0.height } .map { $0 + 16 } ?? 100
    }
    required init?(coder: NSCoder) { fatalError() }

    enum Row { case head, meet, guests, notes, task, blockTasks, doneTasks, focus, done, calendar }
    /// «N distracciones en foco»: at most six uses, then «y N más».
    var focusRows: [PlannerUse] { Array(detail.focusUses.prefix(6)) }
    var focusMore: Int { max(0, detail.focusUses.count - 6) }
    /// «Lo hecho»'s red summary, unless the focus uses above already tell the distraction one by one.
    var shownSummary: String? { focusRows.isEmpty ? detail.doneSummary : nil }
    /// The planner's calendar, for the uses' hours.
    var calendar = Calendar.current { didSet { needsDisplay = true } }
    /// Each row's top and height, laid out like the mockup (rows 14 apart under the 28 pt toolbar and a 12 gap).
    func rows() -> [(row: Row, y: CGFloat, height: CGFloat)] {
        var result: [(Row, CGFloat, CGFloat)] = [], y: CGFloat = 8 + 28 + 12
        func add(_ row: Row, _ height: CGFloat) { result.append((row, y, height)); y += height + 14 }
        let title = BlockText.lines(detail.title, width: textWidth, font: Self.titleFont).count
        add(.head, CGFloat(title) * 22.5 + 3 + 16 + (detail.repeats == nil ? 0 : 3 + 15))
        if detail.meetURL != nil { add(.meet, 32 + 4 + 15) }
        if detail.guestsTitle != nil { add(.guests, 17 + CGFloat(detail.guests.count) * (22 + 6)) }
        if let notes = detail.notes, !notes.isEmpty { add(.notes, CGFloat(BlockText.lines(notes, width: textWidth, font: Self.smallFont).count) * 18) }
        if detail.task != nil { add(.task, 46) }
        if showsBlockTasks {
            let list = detail.blockTasks.isEmpty ? 0 : 6 + CGFloat(detail.blockTasks.count) * blockTaskHeight
            let input: CGFloat = detail.canCreateTasks ? 8 + 28 : 0
            add(.blockTasks, 17 + list + input)
        }
        if showsDoneTasks { add(.doneTasks, 17 + (doneTaskRows == 0 ? 0 : 4 + CGFloat(doneTaskRows) * 20)) }
        if !focusRows.isEmpty { add(.focus, 17 + 4 + CGFloat(focusRows.count) * 20 + (focusMore > 0 ? 20 : 0)) }
        if !doneRows.isEmpty { add(.done, 17 + (shownSummary == nil ? 0 : 18) + 4 + CGFloat(doneRows.count) * 20) }
        add(.calendar, 18)
        return result
    }
    override func layout() {
        super.layout()
        var x = Self.width - 8 - 28
        close.frame = NSRect(x: x, y: 8, width: 28, height: 28); x -= 9 + 28
        for button in [delete, duplicate, edit] { button.frame = NSRect(x: x, y: 8, width: 28, height: 28); x -= 2 + 28 }
        for row in rows() {
            switch row.row {
            case .calendar where detail.canRetryMove:
                retry.frame = NSRect(x: Self.width - 20 - retry.fittingWidth, y: row.y - 2, width: retry.fittingWidth, height: 22)
            case .meet: join.frame = NSRect(x: Self.textX, y: row.y, width: join.fittingWidth, height: 32)
            case .task: task.frame = NSRect(x: Self.textX, y: row.y, width: textWidth, height: row.height)
            case .blockTasks:
                if detail.tasksEditable {
                    pickTasks.frame = NSRect(x: Self.width - 20 - pickTasks.fittingWidth, y: row.y, width: pickTasks.fittingWidth, height: 18)
                }
                var y = row.y + 17 + (detail.blockTasks.isEmpty ? 0 : 6)
                for controls in taskControls {
                    controls.check.frame = NSRect(x: Self.textX, y: y + 4, width: 18, height: 20)
                    _ = taskRowTrailing(controls, y: y)
                    y += blockTaskHeight
                }
                if detail.canCreateTasks {
                    addTaskInput.frame = NSRect(x: Self.textX, y: y + 8, width: textWidth, height: 28)
                }
            case .doneTasks where detail.editable: addTasks.frame = NSRect(x: Self.width - 20 - addTasks.fittingWidth, y: row.y, width: addTasks.fittingWidth, height: 18)
            case .done:
                var y = row.y + 17 + (shownSummary == nil ? 0 : 18) + 4, link = 0
                for app in doneRows {
                    if app.distraction, link < allow.count {
                        let width = allow[link].fittingWidth
                        allow[link].frame = NSRect(x: Self.width - 20 - width, y: y, width: width, height: 18); link += 1
                    }
                    y += 20
                }
            default: break
            }
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(continuousRect: bounds.insetBy(dx: 1, dy: 1), radius: 12)
        Theme.drawPopover(box)
        // The arrow towards the block.
        let tip = arrowRight ? bounds.maxX - 1 + 6 : bounds.minX + 1 - 6, base = arrowRight ? bounds.maxX - 1 : bounds.minX + 1
        if arrowY > 14 && arrowY < bounds.height - 14 {
            let arrow = NSBezierPath(); arrow.move(to: NSPoint(x: base, y: arrowY - 7)); arrow.line(to: NSPoint(x: tip, y: arrowY)); arrow.line(to: NSPoint(x: base, y: arrowY + 7)); arrow.close()
            Theme.popBackground.setFill(); arrow.fill()
        }
        // Separator between the three actions and ✕.
        if detail.editable { Theme.line.setFill(); NSRect(x: close.frame.minX - 5, y: 8 + 5, width: 1, height: 18).fill() }
        let iconX: CGFloat = 8 + 12
        for row in rows() {
            let icon = NSRect(x: iconX, y: row.y + 1, width: 18, height: 18)
            switch row.row {
            case .head:
                detail.color.setFill(); NSBezierPath(continuousRect: NSRect(x: iconX + 2, y: row.y + 4, width: 14, height: 14), radius: 4).fill()
                var y = row.y
                for line in BlockText.lines(detail.title, width: textWidth, font: Self.titleFont) {
                    BlockText.draw(line, at: NSPoint(x: Self.textX, y: y), font: Self.titleFont, color: Theme.text); y += 22.5
                }
                y += 3; BlockText.draw(detail.when, at: NSPoint(x: Self.textX, y: y), font: Self.bodyFont, color: Theme.text)
                if let repeats = detail.repeats { BlockText.draw(repeats, at: NSPoint(x: Self.textX, y: y + 19), font: Self.smallFont, color: Theme.text2) }
            case .meet:
                ThemeIcon.video.draw(in: icon.offsetBy(dx: 0, dy: 6), color: Theme.meet)
                if let url = detail.meetURL {
                    let shown = url.replacingOccurrences(of: "https://", with: "")
                    BlockText.draw(shown, at: NSPoint(x: Self.textX, y: row.y + 36), font: Self.smallFont, color: Theme.text2)
                }
            case .guests:
                ThemeIcon.users.draw(in: icon, color: Theme.text2)
                let title = detail.guestsTitle ?? ""
                BlockText.draw(title, at: NSPoint(x: Self.textX, y: row.y), font: Self.guestsFont, color: Theme.text)
                if let summary = detail.guestsSummary {
                    BlockText.draw(" · " + summary, at: NSPoint(x: Self.textX + PlannerText.width(title, Self.guestsFont), y: row.y + 1.5), font: Self.smallFont, color: Theme.text2)
                }
                var y = row.y + 17 + 6
                for guest in detail.guests {
                    BlockText.avatar(guest.initials, center: NSPoint(x: Self.textX + 11, y: y + 11), color: PlannerPalette.avatar(guest.name))
                    BlockText.draw(guest.name, at: NSPoint(x: Self.textX + 30, y: y + 4), font: Self.smallFont, color: Theme.text)
                    if !guest.role.isEmpty {
                        BlockText.draw(" " + guest.role, at: NSPoint(x: Self.textX + 30 + PlannerText.width(guest.name, Self.smallFont), y: y + 4), font: Self.smallFont, color: Theme.text2)
                    }
                    let mark = NSFont.systemFont(ofSize: 12, weight: .semibold)
                    BlockText.draw(guest.mark, at: NSPoint(x: Self.width - 20 - PlannerText.width(guest.mark, mark), y: y + 4), font: mark, color: guest.accepted ? Theme.ok : Theme.text2)
                    y += 28
                }
            case .notes:
                ThemeIcon.alignLeft.draw(in: icon, color: Theme.text2)
                var y = row.y
                for line in BlockText.lines(detail.notes ?? "", width: textWidth, font: Self.smallFont) {
                    BlockText.draw(line, at: NSPoint(x: Self.textX, y: y + 1), font: Self.smallFont, color: Theme.text); y += 18
                }
            case .task:
                ThemeIcon.link.draw(in: icon.offsetBy(dx: 0, dy: 12), color: Theme.text2)
                guard let task = detail.task else { break }
                let box = NSRect(x: Self.textX, y: row.y, width: textWidth, height: row.height)
                let path = NSBezierPath(continuousRect: box.insetBy(dx: 0.5, dy: 0.5), radius: 8); Theme.line.setStroke(); path.stroke()
                let logo = NSRect(x: box.minX + 10, y: box.midY - 10, width: 20, height: 20)
                if let image = task.logo {
                    NSGraphicsContext.saveGraphicsState(); NSBezierPath(continuousRect: logo, radius: 5).addClip()
                    image.draw(in: logo, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                    NSGraphicsContext.restoreGraphicsState()
                }
                let open = "Ver en lista", openWidth = PlannerText.width(open, Self.smallFont)
                let width = box.width - 40 - openWidth - 20
                BlockText.draw(PlannerText.ellipsized(task.title, width: width, font: Self.taskFont), at: NSPoint(x: box.minX + 40, y: box.minY + 6), font: Self.taskFont, color: Theme.text)
                BlockText.draw(PlannerText.ellipsized(task.subtitle, width: width, font: Self.tinyFont), at: NSPoint(x: box.minX + 40, y: box.minY + 25), font: Self.tinyFont, color: Theme.text2)
                BlockText.draw(open, at: NSPoint(x: box.maxX - 10 - openWidth, y: box.midY - 8), font: Self.smallFont, color: Theme.text2)
            case .blockTasks:
                ThemeIcon.check.draw(in: icon, color: Theme.text2)
                let doneCount = detail.blockTasks.filter(\.done).count, total = detail.blockTasks.count
                let heading = total == 0 ? "Tareas" : doneCount > 0 ? "Tareas · \(doneCount)/\(total)" : "Tareas · \(total)"
                BlockText.draw(heading, at: NSPoint(x: Self.textX, y: row.y), font: Self.guestsFont, color: Theme.text)
                var y = row.y + 17 + (detail.blockTasks.isEmpty ? 0 : 6)
                for (task, controls) in zip(detail.blockTasks, taskControls) where detail.tasksEditable {
                    if task.active {
                        Theme.accent.setFill(); NSBezierPath(ovalIn: NSRect(x: Self.textX - 13, y: y + 10.5, width: 7, height: 7)).fill()
                    }
                    var titleEnd = taskRowTrailing(controls, y: y)
                    if let worked = Self.worked(task) {
                        let width = PlannerText.width(worked, Self.smallFont)
                        BlockText.draw(worked, at: NSPoint(x: titleEnd - width, y: y + 6), font: Self.smallFont, color: task.active ? Theme.accent : Theme.text2)
                        titleEnd -= width + 8
                    }
                    let titleX = Self.textX + 22
                    BlockText.draw(PlannerText.ellipsized(task.title, width: max(20, titleEnd - titleX), font: Self.taskFont),
                                   at: NSPoint(x: titleX, y: y + 5), font: Self.taskFont, color: task.done ? Theme.text2 : Theme.text)
                    y += blockTaskHeight
                }
                for task in detail.blockTasks where !detail.tasksEditable {
                    let trailing = task.trailing, width = trailing.isEmpty ? 0 : PlannerText.width(trailing, Self.smallFont)
                    if task.active {
                        Theme.accent.setFill(); NSBezierPath(ovalIn: NSRect(x: Self.textX - 13, y: y + 10.5, width: 7, height: 7)).fill()
                    }
                    let prefix = task.done ? "✓ " : ""
                    let avail = width > 0 ? textWidth - width - 10 : textWidth
                    BlockText.draw(PlannerText.ellipsized(prefix + task.title, width: max(20, avail), font: Self.taskFont), at: NSPoint(x: Self.textX, y: y + 5),
                                   font: Self.taskFont, color: task.done ? Theme.text2 : Theme.text)
                    if width > 0 {
                        BlockText.draw(trailing, at: NSPoint(x: Self.width - 20 - width, y: y + 6), font: Self.smallFont, color: task.active ? Theme.accent : Theme.text2)
                    }
                    y += blockTaskHeight
                }
            case .doneTasks:
                ThemeIcon.check.draw(in: icon, color: Theme.text2)
                let count = detail.doneTasks.isEmpty ? "" : " · \(detail.doneTasks.count)"
                BlockText.draw("Tareas hechas" + count, at: NSPoint(x: Self.textX, y: row.y), font: Self.guestsFont, color: Theme.text)
                var y = row.y + 17 + 4
                for task in detail.doneTasks.prefix(8) {
                    BlockText.draw(PlannerText.ellipsized("✓ " + task.title, width: textWidth, font: Self.smallFont), at: NSPoint(x: Self.textX, y: y + 1), font: Self.smallFont, color: Theme.text)
                    y += 20
                }
                if detail.doneTasks.count > 8 {
                    BlockText.draw("y \(detail.doneTasks.count - 8) más", at: NSPoint(x: Self.textX, y: y + 1), font: Self.smallFont, color: Theme.text2)
                }
            case .focus:
                // The red mark the block draws on its edge, as this section's icon.
                Theme.error.setFill(); NSBezierPath(continuousRect: NSRect(x: iconX + 7.5, y: row.y + 2, width: 3, height: 14), radius: 1.5).fill()
                let total = detail.focusUses.reduce(0) { $0 + $1.seconds }
                let title = "\(detail.focusUses.count) " + (detail.focusUses.count == 1 ? "distracción" : "distracciones") + " en foco" + PlannerText.separator + PlannerText.seconds(total)
                BlockText.draw(PlannerText.ellipsized(title, width: textWidth, font: Self.guestsFont), at: NSPoint(x: Self.textX, y: row.y), font: Self.guestsFont, color: Theme.error)
                var y = row.y + 17 + 4
                for use in focusRows {
                    let when = PlannerText.clock(use.start, calendar) + " – " + PlannerText.clock(use.end, calendar) + PlannerText.separator + PlannerText.seconds(use.seconds)
                    let whenWidth = PlannerText.width(when, Self.smallFont)
                    BlockText.draw(PlannerText.ellipsized(use.name + (use.iPhone ? " · iPhone" : " · Mac"), width: textWidth - whenWidth - 12, font: Self.smallFont),
                                   at: NSPoint(x: Self.textX, y: y + 1), font: Self.smallFont, color: Theme.text)
                    BlockText.draw(when, at: NSPoint(x: Self.width - 20 - whenWidth, y: y + 1), font: Self.smallFont, color: Theme.text2)
                    y += 20
                }
                if focusMore > 0 { BlockText.draw("y \(focusMore) más", at: NSPoint(x: Self.textX, y: y + 1), font: Self.smallFont, color: Theme.text2) }
            case .done:
                ThemeIcon.history.draw(in: icon, color: Theme.text2)
                BlockText.draw("Lo hecho", at: NSPoint(x: Self.textX, y: row.y), font: Self.guestsFont, color: Theme.text)
                var y = row.y + 17
                if let summary = shownSummary {
                    BlockText.draw(PlannerText.ellipsized(summary, width: textWidth, font: Self.smallFont), at: NSPoint(x: Self.textX, y: y + 1), font: Self.smallFont, color: Theme.error)
                    y += 18
                }
                y += 4
                for app in doneRows {
                    let color = Theme.text
                    let name = app.name + (app.iPhone ? " · iPhone" : ""), minutes = PlannerText.duration(app.minutes)
                    BlockText.draw(PlannerText.ellipsized(name, width: textWidth - 150, font: Self.smallFont), at: NSPoint(x: Self.textX, y: y + 1), font: Self.smallFont, color: color)
                    let right = app.distraction ? Self.width - 20 - PlannerText.width("Permitir aquí", Self.smallFont) - 12 : Self.width - 20
                    BlockText.draw(minutes, at: NSPoint(x: right - PlannerText.width(minutes, Self.smallFont), y: y + 1), font: Self.smallFont, color: app.distraction ? Theme.error : Theme.text2)
                    y += 20
                }
            case .calendar:
                ThemeIcon.calendar.draw(in: icon, color: Theme.text2)
                let width = textWidth - (detail.canRetryMove ? retry.fittingWidth + 8 : 0)
                let label = PlannerText.ellipsized(detail.calendar, width: width, font: Self.smallFont)
                BlockText.draw(label, at: NSPoint(x: Self.textX, y: row.y + 1), font: Self.smallFont, color: Theme.text)
                if let reminder = detail.reminder, !detail.canRetryMove {
                    let offset = PlannerText.width(label, Self.smallFont)
                    BlockText.draw(PlannerText.ellipsized(" · " + reminder, width: width - offset, font: Self.smallFont),
                                   at: NSPoint(x: Self.textX + offset, y: row.y + 1), font: Self.smallFont, color: Theme.text2)
                }
            }
        }
    }
    override func cancelOperation(_ sender: Any?) { onClose() }
}
