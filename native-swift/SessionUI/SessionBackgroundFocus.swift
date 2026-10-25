import AppKit

extension SessionScreen {
    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(nil)
        objective.needsDisplay = true
    }
}
