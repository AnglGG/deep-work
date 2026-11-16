import AppKit

/// «Tareas»: today's tasks, open first, a folded «Hechas N» and a «Nueva tarea» field.
/// Rows are drawn; only the circles are buttons (one per visible row, reused).
final class NotchTasksView: NSView, NSTextFieldDelegate {
    var complete: (String) -> Void = { _ in }
    var create: (String) -> Void = { _ in }
    var editingChanged: (Bool) -> Void = { _ in }
    private(set) var tasks: [ShellNotchTask] = []
    private var more = 0
    private var canCreate = false
    /// Marked here and not yet confirmed by the organizer: drawn as done at once.
    private(set) var pending: Set<String> = []
    var doneFolded = true { didSet { if oldValue != doneFolded { needsLayout = true; needsDisplay = true } } }
    private var checks: [NotchCheck] = []
    private var checkHandlers: [NotchHandler] = []
    private let fold = NSButton()
    private var foldHandler: NotchHandler?
    let field = NotchField()
    private var resignToken: NSObjectProtocol?
    static let rowHeight: CGFloat = 38, groupHeight: CGFloat = 26, fieldHeight: CGFloat = 40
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
        self.tasks = tasks; self.more = more; self.canCreate = canCreate
        needsLayout = true; needsDisplay = true
    }
    func isDone(_ task: ShellNotchTask) -> Bool { task.done || pending.contains(task.id) }
    override func layout() {
        super.layout()
        let open = tasks.filter { !isDone($0) }, done = tasks.filter { isDone($0) }
        let bottom = bounds.height - (canCreate ? Self.fieldHeight + 8 : 0)
        var result: [(Row, CGFloat)] = [], y: CGFloat = 0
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
        if !rows.contains(where: { if case .group = $0.row { return true } else { return false } }) { fold.isHidden = true }
        field.frame = NSRect(x: 14, y: bounds.height - Self.fieldHeight + 11, width: bounds.width - 28, height: 19)
        field.isHidden = !canCreate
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
        if tasks.isEmpty {
            NotchText.draw("Nada para hoy", in: NSRect(x: 0, y: 60, width: bounds.width, height: 20), size: 15, weight: .semibold, alignment: .center)
            NotchText.draw(canCreate ? "Escribe abajo la primera" : "Las tareas de hoy aparecerán aquí",
                in: NSRect(x: 0, y: 84, width: bounds.width, height: 18), size: 12, alpha: 0.5, alignment: .center)
        }
        for entry in rows {
            switch entry.row {
            case .task(let task):
                let done = isDone(task)
                NotchText.draw(task.title, in: NSRect(x: 34, y: entry.y + 4, width: bounds.width - 40, height: 19), size: 14.5,
                    alpha: done ? 0.5 : 1, strike: done)
                NotchText.draw(task.detail, in: NSRect(x: 34, y: entry.y + 22, width: bounds.width - 40, height: 15), size: 11.5,
                    weight: .regular, alpha: 0.5)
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
