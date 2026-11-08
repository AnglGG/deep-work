import AppKit

/// Text button with the monochrome capsule of the app; the handler runs on click, Space or VoiceOver press.
final class PlannerButton: NSButton {
    var palette = PlannerPalette(dark: false) { didSet { needsDisplay = true } }
    var handler: () -> Void
    var plain = false, emphasized = false
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    init(_ title: String, label: String? = nil, action: @escaping () -> Void) {
        handler = action
        super.init(frame: .zero)
        self.title = title; isBordered = false; focusRingType = .none; target = self; self.action = #selector(invoke)
        setAccessibilityLabel(label ?? title); toolTip = label
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { handler() }
    var fittingWidth: CGFloat { PlannerText.width(title, NSFont.systemFont(ofSize: 12, weight: .medium)) + 24 }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        if emphasized { palette.foreground.setFill(); path.fill() }
        else if !plain { palette.soft.setFill(); path.fill() }
        if isHighlighted { palette.hover.setFill(); path.fill() }
        let color = emphasized ? palette.background : palette.foreground
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byTruncatingTail
        (title as NSString).draw(in: NSRect(x: 6, y: (bounds.height - 16) / 2 - 1, width: bounds.width - 12, height: 17),
            withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: color, .paragraphStyle: paragraph])
        if window?.firstResponder === self {
            color.setStroke(); let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: bounds.height / 2 - 2, yRadius: bounds.height / 2 - 2)
            ring.lineWidth = 2; ring.stroke()
        }
    }
}

/// Segmented selector («Día · 3 días · Semana», «Semana · Mes»): one capsule travels between the options.
final class PlannerSegments: NSView {
    private(set) var buttons: [PlannerButton] = []
    private let capsule = PlannerCapsule()
    var palette = PlannerPalette(dark: false) { didSet { capsule.palette = palette; buttons.forEach { $0.palette = palette }; needsDisplay = true } }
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
        palette.soft.setFill(); NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }
}

final class PlannerCapsule: NSView {
    var palette = PlannerPalette(dark: false) { didSet { needsDisplay = true } }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    func move(to target: NSRect, animated: Bool) {
        Motion.stretchIndicator(self, to: target, animated: animated && Motion.canAnimate(self))
    }
    override func draw(_ dirtyRect: NSRect) {
        palette.background.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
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
