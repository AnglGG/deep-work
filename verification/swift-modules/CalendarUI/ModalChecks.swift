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
        let target = screen.hitTest(screen.convert(point,to:screen.superview))
        target?.mouseDown(with: down)
        let up = NSEvent.mouseEvent(with:.leftMouseUp,location:location,modifierFlags:[],timestamp:1.1,windowNumber:window.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:0)!
        target?.mouseUp(with: up)
        try checks.check("Modal host blocks background and preserves draft", screen.editor === editor && editor.title.stringValue == "Draft preserved")
    }
    editor.title.stringValue = ""; editor.save()
    try checks.check("Validation error retains same draft and modal", screen.editor === editor && !editor.message.isEmpty)
    let arrow = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:1,windowNumber:window.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:125)!
    editor.keyDown(with:arrow)
    try checks.check("Unhandled modal key stays inside editor responder chain", screen.editor === editor)
    let escape = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:1,windowNumber:window.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:53)!
    editor.keyDown(with:escape)
    try checks.check("Escape closes draft and restores host focus", screen.editor == nil && window.firstResponder === screen)
}
