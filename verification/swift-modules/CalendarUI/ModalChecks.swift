import AppKit
@testable import CalendarUI

func modalChecks(_ screen: CalendarScreen, _ window: NSWindow, _ checks: Checks) throws {
    screen.openEditor(nil)
    let editor = screen.editor!
    editor.title.stringValue = "Draft preserved"
    screen.layoutSubtreeIfNeeded()
    // Dispatch local mouse events through the real host hit test, never the global queue.
    for point in [NSPoint(x: 75, y: screen.scroll.frame.minY + 80), NSPoint(x: 20, y: 100),
                  NSPoint(x: editor.frame.midX, y: editor.frame.minY + 35)] {
        let location = screen.convert(point, to: nil)
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: location, modifierFlags: [], timestamp: 1,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        let target = screen.hitTest(point)
        target?.mouseDown(with: down)
        target?.mouseUp(with: down)
        try checks.check("Modal host blocks background and preserves draft", screen.editor === editor && editor.title.stringValue == "Draft preserved")
    }
    screen.closeEditor()
}
