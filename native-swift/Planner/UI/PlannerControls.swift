import AppKit

/// Text button with the monochrome capsule of the app; the handler runs on click, Space or VoiceOver press.
final class PlannerButton: NSButton {
    var palette = PlannerPalette() { didSet { needsDisplay = true } }
    var handler: () -> Void
    var plain = false, emphasized = false
    /// A suggested question of the review: left-aligned in a bordered card with «›» at its right.
    var chip = false
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    private(set) var feedback: ControlFeedback!
    init(_ title: String, label: String? = nil, action: @escaping () -> Void) {
        handler = action
        super.init(frame: .zero)
        feedback = ControlFeedback(self)
        self.title = title; isBordered = false; focusRingType = .none; target = self; self.action = #selector(invoke)
        setAccessibilityLabel(label ?? title); toolTip = label
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { handler() }
    override func mouseDown(with event: NSEvent) { feedback.press(true); super.mouseDown(with: event); feedback.press(false) }
    var fittingWidth: CGFloat { PlannerText.width(title, NSFont.systemFont(ofSize: 12, weight: .medium)) + 24 }
    override func draw(_ dirtyRect: NSRect) {
        if chip { drawChip(); return }
        let path = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: bounds.height / 2)
        if emphasized { palette.foreground.setFill(); path.fill() }
        else if !plain { palette.soft.setFill(); path.fill() }
        feedback.fill(path, emphasized ? .primary : .surface)
        let color = emphasized ? palette.onForeground : palette.foreground
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byTruncatingTail
        (title as NSString).draw(in: NSRect(x: 6, y: (bounds.height - 16) / 2 - 1, width: bounds.width - 12, height: 17),
            withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: color, .paragraphStyle: paragraph])
        if window?.firstResponder === self {
            color.setStroke(); let ring = NSBezierPath(continuousRect: bounds.insetBy(dx: 2, dy: 2), radius: bounds.height / 2 - 2)
            ring.lineWidth = 2; ring.stroke()
        }
    }
    private func drawChip() {
        let path = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 8)
        palette.control.setFill(); path.fill(); feedback.fill(path, .surface)
        path.lineWidth = 1; palette.hatchBorder.setStroke(); path.stroke()
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail
        let font = NSFont.systemFont(ofSize: 12)
        (title as NSString).draw(in: NSRect(x: 10, y: (bounds.height - 16) / 2 - 1, width: bounds.width - 27, height: 17),
            withAttributes: [.font: font, .foregroundColor: palette.foreground, .paragraphStyle: paragraph])
        ("›" as NSString).draw(at: NSPoint(x: bounds.width - 15, y: (bounds.height - 16) / 2 - 1), withAttributes: [.font: font, .foregroundColor: palette.muted])
        if window?.firstResponder === self {
            palette.active.setStroke(); let ring = NSBezierPath(continuousRect: bounds.insetBy(dx: 1, dy: 1), radius: 7); ring.lineWidth = 1.5; ring.stroke()
        }
    }
}

/// Segmented selector («Día · 3 días · Semana», «Semana · Mes»): one capsule travels between the options.
final class PlannerSegments: NSView {
    private(set) var buttons: [PlannerButton] = []
    private let capsule = PlannerCapsule()
    var palette = PlannerPalette() { didSet { capsule.palette = palette; buttons.forEach { $0.palette = palette }; needsDisplay = true } }
    var selected: Int { didSet { if selected != oldValue { place(animated: true) } } }
    var onSelect: (Int) -> Void = { _ in }
    override var isFlipped: Bool { true }
    init(_ titles: [String], selected: Int, label: String) {
        self.selected = selected
        super.init(frame: .zero)
        addSubview(capsule)
        for (index, title) in titles.enumerated() {
            let button = PlannerButton(title) { [weak self] in self?.choose(index) }
            button.plain = true; buttons.append(button); addSubview(button)
        }
        setAccessibilityElement(false); setAccessibilityRole(.radioGroup); setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    private func choose(_ index: Int) { selected = index; onSelect(index) }
    var fittingWidth: CGFloat { buttons.reduce(4) { $0 + $1.fittingWidth } }
    override func layout() {
        super.layout()
        var x: CGFloat = 2
        for button in buttons { button.frame = NSRect(x: x, y: 2, width: button.fittingWidth, height: bounds.height - 4); x += button.fittingWidth }
        place(animated: false)
    }
    private func place(animated: Bool) {
        for (index, button) in buttons.enumerated() {
            button.setAccessibilityValue(index == selected ? "seleccionado" : nil)
            button.setAccessibilityRole(.radioButton)
        }
        guard buttons.indices.contains(selected) else { return }
        capsule.move(to: buttons[selected].frame, animated: animated)
    }
    override func draw(_ dirtyRect: NSRect) {
        palette.soft.setFill(); NSBezierPath(continuousRect: bounds, radius: bounds.height / 2).fill()
    }
}

final class PlannerCapsule: NSView {
    var palette = PlannerPalette() { didSet { needsDisplay = true } }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    func move(to target: NSRect, animated: Bool) {
        Motion.stretchIndicator(self, to: target, animated: animated && Motion.canAnimate(self))
    }
    override func draw(_ dirtyRect: NSRect) {
        palette.segment.setFill()
        NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: bounds.height / 2).fill()
    }
}

/// A non-editable text label.
func plannerLabel(_ text: String, size: CGFloat = 12, weight: NSFont.Weight = .regular, wraps: Bool = false) -> NSTextField {
    let field = wraps ? NSTextField(wrappingLabelWithString: text) : NSTextField(labelWithString: text)
    field.font = weight == .regular && !wraps ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
    field.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
    field.drawsBackground = false; field.isBordered = false; field.isEditable = false; field.isSelectable = false
    return field
}
