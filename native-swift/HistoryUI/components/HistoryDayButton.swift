import AppKit

final class HistoryDayButton: HistoryButton {
    var focused: () -> Void = {}
    var blurred: () -> Void = {}
    var hovered: (Bool) -> Void = { _ in }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovered(true) }
    override func mouseExited(with event: NSEvent) { hovered(false) }
    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { blurred() }; return accepted
    }
    var navigate: (NSEvent) -> Void = { _ in }
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { focused() }
        return accepted
    }
    override func keyDown(with event: NSEvent) {
        if [123, 124, 115, 119, 53].contains(event.keyCode) { navigate(event) }
        else { super.keyDown(with: event) }
    }
}
