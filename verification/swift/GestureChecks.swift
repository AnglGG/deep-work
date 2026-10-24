import AppKit
import Sessions
@testable import SessionUI

func dialGesture(_ screen: SessionScreen, _ checks: Checks, _ name: String) throws {
    let dial = screen.dial
    func event(_ type: NSEvent.EventType, _ angle: CGFloat) -> NSEvent {
        let radians = angle * .pi / 180
        let point = NSPoint(x: dial.bounds.midX + sin(radians) * dial.bounds.width * 0.4,
                            y: dial.bounds.midY - cos(radians) * dial.bounds.height * 0.4)
        return NSEvent.mouseEvent(with: type, location: dial.convert(point, to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: screen.window!.windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1)!
    }
    dial.mouseDown(with: event(.leftMouseDown, 350))
    dial.mouseDragged(with: event(.leftMouseDragged, 10))
    try checks.expect(name + " relative drag crosses zero without jump", screen.reading.snapshot().configuration.minutes == 50 && dial.held)
    dial.mouseUp(with: event(.leftMouseUp, 10))
    try checks.expect(name + " release commits and clears grip", !dial.held)
    dial.edit()
    dial.editor.stringValue = "1440"
    let accepted = dial.control(dial.editor, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
    try checks.expect(name + " exact native editor commits 1440", accepted && screen.reading.snapshot().configuration.minutes == 1440 && dial.editor.isHidden)
    dial.edit()
    dial.editor.stringValue = "0"
    _ = dial.control(dial.editor, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
    try checks.expect(name + " invalid editor closes without saving and returns local focus",
        dial.editor.isHidden && screen.reading.snapshot().configuration.minutes == 1440 && screen.window?.firstResponder === dial)
    try checks.expect(name + " invalid editor reports legacy duration message", screen.message == "Escribe entre 1 y 1440 minutos")
}
