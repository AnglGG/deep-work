import AppKit

extension NativeDial {
    func angleAt(_ event: NSEvent) -> Double {
        let point = convert(event.locationInWindow, from: nil)
        return (atan2(point.x - bounds.midX, -(point.y - bounds.midY)) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }
    override func mouseDown(with event: NSEvent) {
        keyboardFocusVisible = false
        guard !active, !stopwatch, !prepared, editor.isHidden else { return }
        let point = convert(event.locationInWindow, from: nil)
        if hypot(point.x - bounds.midX, point.y - bounds.midY) < bounds.width * 0.25 {
            edit()
            return
        }
        guard abs(hypot(point.x - bounds.midX, point.y - bounds.midY) - bounds.width * 0.425) <= 22 else { return }
        window?.makeFirstResponder(self)
        keyboardFocusVisible = false
        interruptMotion()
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
        change(DurationRules.drag(from: 0, degrees: dragPosition))
        adjustment(true)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        held = false
        adjustment(false)
        settle(from: angle, to: Double(minutes * 2))
        needsDisplay = true
    }
    override func scrollWheel(with event: NSEvent) { super.scrollWheel(with: event) }
    override func keyDown(with event: NSEvent) {
        keyboardFocusVisible = true
        guard !active, !stopwatch, !prepared, editor.isHidden else { return }
        guard !held, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return }
        // Keys are direct manipulation: the change they cause updates the digits in place (marked for the call only, as
        // VoiceOver's), and the adjustment overlay shows for a moment; neither outlasts the key for a later change.
        if [123, 125, 124, 126, 115, 119].contains(event.keyCode) { adjustment(true, delayed: true, delay: 0.65) }
        changingInPlace = true
        defer { changingInPlace = false }
        switch event.keyCode {
        case 123, 125: change(DurationRules.step(minutes, direction: -1, precise: event.modifierFlags.contains(.shift)), fine: event.modifierFlags.contains(.shift))
        case 124, 126: change(DurationRules.step(minutes, direction: 1, precise: event.modifierFlags.contains(.shift)), fine: event.modifierFlags.contains(.shift))
        case 115: change(5)
        case 119: change(180)
        case 36, 49: edit()
        default: super.keyDown(with: event)
        }
    }
    override func accessibilityPerformIncrement() -> Bool {
        guard !active, !stopwatch, !prepared, editor.isHidden else { return false }
        changeInPlace(min(1440, minutes + 5))
        return true
    }
    override func accessibilityPerformDecrement() -> Bool {
        guard !active, !stopwatch, !prepared, editor.isHidden else { return false }
        changeInPlace(max(1, minutes - 5))
        return true
    }
    /// Direct manipulation (VoiceOver ±5, a typed duration): the change it causes does not roll. Only the call itself
    /// is marked, so a value the domain rejects or that changes nothing cannot make a later discrete change unrolled.
    func changeInPlace(_ value: Int) {
        changingInPlace = true
        defer { changingInPlace = false }
        changed?(value)
    }
}
