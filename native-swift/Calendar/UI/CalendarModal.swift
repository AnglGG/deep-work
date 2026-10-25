import AppKit

extension CalendarScreen {
    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard let editor else { return super.hitTest(point) }
        guard bounds.contains(convert(point, from: superview)) else { return nil }
        let local = convert(point, from: superview)
        if editor.frame.contains(local) {
            return editor.hitTest(local) ?? editor
        }
        return self
    }
    public override func mouseDown(with event: NSEvent) {
        if editor == nil { window?.makeFirstResponder(self) }
    }
    public override var acceptsFirstResponder: Bool { true }
    public override func cancelOperation(_ sender: Any?) { if editor != nil { closeEditor() } }
}
extension CalendarEditor {
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(title) }
    override func cancelOperation(_ sender: Any?) { screen?.closeEditor() }
}
