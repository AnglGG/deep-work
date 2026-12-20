import AppKit

/// BloquePopover: the card a click on a block or event opens beside it. Pencil, duplicate and trash only on own
/// blocks; «Unirse con Google Meet», guests with their answers, description, the linked task («Abrir ↗») and the
/// calendar with its reminder. Values come worded by the caller; actions leave through the closures.
/// The toolbar stays at the top; the rows sit in `body`, inside a scroll view, so a card taller than the planner's
/// visible height (`maxHeight`, set by the planner) scrolls its rows instead of running off screen.
final class PlannerBlockCard: NSView {
    static let width: CGFloat = 384
    /// The toolbar band: 8 pt padding and the 28 pt buttons. The rows start under it.
    static let headHeight: CGFloat = 8 + 28
    let detail: PlannerBlockDetail
    /// The rows, drawn in their own coordinates (y 0 = just under the toolbar), and the scroll view that holds them.
    let body = PlannerBlockCardBody()
    let scroll = NSScrollView()
    /// The tallest the card may be; its rows scroll inside when they need more.
    var maxHeight: CGFloat = .greatestFiniteMagnitude { didSet { if maxHeight != oldValue { fit() } } }
    var onRetryMove: () -> Void = {}
    lazy var retry = BlockButton("Reintentar", style: .link, label: "Reintentar el cambio de hora en Google Calendar") { [weak self] in self?.onRetryMove() }
    var onEdit: () -> Void = {}, onDuplicate: () -> Void = {}, onDelete: () -> Void = {}, onClose: () -> Void = {}
    var onJoin: (String) -> Void = { _ in }, onOpenTask: (String) -> Void = { _ in }
    /// «Añadir tarea», the last entry of «Tareas del bloque» on own blocks.
    var onAddTasks: () -> Void = {}
    lazy var addTasks = BlockButton("+ Añadir tarea", style: .link, label: "Añadir tarea a este bloque") { [weak self] in self?.onAddTasks() }
    /// One task of «Tareas del bloque».
    struct ListTask: Equatable { var id: String, title: String, done: Bool, active: Bool }
    /// «Tareas del bloque», one list: every task of the block once, by id — its checklist (`blockTasks`) in order, then
    /// those noted as done in it (`doneTasks`) that the checklist does not already have, as done rows.
    lazy var listTasks: [ListTask] = {
        var seen = Set<String>(), result: [ListTask] = []
        for task in detail.blockTasks where seen.insert(task.id).inserted {
            result.append(ListTask(id: task.id, title: task.title, done: task.outcome == .complete, active: task.active))
        }
        for task in detail.doneTasks where seen.insert(task.id).inserted {
            result.append(ListTask(id: task.id, title: task.title, done: true, active: false))
        }
        return result
    }()
    /// The list shows on own blocks (to add) or wherever the block has tasks.
    var showsTasks: Bool { detail.editable || !listTasks.isEmpty }
    /// One check per task (its whole row): an open one completes it in its origin, a done one reopens it (task id,
    /// `.complete` or `.missed` for «pendiente»).
    var onOutcome: (String, PlannerBlockTask.Outcome) -> Void = { _, _ in }
    lazy var checks: [BlockButton] = listTasks.map { task in
        let state = task.done ? "Hecha" : "Pendiente"
        let effect = task.done ? "Pulsa para reabrirla en su origen" : "Pulsa para completarla también en su origen"
        let button = BlockButton("", style: .check(task.done), label: "«\(task.title)» · \(state). \(effect)") { [weak self] in
            self?.onOutcome(task.id, task.done ? .missed : .complete)
        }
        button.toolTip = effect
        return button
    }
    /// A task row of the list, the gap under its heading and the «Añadir tarea» entry.
    static let taskRow: CGFloat = 28, taskHeadGap: CGFloat = 6, addRow: CGFloat = 24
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
        scroll.drawsBackground = false; scroll.contentView.drawsBackground = false
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder; scroll.verticalScrollElasticity = .none
        body.card = self; scroll.documentView = body; addSubview(scroll)
        for button in [edit, duplicate, delete, close] { addSubview(button); button.isHidden = !detail.editable && button !== close }
        if detail.meetURL != nil { body.addSubview(join) }
        if detail.task != nil { body.addSubview(task) }
        for button in checks { body.addSubview(button) }
        if detail.editable { body.addSubview(addTasks) }
        if detail.canRetryMove { body.addSubview(retry) }
        for button in allow { body.addSubview(button) }
        setAccessibilityElement(true); setAccessibilityRole(.popover); setAccessibilityLabel(detail.title)
        fit()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// The rows' whole height (16 pt under the last) and the card's height with nothing capped.
    var contentHeight: CGFloat { (rows().last.map { $0.y + $0.height } ?? 0) + 16 }
    var naturalHeight: CGFloat { Self.headHeight + contentHeight }
    /// Whether the rows scroll because the card is capped.
    var scrolls: Bool { naturalHeight > frame.height + 0.5 }
    /// Sizes the card (capped at `maxHeight`, never under the toolbar and one row), the scroll view under the toolbar
    /// (kept 6 pt off the rounded bottom edge) and the rows.
    func fit() {
        let height = min(naturalHeight, max(Self.headHeight + 80, maxHeight))
        setFrameSize(NSSize(width: Self.width, height: height))
        scroll.frame = NSRect(x: 0, y: Self.headHeight, width: Self.width, height: height - Self.headHeight - 6)
        body.frame = NSRect(x: 0, y: 0, width: Self.width, height: max(contentHeight - 6, scroll.contentSize.height))
        layoutRows()
        needsDisplay = true; body.needsDisplay = true
    }

    enum Row { case head, meet, guests, notes, task, blockTasks, focus, done, calendar }
    /// «N distracciones en foco»: at most six uses, then «y N más».
    var focusRows: [PlannerUse] { Array(detail.focusUses.prefix(6)) }
    var focusMore: Int { max(0, detail.focusUses.count - 6) }
    /// «Lo hecho»'s red summary, unless the focus uses above already tell the distraction one by one.
    var shownSummary: String? { focusRows.isEmpty ? detail.doneSummary : nil }
    /// The planner's calendar, for the uses' hours.
    var calendar = Calendar.current { didSet { needsDisplay = true } }
    /// Each row's top and height in `body` (under the toolbar), laid out like the mockup (rows 14 apart, 12 under the toolbar).
    func rows() -> [(row: Row, y: CGFloat, height: CGFloat)] {
        var result: [(Row, CGFloat, CGFloat)] = [], y: CGFloat = 12
        func add(_ row: Row, _ height: CGFloat) { result.append((row, y, height)); y += height + 14 }
        let title = BlockText.lines(detail.title, width: textWidth, font: Self.titleFont).count
        add(.head, CGFloat(title) * 22.5 + 3 + 16 + (detail.repeats == nil ? 0 : 3 + 15))
        if detail.meetURL != nil { add(.meet, 32 + 4 + 15) }
        if detail.guestsTitle != nil { add(.guests, 17 + CGFloat(detail.guests.count) * (22 + 6)) }
        if let notes = detail.notes, !notes.isEmpty { add(.notes, CGFloat(BlockText.lines(notes, width: textWidth, font: Self.smallFont).count) * 18) }
        if detail.task != nil { add(.task, 46) }
        if showsTasks { add(.blockTasks, 17 + Self.taskHeadGap + CGFloat(listTasks.count) * Self.taskRow + (detail.editable ? Self.addRow : 0)) }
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
    }
    /// The rows' controls, in `body`.
    func layoutRows() {
        for row in rows() {
            switch row.row {
            case .calendar where detail.canRetryMove:
                retry.frame = NSRect(x: Self.width - 20 - retry.fittingWidth, y: row.y - 2, width: retry.fittingWidth, height: 22)
            case .meet: join.frame = NSRect(x: Self.textX, y: row.y, width: join.fittingWidth, height: 32)
            case .task: task.frame = NSRect(x: Self.textX, y: row.y, width: textWidth, height: row.height)
            case .blockTasks:
                var y = row.y + 17 + Self.taskHeadGap
                // The check takes its whole row (box and title), short of «ahora» at the right.
                for (task, check) in zip(listTasks, checks) {
                    let trailing = task.active ? PlannerText.width("ahora", Self.smallFont) + 10 : 0
                    check.frame = NSRect(x: Self.textX, y: y + 2, width: textWidth - trailing, height: 24); y += Self.taskRow
                }
                addTasks.frame = NSRect(x: Self.textX, y: y, width: addTasks.fittingWidth, height: Self.addRow)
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
    }
    /// The rows, drawn by `body` in its coordinates.
    func drawRows(_ dirtyRect: NSRect) {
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
                let count = listTasks.isEmpty ? "" : " · \(listTasks.count)"
                BlockText.draw("Tareas del bloque" + count, at: NSPoint(x: Self.textX, y: row.y), font: Self.guestsFont, color: Theme.text)
                var y = row.y + 17 + Self.taskHeadGap
                for task in listTasks {
                    // The check's box is drawn by its button at the row's left; the title follows it.
                    let trailing = task.active ? "ahora" : "", width = PlannerText.width(trailing, Self.smallFont)
                    let middle = y + 2 + 12
                    // The task Ángel is on now: a dot before it and «ahora» in the accent.
                    if task.active {
                        Theme.accent.setFill(); NSBezierPath(ovalIn: NSRect(x: Self.textX - 13, y: middle - 3.5, width: 7, height: 7)).fill()
                        BlockText.draw(trailing, at: NSPoint(x: Self.width - 20 - width, y: middle - 7.5), font: Self.smallFont, color: Theme.accent)
                    }
                    let room = textWidth - 22 - (task.active ? width + 10 : 0)
                    BlockText.draw(PlannerText.ellipsized(task.title, width: room, font: Self.taskFont), at: NSPoint(x: Self.textX + 22, y: middle - 8.5),
                                   font: Self.taskFont, color: task.done ? Theme.text2 : Theme.text)
                    y += Self.taskRow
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

/// The card's rows, scrolled under its toolbar: the card lays them out and draws them (`layoutRows`, `drawRows`).
final class PlannerBlockCardBody: NSView {
    weak var card: PlannerBlockCard?
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { card?.drawRows(dirtyRect) }
    override func cancelOperation(_ sender: Any?) { card?.onClose() }
}
