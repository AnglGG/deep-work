import AppKit

extension NativeDial {
    func angleAt(_ event: NSEvent) -> Double {
        let point = convert(event.locationInWindow, from: nil)
        return (atan2(point.x - bounds.midX, -(point.y - bounds.midY)) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }
    override func mouseDown(with event: NSEvent) {
        guard !active else { return }
        let point = convert(event.locationInWindow, from: nil)
        if hypot(point.x - bounds.midX, point.y - bounds.midY) < bounds.width * 0.25 {
            edit()
            return
        }
        window?.makeFirstResponder(self)
        held = true
        previousAngle = angleAt(event)
        dragPosition = Double(minutes * 2)
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard held, !active else { return }
        let next = angleAt(event)
        let delta = (next - previousAngle + 540).truncatingRemainder(dividingBy: 360) - 180
        dragPosition = min(2880, max(2, dragPosition + delta))
        previousAngle = next
        angle = dragPosition
        changed?(DurationRules.drag(from: 0, degrees: dragPosition))
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        held = false
        angle = Double(minutes * 2)
        needsDisplay = true
    }
    override func scrollWheel(with event: NSEvent) {
        guard !active else { return }
        wheelRemainder += min(40, max(-40, Double(event.scrollingDeltaY)))
        if abs(wheelRemainder) >= 40 {
            let direction = wheelRemainder < 0 ? 1 : -1
            changed?(DurationRules.step(minutes, direction: direction, precise: false))
            wheelRemainder += Double(direction * 40)
        }
    }
    override func keyDown(with event: NSEvent) {
        guard !active else { return }
        switch event.keyCode {
        case 123, 125: changed?(DurationRules.step(minutes, direction: -1, precise: event.modifierFlags.contains(.shift)))
        case 124, 126: changed?(DurationRules.step(minutes, direction: 1, precise: event.modifierFlags.contains(.shift)))
        case 115: changed?(5)
        case 119: changed?(180)
        case 36: edit()
        default: super.keyDown(with: event)
        }
    }
    override func accessibilityPerformIncrement() -> Bool {
        guard !active else { return false }
        changed?(min(1440, minutes + 5))
        return true
    }
    override func accessibilityPerformDecrement() -> Bool {
        guard !active else { return false }
        changed?(max(1, minutes - 5))
        return true
    }
}
