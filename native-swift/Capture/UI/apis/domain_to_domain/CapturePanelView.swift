import AppKit

/// The ⌘K panel content: one field, the recognised pieces as chips and compact rows driven by ↑ ↓ ⏎ esc.
/// Confirming a row calls its callback and then `onDismiss`; esc only calls `onDismiss`. Either way the
/// field is cleared. Colours follow the effective appearance.
public final class CapturePanelView: NSView, NSTextFieldDelegate {
    public var context: CaptureContext { didSet { refresh() } }
    public var rows: [CaptureRow] { didSet { index = CaptureIndex(rows); refresh() } }
    /// Offers «Cerrar el día» while the day's close is pending.
    public var closeDayAvailable = false { didSet { refresh() } }

    public var onCreateTask: (CaptureTask) -> Void = { _ in }
    public var onCreateRoutine: (RoutineDraft) -> Void = { _ in }
    public var onOpenResult: (CaptureRow) -> Void = { _ in }
    public var onAsk: (String) -> Void = { _ in }
    public var onCloseDay: () -> Void = {}
    public var onDismiss: () -> Void = {}
    public var onHeightChange: (CGFloat) -> Void = { _ in }
    public private(set) var preferredHeight: CGFloat = 0

    public var text: String {
        get { field.stringValue }
        set { field.stringValue = newValue; refresh() }
    }

    let field = CaptureField()
    let chipsView = CaptureChipsView()
    let resultsLabel = CaptureLabel("Tareas", font: CaptureStyle.detailFont)
    let footer = CaptureLabel("↑↓ elegir · ⏎ confirmar · esc cerrar", font: CaptureStyle.detailFont)
    let examples = CaptureLabel("Ejemplos: «llamar a Ana mañana 17:30 #budgy» · «gimnasio cada día 8:00» · «?cuánto dediqué a Budgy»",
                                font: CaptureStyle.detailFont)
    private(set) var lines: [CaptureLine] = []
    private(set) var selection: Int?
    private(set) var rowViews: [CaptureRowView] = []
    private(set) var parse: CaptureParse?
    private var index: CaptureIndex
    var style: CaptureStyle { CaptureStyle(dark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua) }

    static let fieldHeight: CGFloat = 52, footerHeight: CGFloat = 30, listPadding: CGFloat = 6, sectionHeight: CGFloat = 24

    public init(width: CGFloat = 640, context: CaptureContext, rows: [CaptureRow] = []) {
        self.context = context; self.rows = rows; index = CaptureIndex(rows)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 200))
        field.delegate = self
        field.setAccessibilityLabel("Apuntar o buscar")
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Apuntar o buscar")
        for view in [field, chipsView, resultsLabel, footer, examples] as [NSView] { addSubview(view) }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    override public var isFlipped: Bool { true }

    public func focusField() { window?.makeFirstResponder(field) }

    public func reset() { field.stringValue = ""; refresh() }

    // MARK: Keyboard

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): move(1); return true
        case #selector(NSResponder.moveUp(_:)): move(-1); return true
        case #selector(NSResponder.insertNewline(_:)): confirm(); return true
        case #selector(NSResponder.cancelOperation(_:)): reset(); onDismiss(); return true
        default: return false
        }
    }

    public func controlTextDidChange(_ notification: Notification) { refresh() }

    func move(_ step: Int) {
        let selectable = lines.indices.filter { lines[$0].selectable }
        guard let current = selection, let position = selectable.firstIndex(of: current) else { return }
        select(selectable[max(0, min(selectable.count - 1, position + step))])
    }

    func confirm() { if let selection { perform(lines[selection]) } }

    func perform(_ line: CaptureLine) {
        switch line.action {
        case let .createTask(task): onCreateTask(task)
        case let .createRoutine(draft): onCreateRoutine(draft)
        case let .ask(question): onAsk(question)
        case let .open(row): onOpenResult(row)
        case .closeDay: onCloseDay()
        case .problem: return
        }
        reset(); onDismiss()
    }

    private func select(_ index: Int?) {
        selection = index
        for (offset, view) in rowViews.enumerated() { view.selected = offset == index }
    }

    // MARK: Content and layout

    func refresh() {
        let parse = CaptureParser.parse(field.stringValue, context: context)
        self.parse = parse
        lines = CapturePresentation.lines(text: field.stringValue, parse: parse, index: index, closeDayAvailable: closeDayAvailable)
        chipsView.chips = CapturePresentation.chips(parse.details, context: context)
        while rowViews.count < lines.count {
            let position = rowViews.count
            let row = CaptureRowView(line: lines[position]) { [weak self] in
                guard let self, position < self.lines.count else { return }
                self.select(position); self.perform(self.lines[position])
            }
            rowViews.append(row); addSubview(row)
        }
        for (offset, row) in rowViews.enumerated() {
            row.isHidden = offset >= lines.count
            if offset < lines.count { row.line = lines[offset] }
        }
        select(lines.firstIndex(where: \.selectable))
        layoutContent()
    }

    override public func layout() { super.layout(); layoutContent() }

    override public func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); applyStyle() }

    private func applyStyle() {
        let style = self.style
        field.textColor = style.foreground
        field.placeholderAttributedString = NSAttributedString(string: "Apunta, busca con / o pregunta con ?",
                                                               attributes: [.font: CaptureStyle.fieldFont, .foregroundColor: style.muted])
        for row in rowViews { row.style = style }
        for label in [resultsLabel, footer, examples] { label.style = style }
        chipsView.style = style; needsDisplay = true
    }

    private func layoutContent() {
        applyStyle()
        let width = bounds.width
        field.frame = NSRect(x: 18, y: (Self.fieldHeight - 24) / 2, width: width - 36, height: 24)
        var y = Self.fieldHeight + 1
        chipsView.isHidden = chipsView.chips.isEmpty
        if !chipsView.isHidden { chipsView.frame = NSRect(x: 0, y: y, width: width, height: CaptureChipsView.height); y += CaptureChipsView.height }
        examples.isHidden = !lines.isEmpty
        if lines.isEmpty {
            examples.frame = NSRect(x: 18, y: y + 8, width: width - 36, height: 28); y += 44
        } else {
            y += Self.listPadding
            resultsLabel.isHidden = true
            for (offset, line) in lines.enumerated() {
                if line.firstResult && offset > 0 {
                    resultsLabel.isHidden = false
                    resultsLabel.frame = NSRect(x: 18, y: y, width: width - 36, height: Self.sectionHeight); y += Self.sectionHeight
                }
                rowViews[offset].frame = NSRect(x: 0, y: y, width: width, height: CaptureRowView.height); y += CaptureRowView.height
            }
            y += Self.listPadding
        }
        if !lines.contains(where: { $0.firstResult }) || lines.first?.firstResult == true { resultsLabel.isHidden = true }
        footer.frame = NSRect(x: 18, y: y + 1, width: width - 36, height: Self.footerHeight)
        y += 1 + Self.footerHeight
        if y != preferredHeight { preferredHeight = y; onHeightChange(y) }
        needsDisplay = true
    }

    override public func draw(_ dirtyRect: NSRect) {
        let style = self.style
        let panel = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        style.background.setFill(); panel.fill()
        style.line.setStroke(); panel.lineWidth = 1; panel.stroke()
        style.line.setFill()
        NSRect(x: 0, y: Self.fieldHeight, width: bounds.width, height: 1).fill()
        NSRect(x: 0, y: footer.frame.minY - 1, width: bounds.width, height: 1).fill()
    }
}

/// Borderless field whose editor the panel drives with the keyboard.
final class CaptureField: NSTextField {
    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false; isBezeled = false; drawsBackground = false; focusRingType = .none
        font = CaptureStyle.fieldFont; usesSingleLineMode = true; lineBreakMode = .byTruncatingHead
        cell?.isScrollable = true; cell?.wraps = false
    }
    required init?(coder: NSCoder) { fatalError() }
}
