import AppKit

/// Asked when a task is dropped on the calendar: how long the new block lasts (or how much attention the task takes
/// inside a block). The proposed minutes are selected, so ↵ accepts them; a chip or typed minutes change them, esc
/// leaves nothing written. It only answers the minutes (`onDone`); the caller writes.
final class PlannerDurationPrompt: NSView {
    static let width: CGFloat = 320
    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .semibold)
    let ask: PlannerDurationAsk
    private(set) var minutes: Int
    var onDone: (Int) -> Void = { _ in }, onCancel: () -> Void = {}
    let field = BlockInput("", placeholder: "Otra: 50 min, 1 h 30", label: "Duración en minutos")
    private(set) var chips: [BlockButton] = []
    lazy var close = BlockButton("", style: .icon(.x), label: "Cerrar (esc)") { [weak self] in self?.onCancel() }
    lazy var cancel = BlockButton("Cancelar", style: .bordered) { [weak self] in self?.onCancel() }
    lazy var confirm = BlockButton(ask.confirm, style: .primary) { [weak self] in self?.commit() }
    var arrowY: CGFloat = 0 { didSet { needsDisplay = true } }
    var arrowRight = true { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    init(_ ask: PlannerDurationAsk) {
        self.ask = ask; minutes = ask.minutes
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        field.onChange = { [weak self] text in
            guard let self, let typed = Self.parse(text) else { return }
            minutes = typed; rebuild()
        }
        field.onEnter = { [weak self] in self?.commit() }
        for view in [field, close, cancel, confirm] as [NSView] { addSubview(view) }
        setAccessibilityElement(true); setAccessibilityRole(.popover); setAccessibilityLabel(ask.title + ": " + ask.task)
        rebuild()
        frame.size.height = 8 + 28 + 2 + 18 + 12 + 30 + 10 + 28 + 8 + 15 + 14 + 32 + 12
    }
    required init?(coder: NSCoder) { fatalError() }

    /// «50», «50 min», «1 h 30», «1h», «1,5 h» → minutes (5…720).
    static func parse(_ text: String) -> Int? {
        let clean = text.lowercased().replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "min", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return nil }
        var value: Double
        if let h = clean.range(of: "h") {
            let hours = Double(clean[..<h.lowerBound].trimmingCharacters(in: .whitespaces)) ?? 0
            let rest = clean[h.upperBound...].trimmingCharacters(in: .whitespaces)
            value = hours * 60 + (rest.isEmpty ? 0 : Double(rest) ?? -1)
            if !rest.isEmpty, Double(rest) == nil { return nil }
        } else if let plain = Double(clean) { value = plain } else { return nil }
        let rounded = Int(value.rounded())
        return (5...720).contains(rounded) ? rounded : nil
    }

    func choose(_ value: Int) { minutes = value; field.text = ""; rebuild() }
    func commit() { onDone(minutes) }

    func rebuild() {
        chips.forEach { $0.removeFromSuperview() }
        chips = ask.choices.map { value in
            let chip = BlockButton(PlannerText.duration(value), style: value == minutes ? .primary : .bordered,
                                   label: PlannerText.duration(value) + (value == minutes ? ", elegida" : "")) { [weak self] in self?.choose(value) }
            addSubview(chip); return chip
        }
        confirm.title = ask.confirm + " · " + PlannerText.duration(minutes)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        close.frame = NSRect(x: Self.width - 8 - 28, y: 8, width: 28, height: 28)
        var x: CGFloat = 20, y: CGFloat = 8 + 28 + 2 + 18 + 12
        for chip in chips {
            let width = max(44, chip.fittingWidth - 8)
            if x + width > Self.width - 20 { x = 20; y += 36 }
            chip.frame = NSRect(x: x, y: y, width: width, height: 28); x += width + 6
        }
        y += 28 + 10
        field.frame = NSRect(x: 20, y: y, width: Self.width - 40, height: 28); y += 28 + 8 + 15 + 14
        confirm.frame = NSRect(x: Self.width - 20 - confirm.fittingWidth, y: y, width: confirm.fittingWidth, height: 32)
        cancel.frame = NSRect(x: confirm.frame.minX - 8 - cancel.fittingWidth, y: y, width: cancel.fittingWidth, height: 32)
        let height = y + 32 + 12
        if frame.height != height { frame.size.height = height }
    }
    override func draw(_ dirtyRect: NSRect) {
        Theme.drawPopover(NSBezierPath(continuousRect: bounds.insetBy(dx: 1, dy: 1), radius: 12))
        let tip = arrowRight ? bounds.maxX - 1 + 6 : bounds.minX + 1 - 6, base = arrowRight ? bounds.maxX - 1 : bounds.minX + 1
        if arrowY > 14 && arrowY < bounds.height - 14 {
            let arrow = NSBezierPath(); arrow.move(to: NSPoint(x: base, y: arrowY - 7)); arrow.line(to: NSPoint(x: tip, y: arrowY)); arrow.line(to: NSPoint(x: base, y: arrowY + 7)); arrow.close()
            Theme.popBackground.setFill(); arrow.fill()
        }
        let width = Self.width - 40 - 28
        BlockText.draw(PlannerText.ellipsized(ask.title, width: width, font: Self.titleFont), at: NSPoint(x: 20, y: 13), font: Self.titleFont, color: Theme.text)
        let small = NSFont.systemFont(ofSize: 12)
        BlockText.draw(PlannerText.ellipsized(ask.task, width: Self.width - 40, font: small), at: NSPoint(x: 20, y: 8 + 28 + 2), font: small, color: Theme.text2)
        BlockText.draw(PlannerText.ellipsized(ask.note, width: Self.width - 40, font: NSFont.systemFont(ofSize: 11)),
                       at: NSPoint(x: 20, y: field.frame.maxY + 8), font: NSFont.systemFont(ofSize: 11), color: Theme.text2)
    }
    override func cancelOperation(_ sender: Any?) { onCancel() }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { commit() } else if event.keyCode == 53 { onCancel() } else { super.keyDown(with: event) }
    }
}
