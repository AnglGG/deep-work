import AppKit

/// BloquePopover: the card a click on a block or event opens beside it. Pencil, duplicate and trash only on own
/// blocks; «Unirse con Google Meet», guests with their answers, description, the linked task («Abrir ↗») and the
/// calendar with its reminder. Values come worded by the caller; actions leave through the closures.
/// The toolbar and, under it, the block's title and time stay fixed at the top (`headerHeight`, a hairline under them
/// while the rows scroll); the rows sit in `body`, inside a scroll view that starts under that header, so a card taller
/// than the planner's visible height (`maxHeight`, set by the planner) scrolls its rows and nothing is drawn under the
/// header. `update(_:)` changes the detail in place: rows keep their controls by task id, the scroll offset and the focus.
final class PlannerBlockCard: NSView {
    static let width: CGFloat = 384
    /// The toolbar band: 8 pt padding and the 28 pt buttons. The title and time sit under it.
    static let headHeight: CGFloat = 8 + 28
    private(set) var detail: PlannerBlockDetail
    /// The rows, drawn in their own coordinates (y 0 = just under the fixed header), and the scroll view that holds them.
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
    private(set) var listTasks: [ListTask] = []
    static func listTasks(_ detail: PlannerBlockDetail) -> [ListTask] {
        var seen = Set<String>(), result: [ListTask] = []
        for task in detail.blockTasks where seen.insert(task.id).inserted {
            result.append(ListTask(id: task.id, title: task.title, done: task.outcome == .complete, active: task.active))
        }
        for task in detail.doneTasks where seen.insert(task.id).inserted {
            result.append(ListTask(id: task.id, title: task.title, done: true, active: false))
        }
        return result
    }
    /// The list shows on own blocks (to add) or wherever the block has tasks.
    var showsTasks: Bool { detail.editable || !listTasks.isEmpty }
    /// One check per task (its whole row): an open one completes it in its origin, a done one reopens it (task id,
    /// `.complete` or `.missed` for «pendiente»). A checkbox for VoiceOver, with its value on or off.
    var onOutcome: (String, PlannerBlockTask.Outcome) -> Void = { _, _ in }
    /// «Sacar del bloque» (task id): the task leaves the block's list and goes back to the tray. Own blocks only: the
    /// row's «×» (shown on hover or focus), its VoiceOver action and ⌫ on the focused row; also on the linked task.
    var onRemove: (String) -> Void = { _ in }
    var removable: Bool { detail.editable }
    private(set) var checks: [BlockButton] = []
    /// The «×» of each row (same order as `checks`), on own blocks; hidden until the row is hovered or focused.
    private(set) var removes: [BlockButton] = []
    /// The «×» of the linked task's box.
    lazy var removeTask = BlockButton("", style: .icon(.x), label: "Sacar del bloque") { [weak self] in
        guard let self, let id = self.detail.task?.id else { return }; self.onRemove(id)
    }
    /// The row under the pointer and the row whose check or «×» has the keyboard focus (task ids).
    private(set) var hoveredTask: String?, focusedTask: String?
    private var controls: [String: (check: BlockButton, remove: BlockButton)] = [:]
    /// A task row of the list, the gap under its heading and the «Añadir tarea» entry.
    static let taskRow: CGFloat = 28, taskHeadGap: CGFloat = 6, addRow: CGFloat = 24
    /// The «×» of a row: 24 pt square at the row's right edge.
    static let removeSize: CGFloat = 24
    /// Room kept at a row's right: the «×» on own blocks, and «ahora» before it on the active task.
    var removeRoom: CGFloat { removable ? Self.removeSize + 2 : 0 }
    func trailing(_ task: ListTask) -> CGFloat { removeRoom + (task.active ? PlannerText.width("ahora", Self.smallFont) + 10 : 0) }
    /// «Permitir aquí» on a distraction of «Lo hecho»: the app's name.
    var onAllow: (String) -> Void = { _ in }
    /// The «Lo hecho» rows shown (at most five) and the «Permitir aquí» link of each distraction among them.
    var doneRows: [PlannerApp] { Array(detail.done.filter { $0.minutes > 0 }.prefix(5)) }
    private(set) var allow: [BlockButton] = []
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
        // The hairline under the fixed header follows the scroll offset.
        scroll.contentView.postsBoundsChangedNotifications = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        center.addObserver(self, selector: #selector(liveScrollStarted), name: NSScrollView.willStartLiveScrollNotification, object: scroll)
        center.addObserver(self, selector: #selector(liveScrollEnded), name: NSScrollView.didEndLiveScrollNotification, object: scroll)
        for button in [edit, duplicate, delete, close] { addSubview(button) }
        for button in [task, removeTask] { button.onFocusChange = { [weak self] _ in self?.focusChanged() } }
        task.onDeleteKey = { [weak self] in self?.removeLinked() }
        removeTask.keepsFocusWhenHidden = true
        setAccessibilityElement(true); setAccessibilityRole(.popover)
        apply(detail)
    }
    required init?(coder: NSCoder) { fatalError() }
    /// The rows come to rest with a whole row under the header: a scroll that ends between two rows settles on the
    /// nearest row's top (`settleScroll`), after a trackpad scroll ends or a moment after any other scroll.
    private var liveScrolling = false, settling = false
    private var settleTimer: Timer?
    @objc private func scrolled() {
        needsDisplay = true
        guard !settling, !liveScrolling, window != nil else { return }
        settleTimer?.invalidate()
        settleTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.settleScroll(animated: true) }
        }
    }
    @objc private func liveScrollStarted() { liveScrolling = true; settleTimer?.invalidate() }
    @objc private func liveScrollEnded() { liveScrolling = false; settleScroll(animated: true) }
    /// Offsets where the rows rest: each section's top 7 pt under the header (as at the top), and each line of a list
    /// (tasks, guests, notes, uses, apps) with the line above wholly out of sight.
    var rawScrollStops: [CGFloat] {
        var stops: [CGFloat] = [0]
        for row in rows() {
            stops.append(row.y - 7)
            switch row.row {
            case .blockTasks:
                let top = row.y + 17 + Self.taskHeadGap
                for index in 0...listTasks.count { stops.append(top + CGFloat(index) * Self.taskRow - 4) }
            case .guests: for index in detail.guests.indices { stops.append(row.y + 17 + 6 + CGFloat(index) * 28 - 4) }
            case .notes:
                let count = BlockText.lines(detail.notes ?? "", width: textWidth, font: Self.smallFont).count
                for index in 1..<max(1, count) { stops.append(row.y + CGFloat(index) * 18 - 1) }
            case .focus: for index in focusRows.indices { stops.append(row.y + 17 + 4 + CGFloat(index) * 20 - 2) }
            case .done:
                let first = row.y + 17 + (shownSummary == nil ? 0 : 18) + 4
                for index in doneRows.indices { stops.append(first + CGFloat(index) * 20 - 2) }
            default: break
            }
        }
        return Array(Set(stops.filter { $0 >= 0 })).sorted()
    }
    /// The resting offsets that the list can reach (the body is as tall as the last one needs).
    var scrollStops: [CGFloat] {
        let most = max(0, body.frame.height - scroll.contentView.bounds.height)
        return rawScrollStops.filter { $0 <= most + 0.5 }
    }
    /// Brings the list to the nearest resting offset; with a focused row, the nearest that keeps it (and its outline) whole.
    func settleScroll(animated: Bool = false) {
        settleTimer?.invalidate(); settleTimer = nil
        guard scrolls else { return }
        let clip = scroll.contentView, current = clip.bounds.minY, height = clip.bounds.height
        var stops = scrollStops
        if let control = focusedControl {
            let frame = control.frame.insetBy(dx: 0, dy: -3)
            let keeping = stops.filter { $0 <= frame.minY && $0 + height >= frame.maxY }
            if !keeping.isEmpty { stops = keeping }
        }
        guard let target = stops.min(by: { abs($0 - current) < abs($1 - current) }), abs(target - current) > 0.25 else { return }
        settling = true; defer { settling = false }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated && !reduce && window?.isVisible == true {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16; context.allowsImplicitAnimation = true
                clip.animator().setBoundsOrigin(NSPoint(x: 0, y: target))
            }
        } else { clip.scroll(to: NSPoint(x: 0, y: target)) }
        scroll.reflectScrolledClipView(clip)
        needsDisplay = true
    }

    /// The same card with new values (a check pressed, a task added or taken out): its rows keep their controls by task
    /// id, so the scroll offset and the focused row stay; a focused row that is gone hands the focus to the next one.
    func update(_ detail: PlannerBlockDetail) {
        let offset = scroll.contentView.bounds.minY
        let focusIndex = focusedTask.flatMap { id in listTasks.firstIndex { $0.id == id } }
        let focused = (window?.firstResponder as? NSView).flatMap { $0.isDescendant(of: self) ? $0 : nil }
        self.detail = detail
        apply(detail)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, min(offset, body.frame.height - scroll.contentView.bounds.height))))
        scroll.reflectScrolledClipView(scroll.contentView)
        settleScroll()
        // The focused row was taken out: the row now in its place (or the last one, or «Añadir tarea») takes the focus.
        if let focused, let window, !focused.isDescendant(of: self) {
            let next: NSView? = checks.isEmpty ? nil : checks[min(focusIndex ?? 0, checks.count - 1)]
            window.makeFirstResponder(next ?? (addTasks.superview != nil ? addTasks : self))
        }
        needsDisplay = true; body.needsDisplay = true
    }

    /// Builds the rows' controls for `detail`, reusing each task's check and «×» by id.
    private func apply(_ detail: PlannerBlockDetail) {
        setAccessibilityLabel(detail.title)
        for button in [edit, duplicate, delete] { button.isHidden = !detail.editable }
        listTasks = Self.listTasks(detail)
        var kept: [String: (check: BlockButton, remove: BlockButton)] = [:]
        for task in listTasks {
            let pair = controls[task.id] ?? makeControls(task.id)
            kept[task.id] = pair
            let state = task.done ? "Hecha" : "Pendiente"
            let effect = task.done ? "Pulsa para reabrirla en su origen" : "Pulsa para completarla también en su origen"
            pair.check.style = .check(task.done)
            pair.check.setAccessibilityLabel("«\(task.title)»")
            pair.check.setAccessibilityHelp(state + ". " + effect)
            pair.check.toolTip = effect
            pair.check.onDeleteKey = removable ? { [weak self] in self?.onRemove(task.id) } : nil
            pair.check.setAccessibilityCustomActions(removable ? [NSAccessibilityCustomAction(name: "Sacar del bloque") { [weak self] in
                self?.onRemove(task.id); return true
            }] : [])
            pair.remove.setAccessibilityLabel("Sacar «\(task.title)» del bloque")
            pair.remove.toolTip = "Sacar del bloque (⌫)"
            if pair.check.superview !== body { body.addSubview(pair.check) }
            if removable { if pair.remove.superview !== body { body.addSubview(pair.remove) } } else { pair.remove.removeFromSuperview() }
        }
        for (id, pair) in controls where kept[id] == nil { pair.check.removeFromSuperview(); pair.remove.removeFromSuperview() }
        controls = kept
        checks = listTasks.compactMap { kept[$0.id]?.check }
        removes = removable ? listTasks.compactMap { kept[$0.id]?.remove } : []
        if let id = focusedTask, kept[id] == nil { focusedTask = nil }
        if let id = hoveredTask, kept[id] == nil, !id.hasPrefix("linked:") { hoveredTask = nil }
        func show(_ view: NSView, _ shown: Bool) { if shown { if view.superview !== body { body.addSubview(view) } } else { view.removeFromSuperview() } }
        show(join, detail.meetURL != nil)
        show(task, detail.task != nil)
        show(removeTask, detail.task != nil && removable)
        task.setAccessibilityCustomActions(detail.task != nil && removable ? [NSAccessibilityCustomAction(name: "Sacar del bloque") { [weak self] in
            self?.removeLinked(); return true
        }] : [])
        removeTask.setAccessibilityLabel(detail.task.map { "Sacar «\($0.title)» del bloque" } ?? "Sacar del bloque")
        removeTask.toolTip = "Sacar del bloque (⌫)"
        show(addTasks, detail.editable)
        show(retry, detail.canRetryMove)
        allow.forEach { $0.removeFromSuperview() }
        allow = doneRows.filter(\.distraction).map { app in
            BlockButton("Permitir aquí", style: .link, label: "Permitir \(app.name) en este bloque") { [weak self] in self?.onAllow(app.name) }
        }
        for button in allow { body.addSubview(button) }
        fit()
    }
    private func makeControls(_ id: String) -> (check: BlockButton, remove: BlockButton) {
        let check = BlockButton("", style: .check(false)) { [weak self] in
            guard let self, let task = self.listTasks.first(where: { $0.id == id }) else { return }
            self.onOutcome(id, task.done ? .missed : .complete)
        }
        let remove = BlockButton("", style: .icon(.x), label: "Sacar del bloque") { [weak self] in self?.onRemove(id) }
        remove.keepsFocusWhenHidden = true
        remove.onDeleteKey = { [weak self] in self?.onRemove(id) }
        for button in [check, remove] { button.onFocusChange = { [weak self] focused in self?.focus(id, focused) } }
        return (check, remove)
    }
    private func removeLinked() { if removable, let id = detail.task?.id { onRemove(id) } }
    private func focus(_ id: String, _ focused: Bool) {
        if focused { focusedTask = id } else if focusedTask == id { focusedTask = nil }
        focusChanged()
    }
    /// A row's «×» shows while the row is hovered or has the focus (its check or the «×» itself).
    func focusChanged() { updateRemoves(); body.needsDisplay = true }
    func hover(_ id: String?) { guard id != hoveredTask else { return }; hoveredTask = id; updateRemoves() }
    private func updateRemoves() {
        for (task, remove) in zip(listTasks, removes) { remove.isHidden = !(task.id == hoveredTask || task.id == focusedTask) }
        let linkedFocus = [task, removeTask].contains { window?.firstResponder === $0 }
        removeTask.isHidden = !(linkedFocus || hoveredTask == detail.task.map { "linked:" + $0.id })
    }
    /// The task row (or the linked task's box) under a point of `body`.
    func taskID(at point: NSPoint) -> String? {
        for row in rows() {
            switch row.row {
            case .task where point.y >= row.y && point.y < row.y + row.height: return detail.task.map { "linked:" + $0.id }
            case .blockTasks:
                let top = row.y + 17 + Self.taskHeadGap
                guard point.y >= top, point.y < top + CGFloat(listTasks.count) * Self.taskRow else { continue }
                return listTasks[Int((point.y - top) / Self.taskRow)].id
            default: continue
            }
        }
        return nil
    }
    /// The row a focused control belongs to, outlined in the card (`drawFocus`).
    var focusedControl: BlockButton? {
        guard let responder = window?.firstResponder as? BlockButton, responder.superview === body else { return nil }
        return (checks + removes + [task, removeTask]).contains { $0 === responder } ? responder : nil
    }

    /// The fixed header: 12 pt under the toolbar, the title (up to its lines) and the time, and half the rows' gap.
    var titleLines: [String] { BlockText.lines(detail.title, width: textWidth, font: Self.titleFont) }
    var headRowHeight: CGFloat { CGFloat(titleLines.count) * 22.5 + 3 + 16 + (detail.repeats == nil ? 0 : 3 + 15) }
    var headerHeight: CGFloat { Self.headHeight + 12 + headRowHeight + 7 }
    /// The rows' whole height (16 pt under the last) and the card's height with nothing capped.
    var contentHeight: CGFloat { (rows().last.map { $0.y + $0.height } ?? 0) + 16 }
    var naturalHeight: CGFloat { headerHeight + contentHeight }
    /// Whether the rows scroll because the card is capped.
    var scrolls: Bool { naturalHeight > frame.height + 0.5 }
    /// Sizes the card (capped at `maxHeight`, never under the header and one row), the scroll view under the header
    /// (kept 6 pt off the rounded bottom edge) and the rows.
    func fit() {
        let height = min(naturalHeight, max(headerHeight + 80, maxHeight))
        setFrameSize(NSSize(width: Self.width, height: height))
        scroll.frame = NSRect(x: 0, y: headerHeight, width: Self.width, height: height - headerHeight - 6)
        // Scrolled to the end, the list also rests on a whole row: the body reaches down to the first resting offset
        // past its content (at most a row of empty room under «Google · …»).
        let clipHeight = scroll.contentSize.height, needed = contentHeight - 6
        let end = needed > clipHeight ? (rawScrollStops.first { $0 >= needed - clipHeight - 0.5 } ?? needed - clipHeight) + clipHeight : clipHeight
        body.frame = NSRect(x: 0, y: 0, width: Self.width, height: max(needed, end))
        layoutRows()
        updateRemoves()
        needsDisplay = true; body.needsDisplay = true
    }

    enum Row { case meet, guests, notes, task, blockTasks, focus, done, calendar }
    /// «N distracciones en foco»: at most six uses, then «y N más».
    var focusRows: [PlannerUse] { Array(detail.focusUses.prefix(6)) }
    var focusMore: Int { max(0, detail.focusUses.count - 6) }
    /// «Lo hecho»'s red summary, unless the focus uses above already tell the distraction one by one.
    var shownSummary: String? { focusRows.isEmpty ? detail.doneSummary : nil }
    /// The planner's calendar, for the uses' hours.
    var calendar = Calendar.current { didSet { needsDisplay = true } }
    /// Each row's top and height in `body` (under the fixed header), laid out like the mockup (rows 14 apart; the first
    /// 7 pt under the header, which keeps the other 7 of that gap).
    func rows() -> [(row: Row, y: CGFloat, height: CGFloat)] {
        var result: [(Row, CGFloat, CGFloat)] = [], y: CGFloat = 7
        func add(_ row: Row, _ height: CGFloat) { result.append((row, y, height)); y += height + 14 }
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
            case .task:
                task.frame = NSRect(x: Self.textX, y: row.y, width: textWidth, height: row.height)
                removeTask.frame = NSRect(x: Self.width - 20 - 10 - Self.removeSize, y: row.y + (row.height - Self.removeSize) / 2, width: Self.removeSize, height: Self.removeSize)
            case .blockTasks:
                var y = row.y + 17 + Self.taskHeadGap
                // The check takes its whole row (box and title), short of «ahora» and the «×» at the right.
                for (index, (task, check)) in zip(listTasks, checks).enumerated() {
                    check.frame = NSRect(x: Self.textX, y: y + 2, width: textWidth - trailing(task), height: 24)
                    if removes.indices.contains(index) {
                        removes[index].frame = NSRect(x: Self.width - 20 - Self.removeSize + 4, y: y + 2, width: Self.removeSize, height: Self.removeSize)
                    }
                    y += Self.taskRow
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
        drawHeader()
    }
    /// The fixed header under the toolbar: the block's colour, title and time (and its repetition); a hairline under it
    /// once the rows have scrolled under it.
    func drawHeader() {
        let iconX: CGFloat = 8 + 12, top = Self.headHeight + 12
        detail.color.setFill(); NSBezierPath(continuousRect: NSRect(x: iconX + 2, y: top + 4, width: 14, height: 14), radius: 4).fill()
        var y = top
        for line in titleLines { BlockText.draw(line, at: NSPoint(x: Self.textX, y: y), font: Self.titleFont, color: Theme.text); y += 22.5 }
        y += 3; BlockText.draw(detail.when, at: NSPoint(x: Self.textX, y: y), font: Self.bodyFont, color: Theme.text)
        if let repeats = detail.repeats { BlockText.draw(repeats, at: NSPoint(x: Self.textX, y: y + 19), font: Self.smallFont, color: Theme.text2) }
        if showsSeparator { Theme.line.setFill(); separatorRect.fill() }
    }
    /// The header's hairline: shown while rows sit under it (the list scrolled down).
    var showsSeparator: Bool { scrolls && scroll.contentView.bounds.minY > 0.5 }
    var separatorRect: NSRect { NSRect(x: 1, y: headerHeight - 1, width: Self.width - 2, height: 1) }
    /// The rows, drawn by `body` in its coordinates.
    func drawRows(_ dirtyRect: NSRect) {
        let iconX: CGFloat = 8 + 12
        for row in rows() {
            let icon = NSRect(x: iconX, y: row.y + 1, width: 18, height: 18)
            switch row.row {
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
                // «Ver en lista» moves left of the «×» on own blocks.
                let openRight = box.maxX - 10 - (removable ? Self.removeSize + 4 : 0)
                let width = box.width - 40 - openWidth - 20 - (removable ? Self.removeSize + 4 : 0)
                BlockText.draw(PlannerText.ellipsized(task.title, width: width, font: Self.taskFont), at: NSPoint(x: box.minX + 40, y: box.minY + 6), font: Self.taskFont, color: Theme.text)
                BlockText.draw(PlannerText.ellipsized(task.subtitle, width: width, font: Self.tinyFont), at: NSPoint(x: box.minX + 40, y: box.minY + 25), font: Self.tinyFont, color: Theme.text2)
                BlockText.draw(open, at: NSPoint(x: openRight - openWidth, y: box.midY - 8), font: Self.smallFont, color: Theme.text2)
            case .blockTasks:
                ThemeIcon.check.draw(in: icon, color: Theme.text2)
                let count = listTasks.isEmpty ? "" : " · \(listTasks.count)"
                BlockText.draw("Tareas del bloque" + count, at: NSPoint(x: Self.textX, y: row.y), font: Self.guestsFont, color: Theme.text)
                var y = row.y + 17 + Self.taskHeadGap
                for task in listTasks {
                    // The check's box is drawn by its button at the row's left; the title follows it.
                    let now = task.active ? "ahora" : "", width = PlannerText.width(now, Self.smallFont)
                    let middle = y + 2 + 12
                    // The task Ángel is on now: a dot before it and «ahora» in the accent.
                    if task.active {
                        Theme.accent.setFill(); NSBezierPath(ovalIn: NSRect(x: Self.textX - 13, y: middle - 3.5, width: 7, height: 7)).fill()
                        BlockText.draw(now, at: NSPoint(x: Self.width - 20 - removeRoom - width, y: middle - 7.5), font: Self.smallFont, color: Theme.accent)
                    }
                    let room = textWidth - 22 - trailing(task)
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
        drawFocus()
    }
    /// The keyboard focus: a 2 pt accent outline around the whole focused row (box and title) or around its «×»;
    /// accent on the popover is ≥ 3:1 in both themes, also with «Aumentar contraste».
    static let focusWidth: CGFloat = 2
    var focusRect: NSRect? {
        guard let control = focusedControl else { return nil }
        if control === task { return control.frame.insetBy(dx: -2, dy: -2) }
        if checks.contains(where: { $0 === control }) { return NSRect(x: control.frame.minX - 6, y: control.frame.minY - 1, width: control.frame.width + 10, height: control.frame.height + 2) }
        return control.frame.insetBy(dx: 1, dy: 1)
    }
    func drawFocus() {
        guard let rect = focusRect else { return }
        let path = NSBezierPath(continuousRect: rect.insetBy(dx: Self.focusWidth / 2, dy: Self.focusWidth / 2), radius: 7)
        path.lineWidth = Self.focusWidth; Theme.accent.setStroke(); path.stroke()
    }
    override func cancelOperation(_ sender: Any?) { onClose() }
}

/// The card's rows, scrolled under its fixed header: the card lays them out and draws them (`layoutRows`, `drawRows`);
/// the pointer over a task row shows its «×».
final class PlannerBlockCardBody: NSView {
    weak var card: PlannerBlockCard?
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { card?.drawRows(dirtyRect) }
    override func cancelOperation(_ sender: Any?) { card?.onClose() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { card?.hover(card?.taskID(at: convert(event.locationInWindow, from: nil))) }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { card?.hover(nil) }
}
