import AppKit

extension CalendarScreen {
    public override func keyDown(with event: NSEvent) {
        if startChoice != nil { if event.keyCode == 53 { closeStartChoice() }; return }
        if let editor {
            if event.keyCode == 53 { closeEditor() }
            else if event.modifierFlags.contains(.command), event.keyCode == 36 { editor.save() }
            return
        }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "z" {
            perform { try controller.undo() }; return
        }
        if event.keyCode == 53 { dismissContext(); chooser?.removeFromSuperview(); chooser = nil; return }
        super.keyDown(with: event)
    }
    func closeEditor() {
        let previous = editor; editor = nil
        previous?.controls.forEach { $0.isEnabled = false }; previous?.dismiss(removing: true)
        timeline.selection = nil; render()
        window?.makeFirstResponder(editorNode() ?? self)
    }
    public override func hitTest(_ point: NSPoint) -> NSView? {
        if let choice = startChoice {
            let local = convert(point, from: superview)
            return choice.frame.contains(local) ? (choice.hitTest(local) ?? choice) : (bounds.contains(local) ? self : nil)
        }
        guard let editor else { return super.hitTest(point) }
        guard bounds.contains(convert(point, from: superview)) else { return nil }
        let local = convert(point, from: superview)
        if editor.frame.contains(local) {
            return editor.hitTest(local) ?? editor
        }
        return self
    }
    public override func mouseDown(with event: NSEvent) {
        if editor == nil { dismissContext(restoreFocus: false); window?.makeFirstResponder(self) }
    }
    public override var acceptsFirstResponder: Bool { true }
    public override func cancelOperation(_ sender: Any?) { if startChoice != nil { closeStartChoice() } else if editor != nil { closeEditor() } else { dismissContext() } }
}
extension CalendarEditor {
    override func mouseDown(with event: NSEvent) {}
    override func cancelOperation(_ sender: Any?) { screen?.closeEditor() }
}
