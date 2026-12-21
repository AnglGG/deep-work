import AppKit

/// «+ Añadir tarea» at the top of each tab: a click (or N on the column) opens a field; Intro creates the task
/// for that tab's day (none in the Bandeja), or for the day written at the end («… viernes 10:00»), and keeps the
/// field open for the next one; Esc closes it.
final class TaskAddRow: NSView, NSTextFieldDelegate, PointerCursor {
    let style: TaskStyle
    /// The title typed; the column adds the tab's day.
    var onCreate: (String) -> Void = { _ in }
    /// Where new tasks go («Todoist»), shown in the field's hint.
    var destination = "" { didSet { needsDisplay = true } }
    /// The date the text being typed would get when it differs from the tab's («viernes 13 nov 10:00»).
    var preview: (String) -> String? = { _ in nil }
    /// The day a task gets without a written date, named in the hint («para hoy»); nil leaves it unsaid.
    var defaultDay: String? { didSet { if defaultDay != oldValue { needsDisplay = true } } }
    private(set) var field: NSTextField?
    private lazy var feedback = ControlFeedback(self, scales: false)
    var onResize: () -> Void = {}

    static let collapsedHeight: CGFloat = 36, openHeight: CGFloat = 64

    init(style: TaskStyle) {
        self.style = style
        super.init(frame: NSRect(x: 0, y: 0, width: 300, height: Self.collapsedHeight))
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Añadir tarea")
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    var isOpen: Bool { field != nil }
    var preferredHeight: CGFloat { isOpen ? Self.openHeight : Self.collapsedHeight }
    func pointerCursor(at point: NSPoint) -> NSCursor? { isOpen ? nil : .pointingHand }
    override func accessibilityPerformPress() -> Bool { open(); return true }

    override func mouseDown(with event: NSEvent) { if !isOpen { open() } }

    func open() {
        guard field == nil else { window?.makeFirstResponder(field); return }
        let field = NSTextField(string: "")
        field.isBordered = false; field.isBezeled = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = style.font(13); field.textColor = style.foreground; field.delegate = self
        field.placeholderAttributedString = NSAttributedString(string: "Nombre de la tarea", attributes: [.font: style.font(13), .foregroundColor: style.muted])
        field.setAccessibilityLabel("Nueva tarea"); field.cell?.lineBreakMode = .byTruncatingTail
        addSubview(field); self.field = field
        setAccessibilityElement(false)
        frame.size.height = preferredHeight; needsLayout = true; needsDisplay = true
        onResize()
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(field)
    }

    func close() {
        guard let field else { return }
        field.delegate = nil; field.removeFromSuperview(); self.field = nil
        setAccessibilityElement(true)
        frame.size.height = preferredHeight; needsLayout = true; needsDisplay = true
        onResize()
    }

    func commit() {
        guard let field else { return }
        let title = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { close(); return }
        field.stringValue = ""
        onCreate(title)
    }

    override func layout() {
        super.layout()
        field?.frame = NSRect(x: 20, y: 10, width: bounds.width - 40, height: 20)
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(continuousRect: bounds, radius: 14)
        if let field {
            style.card.setFill(); shape.fill()
            let box = NSBezierPath(continuousRect: field.frame.insetBy(dx: -6, dy: -3), radius: 6)
            style.field.setFill(); box.fill(); box.lineWidth = 1.5; style.active.setStroke(); box.stroke()
            let when = (preview(field.stringValue) ?? defaultDay).map { " para " + $0 } ?? ""
            let hint = "↵ crea" + (destination.isEmpty ? "" : " en \(destination)") + when + " · esc cierra"
            style.line(hint, x: 14, top: 40, width: bounds.width - 28, height: 16, font: style.font(11), color: style.muted)
        } else {
            feedback.fill(shape)
            style.line("+  Añadir tarea", x: 14, top: 0, width: bounds.width - 28, height: bounds.height, font: style.font(13),
                       color: feedback.blend(style.muted, style.foreground))
        }
    }

    func controlTextDidChange(_ notification: Notification) { needsDisplay = true }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): commit(); return true
        case #selector(NSResponder.cancelOperation(_:)): close(); return true
        default: return false
        }
    }
}
