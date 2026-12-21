import AppKit

/// «Tareas»: today's tasks, open first, a folded «Hechas N» and a «Nueva tarea» field.
/// Rows are drawn; only the circles are buttons (one per visible row, reused). Every row answers the same without a pointer
/// as with it: its circle completes or reopens it (Space/Return, a click, VoiceOver's press); on a focused row ⌫ deletes it
/// and S switches to it, and VoiceOver offers «Completar»/«Reabrir», the switch and «Borrar» as custom actions. The hovered
/// or focused row shows its bin and switch. The rows live in a scroll view (`NotchTaskScroll`): more rows than room (open
/// tasks, an unfolded «Hechas») scroll, so every loaded task can be reached by pointer, keyboard and VoiceOver; «+N más en
/// Deep Work» counts only the tasks the feed left out.
final class NotchTasksView: NSView, NSTextFieldDelegate {
    var complete: (String) -> Void = { _ in }
    var create: (String) -> Void = { _ in }
    var editingChanged: (Bool) -> Void = { _ in }
    /// The bin on the hovered or focused row (or ⌫, or VoiceOver's «Borrar»): the task leaves the list at once and is deleted
    /// in its origin.
    var delete: (String) -> Void = { _ in }
    var canDelete: () -> Bool = { false }
    /// The rows changed how much room they need (fold, a delete): the notch refits.
    var reshaped: () -> Void = {}
    /// «Deshacer» of the notice over the list.
    var undo: () -> Void = {}
    /// «title · borrada» or «title · hecha» with «Deshacer», at the right of the footer right after the change (composition
    /// clears it).
    var undoNotice: ShellNotchUndoNotice? {
        didSet {
            guard oldValue != undoNotice else { return }
            undoButton.isHidden = undoNotice == nil; needsLayout = true; needsDisplay = true
            if let undoNotice { undoButton.setAccessibilityLabel(NotchUndoToast.buttonLabel(undoNotice)); undoButton.toolTip = NotchUndoToast.buttonLabel(undoNotice) }
        }
    }
    let undoButton = NotchButton.undo(label: "Deshacer", tip: "Deshacer")
    /// VoiceOver's view of the drawn toast text, over the rect it is drawn in.
    lazy var noticeText = NotchAccessibleText(view: self)
    private var undoHandler: NotchHandler?
    /// Deleted here and not yet gone from the feed: hidden at once; a refusal brings the row back with its error.
    private(set) var removing: Set<String> = []
    /// The open task under the pointer: its row shows the bin.
    private(set) var hoveredID: String? { didSet { if oldValue != hoveredID { needsLayout = true; needsDisplay = true } } }
    /// The rows (circles, «Hechas», bin and switch) in their scroll view.
    let scroll = NotchTaskScroll()
    let trash = NotchTrash()
    let swap = NotchTrash()
    var switchTitle: String? { didSet { if oldValue != switchTitle { needsLayout = true; needsDisplay = true } } }
    var switchTask: (String) -> Void = { _ in }
    private var switchHandler: NotchHandler?
    private var trashHandler: NotchHandler?
    private var hoverArea: NSTrackingArea?
    private(set) var tasks: [ShellNotchTask] = []
    private var more = 0
    private var canCreate = false
    /// The pending operation of each task, shared with Bloque (`ShellNotchView.marks`): a press here or there draws the
    /// state asked for at once, and the circle takes no other press until its answer (`ShellNotchView.settle`) or the
    /// timeout; no feed releases it.
    var marks = NotchTaskMarks()
    /// The origin refused the last change of a task (`settle` with a reason, or «Sin respuesta»): drawn on its own line
    /// under the row, until the task changes, is pressed again or leaves.
    var refusals: [String: String] { marks.refusals }
    /// Marked done (here or in Bloque) and not yet answered, among this list's tasks.
    var pending: Set<String> { Set(marks.pending.filter { id, done in done && tasks.contains { $0.id == id } }.keys) }
    /// Reopened (a done task's circle) and not yet answered, among this list's tasks.
    var reopening: Set<String> { Set(marks.pending.filter { id, done in !done && tasks.contains { $0.id == id } }.keys) }
    /// What a row shows on its refusal line: the origin's refusal of a delete (the feed's) or of the last press.
    func refusal(_ task: ShellNotchTask) -> String? { task.error ?? marks.refusals[task.id] }
    /// The row says «pendiente de sincronizar» on its second line: its last answer was queued (and no refusal shows).
    func isQueued(_ task: ShellNotchTask) -> Bool { refusal(task) == nil && marks.isQueued(task.id) }
    /// A row's height: title and details, and the second line while it has a refusal or «pendiente de sincronizar».
    func rowHeight(_ task: ShellNotchTask) -> CGFloat { Self.rowHeight + (refusal(task) != nil || isQueued(task) ? NotchRefusalLine.height : 0) }
    /// The done state VoiceOver last heard for each task: a circle announces a change of value only when it really changes.
    private var exposed: [String: Bool] = [:]
    var doneFolded = true {
        didSet {
            guard oldValue != doneFolded else { return }
            unfolding = !doneFolded; needsLayout = true; needsDisplay = true; reshaped()
        }
    }
    /// «Hechas» was just unfolded: the next layout scrolls its done tasks into view.
    private var unfolding = false
    /// The focused row last brought into view, so a layout (a hover, a feed) never fights a scroll by hand.
    private var revealedFocus: (view: ObjectIdentifier, y: CGFloat)?
    private var checks: [NotchCheck] = []
    private var checkHandlers: [NotchHandler] = []
    private let fold = NotchFoldButton()
    private var foldHandler: NotchHandler?
    let field = NotchField()
    private var resignToken: NSObjectProtocol?
    static let rowHeight: CGFloat = 46, groupHeight: CGFloat = 28, fieldHeight: CGFloat = 28
    /// The footer: «+ Nueva tarea» on the left and the undo notice on the right, 4 under the list.
    static let footerHeight: CGFloat = fieldHeight + 4
    /// The scroll view reaches `pad` left of the list (the focused row's wash) and `trail` right of it (its scroller clear
    /// of the bin).
    static let pad: CGFloat = 6, trail: CGFloat = 8
    /// The task being worked on in the block: its row says «Ahora».
    var activeID: String? { didSet { if oldValue != activeID { needsLayout = true; needsDisplay = true } } }
    var listTop: CGFloat { 0 }
    /// Rows as laid out (y in the rows' document): a task, the «Hechas» group, or the overflow line.
    enum Row: Equatable { case task(ShellNotchTask), group(done: Int), overflow(Int) }
    private(set) var rows: [(row: Row, y: CGFloat)] = []
    /// Tasks the organizer left out (every loaded one has a row).
    private(set) var hiddenCount = 0
    /// More rows than room: the rows scroll.
    private(set) var scrolls = false
    /// The circles of the shown rows, in order.
    var circles: [NotchCheck] { checks.filter { !$0.isHidden } }
    override var isFlipped: Bool { true }
    init() {
        super.init(frame: NSRect(origin: .zero, size: ShellNotchView.contentSize))
        wantsLayer = true
        addSubview(scroll)
        scroll.rows.drawRows = { [weak self] in self?.drawRows() }
        scroll.restOffsets = { [weak self] in
            guard let self else { return [] }
            let band = scroll.band
            return rows.map { $0.y - band }
        }
        fold.isBordered = false; fold.title = ""; fold.setAccessibilityLabel("Hechas"); fold.setAccessibilityHelp("Mostrar u ocultar las hechas")
        fold.revealed = { [weak self] frame in self?.scroll.reveal(frame) }
        let handler = NotchHandler { [weak self] in self?.doneFolded.toggle() }
        foldHandler = handler; fold.target = handler; fold.action = #selector(NotchHandler.clicked)
        scroll.rows.addSubview(fold)
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = .systemFont(ofSize: 14, weight: .medium); field.textColor = .white; field.delegate = self
        field.cell?.isScrollable = true; field.cell?.wraps = false
        field.placeholderAttributedString = NSAttributedString(string: "Nueva tarea", attributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.78)])
        field.setAccessibilityLabel("Nueva tarea para hoy")
        field.focused = { [weak self] in self?.editingChanged(true) }
        addSubview(field)
        let bin = NotchHandler { [weak self] in
            guard let self, let id = self.trash.taskID else { return }
            _ = self.deleteTask(id)
        }
        trashHandler = bin; trash.target = bin; trash.action = #selector(NotchHandler.clicked); trash.isHidden = true
        scroll.rows.addSubview(trash)
        let change = NotchHandler { [weak self] in
            guard let self, !swap.isHidden, let id = swap.taskID else { return }
            _ = switchTo(id)
        }
        switchHandler = change; swap.target = change; swap.action = #selector(NotchHandler.clicked)
        swap.isSwitch = true; swap.isHidden = true; scroll.rows.addSubview(swap)
        let undoHandler = NotchHandler { [weak self] in self?.undo() }
        self.undoHandler = undoHandler; undoButton.target = undoHandler; undoButton.action = #selector(NotchHandler.clicked)
        undoButton.isHidden = true; addSubview(undoButton)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area); hoverArea = area
    }
    override func mouseMoved(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseEntered(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hoveredID = nil }
    /// The open task whose row holds `point` (the list's coordinates), if deleting is possible.
    func hover(at point: NSPoint) {
        guard canDelete() || switchTitle != nil, bounds.contains(point), scroll.frame.contains(point) else { hoveredID = nil; return }
        let point = scroll.rows.convert(point, from: self)
        hoveredID = rows.first { entry in
            guard case .task(let task) = entry.row, !isDone(task) else { return false }
            return point.y >= entry.y && point.y < entry.y + rowHeight(task)
        }.flatMap { if case .task(let task) = $0.row { task.id } else { nil } }
    }
    /// What the list needs: the undo notice, its rows (a refused one with its refusal's line), the «Hechas» line, the
    /// field; «Nada para hoy» is two lines.
    static func height(tasks: [ShellNotchTask], more: Int, canCreate: Bool, folded: Bool, notice: Bool = false,
                       isDone: (ShellNotchTask) -> Bool, refused: (ShellNotchTask) -> Bool = { $0.error != nil }) -> CGFloat {
        let done = tasks.filter(isDone).count, open = tasks.count - done
        let lines = tasks.filter { refused($0) && (!folded || !isDone($0)) }.count
        var height: CGFloat = tasks.isEmpty ? 42 : CGFloat(open) * rowHeight + (done > 0 || more > 0 ? groupHeight : 0)
            + (folded ? 0 : CGFloat(done) * rowHeight) + CGFloat(lines) * NotchRefusalLine.height
        if canCreate || notice { height += footerHeight }
        return height
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    deinit { if let resignToken { NotificationCenter.default.removeObserver(resignToken) } }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let resignToken { NotificationCenter.default.removeObserver(resignToken) }
        resignToken = window.map { window in
            // Leaving the panel (another app, a click outside) ends the typing.
            NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                self?.endEditing()
            }
        }
    }
    func update(tasks: [ShellNotchTask], more: Int, canCreate: Bool) {
        // The marks are the notch's (`ShellNotchView.feedChanged` filters them): a pending press survives any feed.
        // A deleted task stays hidden until the feed drops it, or brings it back with the origin's refusal.
        removing = removing.filter { id in tasks.contains { $0.id == id && $0.error == nil } }
        self.tasks = tasks.filter { !removing.contains($0.id) }; self.more = more; self.canCreate = canCreate
        if let hoveredID, !self.tasks.contains(where: { $0.id == hoveredID }) { self.hoveredID = nil }
        needsLayout = true; needsDisplay = true
    }
    func isDone(_ task: ShellNotchTask) -> Bool { marks.shown(task.id, feed: task.done) }
    /// The row sits under «Hechas»: done and answered. A completion still waiting for its answer stays with the open rows,
    /// drawn done with its saving cue, and moves under «Hechas» once `settle` answers (`NotchTaskMarks.listedDone`).
    func isListedDone(_ task: ShellNotchTask) -> Bool { marks.listedDone(task.id, feed: task.done) }
    /// Rows under «Hechas» whose change waits to reach its origin («pendiente de sincronizar»): counted in its header while
    /// it is folded.
    private(set) var queuedDone = 0
    /// «1 pendiente de sincronizar», «3 pendientes de sincronizar».
    static func queuedSummary(_ count: Int) -> String { "\(count) " + (count == 1 ? "pendiente" : "pendientes") + " de sincronizar" }
    /// The folded «Hechas» header's summary of its queued rows («· 1 pendiente de sincronizar»); nil unfolded or with none.
    var foldedQueuedSummary: String? { doneFolded && queuedDone > 0 ? "· " + Self.queuedSummary(queuedDone) : nil }
    /// Where the header draws «Hechas», its count and the folded summary (rows' coordinates, from the group row's top).
    func groupLayout(count: Int, y: CGFloat) -> (count: NSRect, summary: NSRect?) {
        let countWidth = NotchText.width("\(count)", size: 12.5)
        let countRect = NSRect(x: 72, y: y + 6, width: max(40, countWidth + 2), height: 16)
        guard foldedQueuedSummary != nil else { return (countRect, nil) }
        let left = countRect.minX + countWidth + 6
        let right = bounds.width - (hiddenCount > 0 ? NotchText.width("+\(hiddenCount) más en Deep Work", size: 12, weight: .regular) + 12 : 0)
        return (countRect, NSRect(x: left, y: y + 6.5, width: max(0, right - left), height: 16))
    }
    /// The task whose circle has keyboard focus (only while the panel is key, as the ring).
    var focusedID: String? {
        guard let check = window?.firstResponder as? NotchCheck, checks.contains(where: { $0 === check }), !check.isHidden,
              NotchKeyboard.showsFocus(check) else { return nil }
        return check.taskID
    }
    /// The row that shows its bin and switch and the faint wash: the hovered one, else the one with keyboard focus (open
    /// tasks only, as hovering).
    var highlightedID: String? {
        if let hoveredID { return hoveredID }
        guard canDelete() || switchTitle != nil, let id = focusedID, tasks.contains(where: { $0.id == id && !isDone($0) }) else { return nil }
        return id
    }
    /// What a circle does: completes an open task, reopens a done one (composition's `complete` toggles). Nothing while the
    /// last press of that task (here or in Bloque) waits for its answer.
    @discardableResult func toggle(_ id: String) -> Bool {
        guard let task = tasks.first(where: { $0.id == id }), marks.press(id, wanted: !isDone(task)) else { return false }
        marksChanged()
        complete(id); return true
    }
    /// The shared marks changed (a press, an answer, a timeout, a feed): the rows redraw and the notch refits, as a
    /// refusal's line comes or goes.
    func marksChanged() { needsLayout = true; needsDisplay = true; reshaped() }
    /// The bin, ⌫ or «Borrar»: an open task leaves the list at once and is deleted in its origin (with «Deshacer»).
    @discardableResult func deleteTask(_ id: String) -> Bool {
        guard canDelete(), !removing.contains(id), let task = tasks.first(where: { $0.id == id }), !isDone(task) else { return false }
        removing.insert(id); marks.clearRefusal(id); tasks.removeAll { $0.id == id }; hoveredID = nil; needsLayout = true; needsDisplay = true
        delete(id); reshaped(); return true
    }
    /// The switch, S or VoiceOver's action: the block works on this open task now.
    @discardableResult func switchTo(_ id: String) -> Bool {
        guard switchTitle != nil, id != activeID, let task = tasks.first(where: { $0.id == id }), !isDone(task) else { return false }
        switchTask(id); return true
    }
    /// What a focused row answers from the keyboard, for its circle's VoiceOver help.
    func keyboardHelp(for task: ShellNotchTask) -> String {
        let done = isDone(task)
        var keys = ["Espacio o Retorno: " + (done ? "reabrir" : "completar")]
        if !done, canDelete() { keys.append("⌫: borrar (se puede deshacer)") }
        if !done, let switchTitle, task.id != activeID { keys.append("S: " + switchTitle.lowercased()) }
        return keys.joined(separator: " · ")
    }
    /// What VoiceOver reads for a task's checkbox (its value says done or not): the title, its project and origin, «en
    /// curso» for the task being worked on and the origin's refusal, so two tasks with the same title read apart; while its
    /// press waits «guardando», and after a queued answer «pendiente de sincronizar».
    static func accessibleName(_ task: ShellNotchTask, done: Bool, active: Bool, refusal: String?, saving: Bool = false, queued: Bool = false) -> String {
        let name = [task.title, task.detail.isEmpty ? nil : task.detail, !done && active ? "en curso" : nil].compactMap { $0 }.joined(separator: ", ")
        let note = refusal ?? (saving ? savingText : queued ? NotchQueuedLine.text : nil)
        return name + (note.map { ". " + $0 } ?? "")
    }
    /// The muted word after a row's details while its press waits for the answer.
    static let savingText = "guardando…"
    /// A done row's details (and Bloque's suffix of a done row): muted, still legible (white at 0.5 on black, about 5:1).
    static let doneDetailAlpha: CGFloat = 0.5
    override func layout() {
        super.layout()
        var open = tasks.filter { !isListedDone($0) }
        let done = tasks.filter { isListedDone($0) }
        queuedDone = done.filter { isQueued($0) }.count
        let bottom = bounds.height - (canCreate || undoNotice != nil ? Self.footerHeight : 0)
        let room = max(0, bottom - listTop)
        // Every loaded task has a row: the open ones, the «Hechas» line (or «+N más» for tasks left out) and, unfolded, the
        // done ones. More than the room holds: they scroll, with a band at each end for its mask.
        let line = !done.isEmpty || more > 0
        let total = (open + (doneFolded ? [] : done)).reduce(0) { $0 + rowHeight($1) } + (line ? Self.groupHeight : 0)
        let scrolls = total > room + 0.5
        let band = scrolls ? NotchBlockList.fade : 0
        // Scrolling, the viewport holds whole task rows between its bands (as Bloque's), so a mask never cuts a title.
        let fit = max(1, Int((room - 2 * band) / Self.rowHeight))
        let viewport = scrolls ? 2 * band + CGFloat(fit) * Self.rowHeight : room
        var result: [(Row, CGFloat)] = [], y = band
        let hidden = more
        if scrolls {
            // The task being worked on is seen without scrolling: it takes the last whole row of the first view when it
            // would fall below.
            if let index = open.firstIndex(where: { $0.id == activeID }), index >= fit { open.insert(open.remove(at: index), at: fit - 1) }
        }
        for task in open { result.append((.task(task), y)); y += rowHeight(task) }
        if !done.isEmpty { result.append((.group(done: done.count), y)); y += Self.groupHeight }
        else if hidden > 0 { result.append((.overflow(hidden), y)); y += Self.groupHeight }
        if !doneFolded { for task in done { result.append((.task(task), y)); y += rowHeight(task) } }
        rows = result.map { (row: $0.0, y: $0.1) }; hiddenCount = hidden; self.scrolls = scrolls
        let scrollFrame = NSRect(x: -Self.pad, y: listTop, width: bounds.width + Self.pad + Self.trail, height: viewport)
        if scroll.frame != scrollFrame { scroll.frame = scrollFrame }
        // Scrolling, the end too rests on a row's top under the top band (as every rest does), so the top edge never cuts a
        // row through its title; the room left under the last row stays empty.
        let end = y + band
        let lastRest = rows.map { $0.y - band }.first { $0 >= end - viewport - 0.5 } ?? max(0, end - viewport)
        scroll.update(contentHeight: scrolls ? max(end, lastRest + viewport) : room, band: band, pad: Self.pad)
        // Just unfolded: «Hechas» goes up to the top band so its done tasks fill the room (as far as the end allows).
        if unfolding {
            unfolding = false
            if scrolls, let group = rows.first(where: { if case .group = $0.row { true } else { false } }) { scroll.scroll(to: group.y - band) }
        }
        // Focus follows its task by id when the rows move (completing, reopening, a delete); a task that left keeps it on
        // the row that took its place, else on the last circle.
        let focused = (window?.firstResponder as? NotchCheck).flatMap { check in checks.contains { $0 === check } ? check : nil }
        let focusedTask = focused?.taskID
        var used = 0
        for entry in rows {
            switch entry.row {
            case .task(let task):
                if used == checks.count { makeCheck() }
                let check = checks[used]; used += 1
                check.frame = NSRect(x: 0, y: entry.y + 12, width: 22, height: 22)
                check.taskID = task.id; check.tint = task.tint ?? NSColor.white.withAlphaComponent(0.55)
                check.done = isDone(task); check.isEnabled = true; check.isHidden = false; check.saving = marks.isPending(task.id)
                check.setAccessibilityLabel(Self.accessibleName(task, done: check.done, active: task.id == activeID, refusal: refusal(task),
                                                                saving: check.saving, queued: isQueued(task)))
                var actions = [NSAccessibilityCustomAction(name: check.done ? "Reabrir" : "Completar") { [weak self] in self?.toggle(task.id) ?? false }]
                if let switchTitle, !check.done, task.id != activeID {
                    actions.append(NSAccessibilityCustomAction(name: switchTitle) { [weak self] in self?.switchTo(task.id) ?? false })
                }
                if !check.done, canDelete() {
                    actions.append(NSAccessibilityCustomAction(name: "Borrar") { [weak self] in self?.deleteTask(task.id) ?? false })
                }
                check.setAccessibilityCustomActions(actions)
                check.setAccessibilityHelp(keyboardHelp(for: task))
                check.needsDisplay = true
            case .group(let count):
                // The fold answers over the whole header, its queued summary included.
                let summary = groupLayout(count: count, y: entry.y).summary
                let summaryEnd = summary.map { $0.minX + min($0.width, NotchText.width(foldedQueuedSummary ?? "", size: 12, weight: .regular) + 4) } ?? 0
                fold.frame = NSRect(x: 0, y: entry.y, width: max(140, summaryEnd), height: Self.groupHeight); fold.isHidden = false
                fold.setAccessibilityExpanded(!doneFolded)
                fold.setAccessibilityLabel("Hechas, \(count)" + (doneFolded && queuedDone > 0 ? ", " + Self.queuedSummary(queuedDone) : ""))
                fold.setAccessibilityHelp("Mostrar u ocultar las hechas")
            case .overflow: break
            }
        }
        for check in checks.dropFirst(used) { check.isHidden = true; check.saving = false }
        if !rows.contains(where: { if case .group = $0.row { return true } else { return false } }) { fold.isHidden = true }
        // VoiceOver hears a circle's value change only when its task's state really changes (not when a row is reused).
        let shown = checks.prefix(used)
        for task in tasks {
            let now = isDone(task)
            if let was = exposed[task.id], was != now, let check = shown.first(where: { $0.taskID == task.id }) { NotchAnnouncer.changed(check) }
            exposed[task.id] = now
        }
        exposed = exposed.filter { id, _ in tasks.contains { $0.id == id } }
        if let focused, let focusedTask, let window {
            if let same = shown.first(where: { $0.taskID == focusedTask }) {
                if same !== focused { window.makeFirstResponder(same) }
            } else if focused.isHidden {
                window.makeFirstResponder(shown.last ?? (fold.isHidden ? nil : fold))
            }
        }
        // The focused row stays in view when it moves (not on every layout, so a scroll by hand stays where it is).
        if let responder = window?.firstResponder as? NSView, responder.superview === scroll.rows, !responder.isHidden {
            let key = (view: ObjectIdentifier(responder), y: responder.frame.minY)
            if revealedFocus?.view != key.view || revealedFocus?.y != key.y {
                revealedFocus = key
                // A circle brings its whole row, the refusal's line included.
                let row = (responder as? NotchCheck).flatMap { check in rows.first { if case .task(let task) = $0.row { task.id == check.taskID } else { false } } }
                if let row, case .task(let task) = row.row { scroll.reveal(NSRect(x: 0, y: row.y, width: bounds.width, height: rowHeight(task))) }
                else { scroll.reveal(responder is NotchCheck ? responder.frame.insetBy(dx: 0, dy: -12) : responder.frame) }
            }
        } else { revealedFocus = nil }
        let hovered = rows.first { if case .task(let task) = $0.row { task.id == highlightedID } else { false } }
        trash.isHidden = hovered == nil || !canDelete()
        swap.isHidden = true; swap.taskID = nil
        if let hovered, case .task(let task) = hovered.row {
            if let switchTitle, task.id != activeID, !isDone(task) {
                swap.isHidden = false; swap.taskID = task.id
                swap.setAccessibilityLabel(switchTitle + " · " + task.title); swap.toolTip = switchTitle + " (S)"
                swap.frame = NSRect(x: bounds.width - (trash.isHidden ? 34 : 64), y: hovered.y + 10, width: 26, height: 26)
            }
            trash.taskID = task.id
            trash.frame = NSRect(x: bounds.width - 34, y: hovered.y + 10, width: 26, height: 26)
            trash.setAccessibilityLabel("Borrar «" + task.title + "»"); trash.toolTip = "Borrar en su origen (⌫; se puede deshacer)"
        }
        undoButton.frame = NotchUndoToast.pillFrame(in: NSRect(x: 0, y: bounds.height - Self.fieldHeight, width: bounds.width, height: NotchUndoToast.height),
                                                    width: undoButton.pillWidth)
        let fieldRight = undoNotice == nil ? bounds.width - 8 : noticeRect.minX - 8
        field.frame = NSRect(x: 34, y: bounds.height - Self.fieldHeight + 5, width: max(40, fieldRight - 34), height: 19)
        field.isHidden = !canCreate
        scroll.rows.needsDisplay = true
    }
    private func makeCheck() {
        let check = NotchCheck()
        let handler = NotchHandler { [weak self, weak check] in
            guard let self, let id = check?.taskID else { return }
            self.toggle(id)
        }
        check.target = handler; check.action = #selector(NotchHandler.clicked)
        // ⌫ (or ⌦) deletes the focused row's task and S switches to it; Space and Return stay the circle's press.
        check.keyAction = { [weak self, weak check] event in
            guard let self, let check, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
            if event.keyCode == 51 || event.keyCode == 117 { return self.deleteTask(check.taskID) }
            if event.charactersIgnoringModifiers?.lowercased() == "s" { return self.switchTo(check.taskID) }
            return false
        }
        check.focusChanged = { [weak self] in self?.needsLayout = true; self?.needsDisplay = true }
        checks.append(check); checkHandlers.append(handler); scroll.rows.addSubview(check)
    }
    override func draw(_ dirtyRect: NSRect) {
        if tasks.isEmpty {
            NotchText.draw("Nada para hoy", in: NSRect(x: 0, y: listTop + 2, width: bounds.width, height: 20), size: 15, weight: .semibold, alignment: .center)
            NotchText.draw(canCreate ? "Escribe abajo la primera" : "Las tareas de hoy aparecerán aquí",
                in: NSRect(x: 0, y: listTop + 26, width: bounds.width, height: 18), size: 12, alpha: 0.5, alignment: .center)
        }
        let footer = bounds.height - Self.fieldHeight
        if canCreate {
            NSImage(systemSymbolName: "plus", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .medium).applying(.init(paletteColors: [NSColor.white.withAlphaComponent(0.78)])))?
                .draw(in: NSRect(x: 4, y: footer + 7, width: 14, height: 14), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        if let notice = undoNotice { NotchUndoToast.draw(notice, in: noticeRect, pillLeft: undoButton.frame.minX) }
    }
    /// The rows, drawn in the scroll view's document (`NotchTaskRows`; its x is the list's).
    func drawRows() {
        for entry in rows {
            switch entry.row {
            case .task(let task):
                let highlighted = task.id == highlightedID
                let done = isDone(task), room = bounds.width - 40 - (highlighted ? (trash.isHidden ? 0 : 32) + (swap.isHidden ? 0 : 30) : 0)
                if highlighted {
                    Theme.white.withAlphaComponent(0.06).setFill()
                    NSBezierPath(roundedRect: NSRect(x: -6, y: entry.y + 1, width: bounds.width + 6, height: rowHeight(task) - 2), xRadius: 9, yRadius: 9).fill()
                }
                NotchText.draw(task.title, in: NSRect(x: 34, y: entry.y + 5, width: room, height: 20), size: 15,
                    alpha: done ? 0.5 : 1, strike: done)
                let meta = NSRect(x: 34, y: entry.y + 25, width: room, height: 16)
                if let error = refusal(task) {
                    // The refusal on its own line under the details, the row's whole width (clear of the bin and the switch,
                    // which stay beside the title and details): title and origin keep their lines.
                    NotchRefusalLine.draw(error, in: refusalRect(y: entry.y))
                } else if isQueued(task) {
                    // Accepted here, reaching its origin later: the same slot, muted, not a warning.
                    NotchQueuedLine.draw(in: refusalRect(y: entry.y))
                }
                // While its press waits: «guardando…» after the details, muted, on the same line (the row keeps its height).
                let saving = marks.isPending(task.id)
                let detail = saving ? (task.detail.isEmpty ? Self.savingText : task.detail + " · " + Self.savingText) : task.detail
                if !done, task.id == activeID {
                    let now = "Ahora", font = NSFont.systemFont(ofSize: 12, weight: .semibold)
                    let width = ceil((now as NSString).size(withAttributes: [.font: font]).width)
                    NotchText.draw(now, in: NSRect(x: meta.minX, y: meta.minY, width: width + 1, height: meta.height), size: 12, weight: .semibold, color: Theme.ok)
                    NotchText.draw(" · " + detail, in: NSRect(x: meta.minX + width, y: meta.minY, width: meta.width - width, height: meta.height),
                        size: 12, weight: .regular, alpha: 0.6)
                } else {
                    NotchText.draw(detail, in: meta, size: 12, weight: .regular, alpha: done && !saving ? Self.doneDetailAlpha : 0.6)
                }
            case .group(let count):
                let chevron = NSImage(systemSymbolName: doneFolded ? "chevron.right" : "chevron.down", accessibilityDescription: nil)?
                    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
                        .applying(.init(paletteColors: [NSColor.white.withAlphaComponent(0.62)])))
                chevron?.draw(in: NSRect(x: 4, y: entry.y + 9, width: 10, height: 10), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                NotchText.draw("Hechas", in: NSRect(x: 20, y: entry.y + 6, width: 60, height: 16), size: 12.5, weight: .semibold, alpha: 0.67)
                let group = groupLayout(count: count, y: entry.y)
                NotchText.draw("\(count)", in: group.count, size: 12.5, weight: .medium, alpha: 0.55)
                // Folded over rows still on their way to the origin: say so, muted, so nothing pending hides.
                if let summary = foldedQueuedSummary, let rect = group.summary, rect.width > 20 {
                    NotchText.draw(NotchText.fitted(summary, width: rect.width - 2, size: 12, weight: .regular), in: rect, size: 12, weight: .regular, alpha: 0.6)
                }
                if hiddenCount > 0 { drawOverflow(hiddenCount, y: entry.y) }
            case .overflow(let count): drawOverflow(count, y: entry.y)
            }
        }
    }
    /// A row's refusal line, under its details, from the title's left edge to the list's right edge.
    func refusalRect(y: CGFloat) -> NSRect { NSRect(x: 34, y: y + Self.rowHeight - 3, width: bounds.width - 34, height: 16) }
    /// The toast at the right of the footer, as wide as its text and «Deshacer» (at most the footer's width less «+ Nueva tarea»).
    var noticeRect: NSRect {
        guard let notice = undoNotice else { return .zero }
        let width = min(bounds.width - (canCreate ? 150 : 0), NotchUndoToast.width(notice, pill: undoButton.pillWidth))
        return NSRect(x: bounds.width - width, y: bounds.height - Self.fieldHeight, width: width, height: NotchUndoToast.height)
    }
    private func drawOverflow(_ count: Int, y: CGFloat) {
        NotchText.draw("+\(count) más en Deep Work", in: NSRect(x: bounds.width - 220, y: y + 5, width: 220, height: 16), size: 12, weight: .regular,
            alpha: 0.5, alignment: .right)
    }
    // MARK: Nueva tarea
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) {
            let title = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty { create(title) }
            field.stringValue = ""; endEditing(); return true
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) { field.stringValue = ""; endEditing(); return true }
        return false
    }
    func controlTextDidEndEditing(_ notification: Notification) { editingChanged(false) }
    func endEditing() {
        guard field.currentEditor() != nil else { return }
        window?.makeFirstResponder(nil); editingChanged(false)
    }
}


/// The text field reports focus as soon as it is clicked, before any typing, so the notch stays open.
final class NotchField: NSTextField {
    var focused: () -> Void = {}
    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { focused() }
        return accepted
    }
}

/// A task's circle, in its project's color; filled once done. Pressing it completes an open task and reopens a done one.
/// VoiceOver reads it as a checkbox, as the block card's: its label names the task (`NotchTasksView.accessibleName`) and
/// its value is 1 when done, 0 when open. While its press waits for the answer (`saving`) it is drawn not operable: the
/// state asked for at `savingAlpha`, under a thin arc that turns once a second; with Reduce Motion a still dashed ring.
final class NotchCheck: NSButton {
    var taskID = ""
    var tint: NSColor = .white
    var done = false { didSet { if oldValue != done { setAccessibilityValue(NSNumber(value: done ? 1 : 0)) } } }
    /// The circle's state when its press waits for the answer drawn at this opacity, so it reads as not operable.
    static let savingAlpha: CGFloat = 0.4
    /// Reduce Motion: the saving cue stands still (checks override it; the system's setting in the app).
    static var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// The press of this circle's task waits for its answer: drawn dimmed with the saving cue.
    var saving = false { didSet { if oldValue != saving { needsDisplay = true; updateSpin() } } }
    /// The turning arc's redraws while saving and shown (about 30 a second, only this 22 pt circle).
    private(set) var spin: Timer?
    /// Where the arc starts (radians): the time, so every saving circle turns together.
    static var spinAngle: () -> CGFloat = { CGFloat(Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)) * 2 * .pi }
    private func updateSpin() {
        let turning = saving && !isHidden && window != nil && !Self.reduceMotion()
        guard turning != (spin != nil) else { return }
        spin?.invalidate(); spin = nil
        guard turning else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.needsDisplay = true }
        RunLoop.main.add(timer, forMode: .common); spin = timer
    }
    override var isHidden: Bool { didSet { if oldValue != isHidden { updateSpin() } } }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); updateSpin() }
    deinit { spin?.invalidate() }
    /// Keys a focused circle answers besides Space and Return (Tareas: ⌫ deletes, S switches); true when it acted.
    var keyAction: ((NSEvent) -> Bool)?
    /// The circle took or lost keyboard focus: its row redraws its highlight.
    var focusChanged: () -> Void = {}
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { NotchKeyboard.accepts(self) }
    override var canBecomeKeyView: Bool { NotchKeyboard.accepts(self) }
    override var needsPanelToBecomeKey: Bool { false }
    override func keyDown(with event: NSEvent) {
        if keyAction?(event) == true { return }
        if !NotchKeyboard.activate(self, event) { super.keyDown(with: event) }
    }
    /// Tab into a row of a scrolled list (Bloque's checklist, an unfolded «Hechas») brings the whole row into view, clear of
    /// the edge fades.
    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            if let list = enclosingScrollView as? NotchBlockList { list.reveal(frame) }
            else if let list = enclosingScrollView as? NotchTaskScroll { list.reveal(frame.insetBy(dx: 0, dy: -12)) }
            else { _ = scrollToVisible(bounds.insetBy(dx: 0, dy: -3)) }
            needsDisplay = true; focusChanged()
        }
        return accepted
    }
    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { needsDisplay = true; focusChanged() }
        return resigned
    }
    override init(frame: NSRect) {
        super.init(frame: frame); isBordered = false; title = ""; imagePosition = .noImage
        setAccessibilityRole(.checkBox); setAccessibilityValue(NSNumber(value: 0))
    }
    override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
    override func accessibilityValue() -> Any? { NSNumber(value: done ? 1 : 0) }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        let circle = NSRect(x: 2, y: 2, width: 18, height: 18)
        let alpha = saving ? Self.savingAlpha : 1
        if done {
            tint.withAlphaComponent(tint.alphaComponent * alpha).setFill(); NSBezierPath(ovalIn: circle).fill()
            let mark = NSBezierPath(); mark.move(to: NSPoint(x: 6.5, y: 11)); mark.line(to: NSPoint(x: 9.5, y: 14)); mark.line(to: NSPoint(x: 15.5, y: 8))
            mark.lineWidth = 2; mark.lineCapStyle = .round; mark.lineJoinStyle = .round; NSColor.black.withAlphaComponent(0.75).setStroke(); mark.stroke()
        } else {
            let ring = NSBezierPath(ovalIn: circle.insetBy(dx: 1, dy: 1)); ring.lineWidth = 2
            tint.withAlphaComponent(tint.alphaComponent * alpha).setStroke(); ring.stroke()
            if isHighlighted && !saving { tint.withAlphaComponent(0.3).setFill(); ring.fill() }
        }
        if saving { drawSavingCue() }
        if NotchKeyboard.showsFocus(self) {
            Theme.white.setStroke(); let focus = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.75, dy: 0.75)); focus.lineWidth = 1.5; focus.stroke()
        }
    }
}

extension NotchCheck {
    /// The saving cue around the circle: a thin quarter arc turning with `spinAngle`, or with Reduce Motion a still dashed
    /// ring; muted white, so it reads as «working» over any project colour.
    func drawSavingCue() {
        let center = NSPoint(x: bounds.midX, y: bounds.midY), radius = bounds.width / 2 - 1
        let path = NSBezierPath(); path.lineWidth = 1.5; path.lineCapStyle = .round
        Theme.white.withAlphaComponent(0.85).setStroke()
        if Self.reduceMotion() {
            path.appendOval(in: NSRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
            path.setLineDash([2, 3], count: 2, phase: 0)
        } else {
            let start = Self.spinAngle() * 180 / .pi
            path.appendArc(withCenter: center, radius: radius, startAngle: start, endAngle: start + 100)
        }
        path.stroke()
    }
}

/// The bin of a hovered task row.
final class NotchTrash: NSButton {
    var isSwitch = false
    var taskID: String?
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); isBordered = false; title = ""; imagePosition = .noImage }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        let color = isSwitch ? NSColor.white : Theme.error
        color.withAlphaComponent(isHighlighted ? 0.28 : 0.16).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        NSImage(systemSymbolName: isSwitch ? "arrow.left.arrow.right" : "trash", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold).applying(.init(paletteColors: [color])))?
            .draw(in: bounds.insetBy(dx: 7, dy: 7), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
