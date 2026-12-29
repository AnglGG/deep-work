import AppKit
import MotionSystem

/// The line at the foot of the list that goes from his tasks to nobody's and back: «Sin asignar  5 ›», «‹ Mis tareas  4».
final class TaskSwitch: SpokenButton {
    static let height: CGFloat = 36
    private let style: TaskStyle, run: () -> Void
    private lazy var feedback = ControlFeedback(self, scales: false)
    private(set) var count = 0, back = false
    init(style: TaskStyle, run: @escaping () -> Void) {
        self.style = style; self.run = run
        super.init(frame: .zero)
        isBordered = false; setButtonType(.momentaryChange); target = self; action = #selector(press); _ = feedback
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func press() { run() }
    /// `back`: nobody's are shown, and it goes to his.
    func show(_ count: Int, back: Bool) {
        guard count != self.count || back != self.back || accessibilityLabel()?.isEmpty != false else { return }
        self.count = count; self.back = back
        title = back ? "Mis tareas" : "Sin asignar"
        setAccessibilityLabel("\(title), \(count)"); needsDisplay = true
    }
    override var acceptsFirstResponder: Bool { !isHidden }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        if feedback.amount > 0 || isHighlighted {
            style.hover.withAlphaComponent(isHighlighted ? 1 : feedback.amount).setFill(); NSBezierPath(continuousRect: bounds, radius: 10).fill()
        }
        // The words under the titles of the rows; the number and the arrow at their right edge.
        let left = TaskRowView.leading, right = bounds.width - TaskRowView.trailing, font = style.font(15, .medium)
        func arrow(_ name: String, x: CGFloat) {
            let how = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold).applying(.init(paletteColors: [style.muted]))
            guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(how) else { return }
            image.draw(in: NSRect(x: x, y: ((bounds.height - image.size.height) / 2).rounded(), width: image.size.width, height: image.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        arrow(back ? "chevron.left" : "chevron.right", x: back ? left : right - 8)
        style.line(title, x: back ? left + 16 : left, top: 0, width: right - left - 60, height: bounds.height, font: font, color: style.foreground)
        let number = "\(count)", width = style.width(number, style.font(15))
        style.line(number, x: right - width - (back ? 0 : 16), top: 0, width: width + 1, height: bounds.height, font: style.font(15), color: style.muted)
        if window?.firstResponder === self { KeyboardFocus.outline(bounds, radius: 10) }
    }
    override func drawFocusRingMask() {}
}
