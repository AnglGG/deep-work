import AppKit

/// Light dismissal lives in the Shell. The domain panel only consumes hits in its controls.
final class ShellSoundOverlay: NSView {
    let content: NSView
    var dismiss: () -> Void = {}
    var closing = false
    override var isFlipped: Bool { true }
    init(content: NSView) {
        self.content = content
        super.init(frame: .zero)
        addSubview(content)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func layout() { super.layout(); content.frame = bounds; content.layoutSubtreeIfNeeded() }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, !closing, bounds.contains(convert(point, from: superview)) else { return nil }
        return super.hitTest(point) ?? self
    }
    override func mouseDown(with event: NSEvent) { dismiss() }
    override func cancelOperation(_ sender: Any?) { dismiss() }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { dismiss() } else { super.keyDown(with: event) }
    }
}
