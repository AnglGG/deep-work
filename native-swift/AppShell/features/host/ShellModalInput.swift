import AppKit

extension ShellHostView {
    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard let modal = modalContent() else { return super.hitTest(point) }
        let local = convert(point,from:superview)
        guard bounds.contains(local) else { return nil }
        return modal.hitTest(convert(local,to:modal.superview)) ?? modal
    }
}
