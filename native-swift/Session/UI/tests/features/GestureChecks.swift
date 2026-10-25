import AppKit
import Sessions
@testable import SessionUI

func gestures(_ screen: SessionScreen, _ checks: Checks) throws {
    let dial = screen.dial
    var feedback: [NSHapticFeedbackManager.FeedbackPattern] = []
    dial.feedback = { feedback.append($0) }
    func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with:.keyDown, location:.zero, modifierFlags:flags, timestamp:0,
            windowNumber:screen.window!.windowNumber, context:nil, characters:"", charactersIgnoringModifiers:"", isARepeat:false, keyCode:code)!
    }
    dial.keyDown(with:key(126, .shift))
    try checks.expect("Shift arrow is exact", screen.durationMinutes == 38)
    try checks.expect("Fine non-detent is silent", feedback.isEmpty)
    dial.keyDown(with:key(126, .command))
    try checks.expect("Command arrow does not edit", screen.durationMinutes == 38)
    dial.keyDown(with:key(119))
    try checks.expect("End selects 180", screen.durationMinutes == 180)
    dial.edit()
    dial.editor.stringValue = "1440"
    _ = dial.control(dial.editor, textView:NSTextView(), doCommandBy:#selector(NSResponder.insertNewline(_:)))
    try checks.expect("Editor confirms maximum", screen.durationMinutes == 1440 && dial.editor.isHidden)
    dial.edit()
    dial.editor.stringValue = "1441"
    _ = dial.control(dial.editor, textView:NSTextView(), doCommandBy:#selector(NSResponder.insertNewline(_:)))
    try checks.expect("Invalid duration closes without commit", dial.editor.isHidden && screen.durationMinutes == 1440)
    try editorRegressions(screen, checks)
    dial.edit()
    dial.editor.stringValue = "37"
    _ = dial.control(dial.editor, textView:NSTextView(), doCommandBy:#selector(NSResponder.moveUp(_:)))
    try checks.expect("Advanced editor arrow steps by one", dial.editor.stringValue == "38")
    dial.controlTextDidEndEditing(Notification(name:NSTextField.textDidEndEditingNotification))
    try checks.expect("Blur confirms exact duration", screen.durationMinutes == 38)
    func mouse(_ type: NSEvent.EventType, _ angle: CGFloat) -> NSEvent {
        let radians = angle * .pi / 180
        let point = NSPoint(x:dial.bounds.midX + sin(radians) * dial.bounds.width * 0.425,
                            y:dial.bounds.midY - cos(radians) * dial.bounds.height * 0.425)
        return NSEvent.mouseEvent(with:type, location:dial.convert(point, to:nil), modifierFlags:[], timestamp:0,
            windowNumber:screen.window!.windowNumber, context:nil, eventNumber:1, clickCount:1, pressure:1)!
    }
    dial.reduceMotion = true
    dial.mouseDown(with:mouse(.leftMouseDown, 350))
    try checks.expect("Pointer dial focus preserves arrows without exterior keyboard ring", screen.window?.firstResponder === dial && !dial.keyboardFocusVisible)
    dial.mouseDragged(with:mouse(.leftMouseDragged, 10))
    try checks.expect("Relative ring gesture crosses zero", screen.durationMinutes == 50 && dial.held)
    try checks.expect("Drag shows legacy end time context", dial.adjusting && dial.adjustmentLabel.hasPrefix("Terminas a las "))
    dial.mouseUp(with:mouse(.leftMouseUp, 10))
    try checks.expect("Reduced motion settles immediately", dial.motion == nil && dial.angle == 100)
    screen.selectDuration(minutes:37)
    dial.scrollWheel(with: WheelSample())
    try checks.expect("Vertical wheel does not change duration", screen.durationMinutes == 37)
    try checks.expect("Vertical wheel does not start adjustment", !dial.adjusting)
    for point in [NSPoint(x:dial.bounds.midX,y:dial.bounds.midY),NSPoint(x:dial.bounds.midX,y:dial.bounds.height*0.075),NSPoint(x:-20,y:0)] {
        let location = dial.convert(point,to:nil), sample = WheelSample()
        sample.sampleLocation = location
        let local = screen.convert(location,from:nil)
        let target = screen.hitTest(screen.convert(local,to:screen.superview))
        target?.scrollWheel(with:sample)
        try checks.expect("Vertical scroll through actual center/ring/background hit preserves minutes", screen.durationMinutes == 37)
    }
    let outside = NSPoint(x:dial.bounds.width+10,y:dial.bounds.midY)
    let down = NSEvent.mouseEvent(with:.leftMouseDown,location:dial.convert(outside,to:nil),modifierFlags:[],timestamp:2,windowNumber:screen.window!.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:1)!
    dial.mouseDown(with:down); dial.mouseDragged(with:mouse(.leftMouseDragged,90)); dial.mouseUp(with:mouse(.leftMouseUp,90))
    try checks.expect("Drag initiated outside ring never edits duration", screen.durationMinutes == 37 && !dial.held)
    screen.selectDuration(minutes:40)
    dial.keyDown(with:key(126))
    try checks.expect("Detent maps to native level change", feedback.last == .levelChange)
    try checks.expect("Keyboard dial focus remains visible", dial.keyboardFocusVisible)
    screen.selectDuration(minutes:37)
}

private final class WheelSample: NSEvent {
    var sampleLocation = NSPoint.zero
    override var locationInWindow: NSPoint { sampleLocation }
    override var type: NSEvent.EventType { .scrollWheel }
    override var scrollingDeltaY: CGFloat { -40 }
    override var scrollingDeltaX: CGFloat { 0 }
    override var timestamp: TimeInterval { 1 }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
}
