import AppKit

/// «Tareas»: today's tasks, open first, a folded «Hechas N» and a «Nueva tarea» field.
/// Rows are drawn; only the circles are buttons (one per visible row, reused).
final class NotchTasksView: NSView, NSTextFieldDelegate {
    var complete: (String) -> Void = { _ in }
    var create: (String) -> Void = { _ in }
    var editingChanged: (Bool) -> Void = { _ in }
    /// The bin on the hovered row: the task leaves the list at once and is deleted in its origin.
    var delete: (String) -> Void = { _ in }
    var canDelete: () -> Bool = { false }
    /// The rows changed how much room they need (fold, a delete): the notch refits.
    var reshaped: () -> Void = {}
    /// «Deshacer» of the notice over the list.
    var undo: () -> Void = {}
    /// «Tarea eliminada · title» with «Deshacer», over the list right after the bin (composition clears it).
    var undoNotice: ShellNotchUndoNotice? {
        didSet { if oldValue != undoNotice { undoButton.isHidden = undoNotice == nil; needsLayout = true; needsDisplay = true } }
    }
    let undoButton = NotchButton(image: NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: "Deshacer")!, target: nil, action: nil)
    private var undoHandler: NotchHandler?
    /// Deleted here and not yet gone from the feed: hidden at once; a refusal brings the row back with its error.
    private(set) var removing: Set<String> = []
    /// The open task under the pointer: its row shows the bin.
    private(set) var hoveredID: String? { didSet { if oldValue != hoveredID { needsLayout = true; needsDisplay = true } } }
    let trash = NotchTrash()
    private var trashHandler: NotchHandler?
    private var hoverArea: NSTrackingArea?
    private(set) var tasks: [ShellNotchTask] = []
    private var more = 0
    private var canCreate = false
    /// Marked here and not yet confirmed by the organizer: drawn as done at once.
    private(set) var pending: Set<String> = []
    var doneFolded = true { didSet { if oldValue != doneFolded { needsLayout = true; needsDisplay = true; reshaped() } } }
    private var checks: [NotchCheck] = []
    private var checkHandlers: [NotchHandler] = []
    private let fold = NSButton()
    private var foldHandler: NotchHandler?
    let field = NotchField()
    private var resignToken: NSObjectProtocol?
    static let rowHeight: CGFloat = 38, groupHeight: CGFloat = 26, fieldHeight: CGFloat = 40
    /// The undo notice: a 36 pt row and 8 under it.
    static let noticeHeight: CGFloat = 44
    var listTop: CGFloat { undoNotice == nil ? 0 : Self.noticeHeight }
    /// Rows as laid out: a task, the «Hechas» group, or the overflow line.
    enum Row: Equatable { case task(ShellNotchTask), group(done: Int), overflow(Int) }
    private(set) var rows: [(row: Row, y: CGFloat)] = []
    /// Open tasks that did not fit, plus those the organizer left out.
    private(set) var hiddenCount = 0
    override var isFlipped: Bool { true }
    init() {
        super.init(frame: NSRect(origin: .zero, size: ShellNotchView.contentSize))
        wantsLayer = true
        fold.isBordered = false; fold.title = ""; fold.setAccessibilityLabel("Mostrar u ocultar las hechas")
        let handler = NotchHandler { [weak self] in self?.doneFolded.toggle() }
        foldHandler = handler; fold.target = handler; fold.action = #selector(NotchHandler.clicked)
        addSubview(fold)
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = .systemFont(ofSize: 14); field.textColor = .white; field.delegate = self
        field.cell?.isScrollable = true; field.cell?.wraps = false
        field.placeholderAttributedString = NSAttributedString(string: "Nueva tarea", attributes: [
            .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.white.withAlphaComponent(0.5)])
        field.setAccessibilityLabel("Nueva tarea para hoy")
        field.focused = { [weak self] in self?.editingChanged(true) }
        addSubview(field)
        let bin = NotchHandler { [weak self] in
            guard let self, let id = self.trash.taskID, !self.removing.contains(id) else { return }
            self.removing.insert(id); self.hoveredID = nil; self.needsLayout = true; self.needsDisplay = true
            self.delete(id); self.reshaped()
        }
        trashHandler = bin; trash.target = bin; trash.action = #selector(NotchHandler.clicked); trash.isHidden = true
        addSubview(trash)
        undoButton.caption = "Deshacer"; undoButton.pill = true; undoButton.prominent = true; undoButton.isBordered = false
        undoButton.setAccessibilityLabel("Deshacer: recuperar la tarea"); undoButton.toolTip = "Recuperar la tarea eliminada"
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
    /// The open task whose row holds `point`, if deleting is possible.
    func hover(at point: NSPoint) {
        guard canDelete(), bounds.contains(point) else { hoveredID = nil; return }
        hoveredID = rows.first { entry in
            guard case .task(let task) = entry.row, !isDone(task) else { return false }
            return point.y >= entry.y && point.y < entry.y + Self.rowHeight
        }.flatMap { if case .task(let task) = $0.row { task.id } else { nil } }
    }
    /// What the list needs: the undo notice, its rows, the «Hechas» line, the field; «Nada para hoy» is two lines.
    static func height(tasks: [ShellNotchTask], more: Int, canCreate: Bool, folded: Bool, notice: Bool = false,
                       isDone: (ShellNotchTask) -> Bool) -> CGFloat {
        let done = tasks.filter(isDone).count, open = tasks.count - done
        var height: CGFloat = tasks.isEmpty ? 42 : CGFloat(open) * rowHeight + (done > 0 || more > 0 ? groupHeight : 0)
            + (folded ? 0 : CGFloat(done) * rowHeight)
        if notice { height += noticeHeight }
        if canCreate { height += fieldHeight + 8 }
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
        // A confirmed (done or gone) task no longer needs its local mark.
        pending = pending.filter { id in tasks.contains { $0.id == id && !$0.done } }
        // A deleted task stays hidden until the feed drops it, or brings it back with the origin's refusal.
        removing = removing.filter { id in tasks.contains { $0.id == id && $0.error == nil } }
        self.tasks = tasks.filter { !removing.contains($0.id) }; self.more = more; self.canCreate = canCreate
        if let hoveredID, !self.tasks.contains(where: { $0.id == hoveredID }) { self.hoveredID = nil }
        needsLayout = true; needsDisplay = true
    }
    func isDone(_ task: ShellNotchTask) -> Bool { task.done || pending.contains(task.id) }
    override func layout() {
        super.layout()
        let open = tasks.filter { !isDone($0) }, done = tasks.filter { isDone($0) }
        let bottom = bounds.height - (canCreate ? Self.fieldHeight + 8 : 0)
        var result: [(Row, CGFloat)] = [], y: CGFloat = listTop
        let footer = done.isEmpty && more == 0 ? 0 : Self.groupHeight
        var hidden = more
        for (index, task) in open.enumerated() {
            guard y + Self.rowHeight <= bottom - footer else { hidden += open.count - index; break }
            result.append((.task(task), y)); y += Self.rowHeight
        }
        if !done.isEmpty, y + Self.groupHeight <= bottom { result.append((.group(done: done.count), y)); y += Self.groupHeight }
        else if hidden > 0, y + Self.groupHeight <= bottom { result.append((.overflow(hidden), y)); y += Self.groupHeight }
        if !doneFolded { for task in done where y + Self.rowHeight <= bottom { result.append((.task(task), y)); y += Self.rowHeight } }
        rows = result.map { (row: $0.0, y: $0.1) }; hiddenCount = hidden
        var used = 0
        for entry in rows {
            switch entry.row {
            case .task(let task):
                if used == checks.count { makeCheck() }
                let check = checks[used]; used += 1
                check.frame = NSRect(x: 0, y: entry.y + 8, width: 22, height: 22)
                check.taskID = task.id; check.tint = task.tint ?? NSColor.white.withAlphaComponent(0.55)
                check.done = isDone(task); check.isEnabled = !check.done; check.isHidden = false
                check.setAccessibilityLabel(check.done ? "Hecha: " + task.title : "Completar «" + task.title + "»")
                check.needsDisplay = true
            case .group:
                fold.frame = NSRect(x: 0, y: entry.y, width: 140, height: Self.groupHeight); fold.isHidden = false
            case .overflow: break
            }
        }
        for check in checks.dropFirst(used) { check.isHidden = true }
        let hovered = rows.first { if case .task(let task) = $0.row { task.id == hoveredID } else { false } }
        trash.isHidden = hovered == nil
        if let hovered, case .task(let task) = hovered.row {
            trash.taskID = task.id
            trash.frame = NSRect(x: bounds.width - 28, y: hovered.y + 7, width: 24, height: 24)
            trash.setAccessibilityLabel("Borrar «" + task.title + "»"); trash.toolTip = "Borrar en su origen (se puede deshacer)"
        }
        if !rows.contains(where: { if case .group = $0.row { return true } else { return false } }) { fold.isHidden = true }
        field.frame = NSRect(x: 14, y: bounds.height - Self.fieldHeight + 11, width: bounds.width - 28, height: 19)
        field.isHidden = !canCreate
        let undoWidth = undoButton.pillWidth
        undoButton.frame = NSRect(x: bounds.width - undoWidth - 4, y: 4, width: undoWidth, height: 28)
    }
    private func makeCheck() {
        let check = NotchCheck()
        let handler = NotchHandler { [weak self, weak check] in
            guard let self, let id = check?.taskID, !self.pending.contains(id) else { return }
            self.pending.insert(id); self.needsLayout = true; self.needsDisplay = true
            self.complete(id)
        }
        check.target = handler; check.action = #selector(NotchHandler.clicked)
        checks.append(check); checkHandlers.append(handler); addSubview(check)
    }
    override func draw(_ dirtyRect: NSRect) {
        if let notice = undoNotice {
            Theme.white.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: bounds.width, height: 36), xRadius: 12, yRadius: 12).fill()
            let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            let textWidth = ceil((notice.text as NSString).size(withAttributes: [.font: font]).width)
            let room = undoButton.frame.minX - 12 - 8
            NotchText.draw(notice.text, in: NSRect(x: 12, y: 9, width: min(textWidth + 1, room), height: 18), size: 13, weight: .semibold)
            if !notice.detail.isEmpty, textWidth + 8 < room {
                NotchText.draw("· " + notice.detail, in: NSRect(x: 12 + textWidth + 5, y: 9.5, width: room - textWidth - 5, height: 17), size: 12.5,
                    weight: .regular, alpha: 0.55)
            }
        }
        if tasks.isEmpty {
            NotchText.draw("Nada para hoy", in: NSRect(x: 0, y: listTop + 2, width: bounds.width, height: 20), size: 15, weight: .semibold, alignment: .center)
            NotchText.draw(canCreate ? "Escribe abajo la primera" : "Las tareas de hoy aparecerán aquí",
                in: NSRect(x: 0, y: listTop + 26, width: bounds.width, height: 18), size: 12, alpha: 0.5, alignment: .center)
        }
        for entry in rows {
            switch entry.row {
            case .task(let task):
                let done = isDone(task), room = bounds.width - 40 - (task.id == hoveredID ? 32 : 0)
                if task.id == hoveredID {
                    Theme.white.withAlphaComponent(0.06).setFill()
                    NSBezierPath(roundedRect: NSRect(x: -6, y: entry.y + 1, width: bounds.width + 6, height: Self.rowHeight - 2), xRadius: 9, yRadius: 9).fill()
                }
                NotchText.draw(task.title, in: NSRect(x: 34, y: entry.y + 4, width: room, height: 19), size: 14.5,
                    alpha: done ? 0.5 : 1, strike: done)
                if let error = task.error {
                    NotchText.draw(error, in: NSRect(x: 34, y: entry.y + 22, width: room, height: 15), size: 11.5, weight: .regular, color: Theme.error)
                } else {
                    NotchText.draw(task.detail, in: NSRect(x: 34, y: entry.y + 22, width: room, height: 15), size: 11.5,
                        weight: .regular, alpha: 0.5)
                }
            case .group(let count):
                let chevron = NSImage(systemSymbolName: doneFolded ? "chevron.right" : "chevron.down", accessibilityDescription: nil)?
                    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
                        .applying(.init(paletteColors: [NSColor.white.withAlphaComponent(0.62)])))
                chevron?.draw(in: NSRect(x: 4, y: entry.y + 8, width: 10, height: 10), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                NotchText.draw("Hechas", in: NSRect(x: 20, y: entry.y + 5, width: 60, height: 16), size: 12.5, weight: .semibold, alpha: 0.62)
                NotchText.draw("\(count)", in: NSRect(x: 72, y: entry.y + 5, width: 40, height: 16), size: 12.5, weight: .semibold, alpha: 0.4)
                if hiddenCount > 0 { drawOverflow(hiddenCount, y: entry.y) }
            case .overflow(let count): drawOverflow(count, y: entry.y)
            }
        }
        if canCreate {
            NSColor.white.withAlphaComponent(0.06).setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: bounds.height - Self.fieldHeight, width: bounds.width, height: Self.fieldHeight), xRadius: 12, yRadius: 12).fill()
        }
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

/// A task's circle, in its project's color; filled once done.
final class NotchCheck: NSButton {
    var taskID = ""
    var tint: NSColor = .white
    var done = false
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); isBordered = false; title = ""; imagePosition = .noImage }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        let circle = NSRect(x: 2, y: 2, width: 18, height: 18)
        if done {
            tint.setFill(); NSBezierPath(ovalIn: circle).fill()
            let mark = NSBezierPath(); mark.move(to: NSPoint(x: 6.5, y: 11)); mark.line(to: NSPoint(x: 9.5, y: 14)); mark.line(to: NSPoint(x: 15.5, y: 8))
            mark.lineWidth = 2; mark.lineCapStyle = .round; mark.lineJoinStyle = .round; NSColor.black.withAlphaComponent(0.75).setStroke(); mark.stroke()
        } else {
            let ring = NSBezierPath(ovalIn: circle.insetBy(dx: 1, dy: 1)); ring.lineWidth = 2
            tint.setStroke(); ring.stroke()
            if isHighlighted { tint.withAlphaComponent(0.3).setFill(); ring.fill() }
        }
    }
}

/// The bin of a hovered task row.
final class NotchTrash: NSButton {
    var taskID: String?
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); isBordered = false; title = ""; imagePosition = .noImage }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        Theme.error.withAlphaComponent(isHighlighted ? 0.28 : 0.16).setFill()
        NSBezierPath(ovalIn: bounds).fill()
        NSImage(systemSymbolName: "trash", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold).applying(.init(paletteColors: [Theme.error])))?
            .draw(in: bounds.insetBy(dx: 6, dy: 6), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
