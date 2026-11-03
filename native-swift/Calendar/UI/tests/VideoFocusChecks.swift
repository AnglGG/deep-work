import AppKit
@testable import CalendarUI

func videoFocusChecks(_ screen: CalendarScreen, _ window: NSWindow, _ checks: Checks) throws {
    let node = screen.timeline.nodes.first!
    try checks.check("Calendar card uses only its monochrome focus indicator", node.focusRingType == .none)
    screen.scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, node.frame.minY - 80)))
    screen.scroll.reflectScrolledClipView(screen.scroll.contentView)
    let point = node.convert(NSPoint(x: 10, y: min(22, node.bounds.midY)), to: nil)
    let target = screen.hitTest(screen.superview!.convert(point, from: nil))
    try checks.check("Calendar card text hit remains one control", target === node)
    func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 1,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    }
    target?.mouseDown(with: event(.leftMouseDown)); target?.mouseUp(with: event(.leftMouseUp))
    try checks.check("Single click selects without opening editor", screen.selected?.eventID == node.event.eventID && screen.editor == nil)
    screen.buttons["edit-plan"]!.performClick(nil)
    screen.layoutSubtreeIfNeeded()
    let editor = screen.editor!
    try checks.check("Card text click opens real editable title", editor.title.isEditable && editor.title.isSelectable)
    try checks.check("Calendar title disables native blue ring", editor.title.focusRingType == .none)
    let text = editor.title.currentEditor() as! NSTextView
    let selection = (text.selectedTextAttributes[.backgroundColor] as! NSColor).usingColorSpace(.deviceRGB)!
    try checks.check("Legitimate title selection is monochrome", abs(selection.redComponent-selection.blueComponent) < 0.001)
    text.selectAll(nil); text.insertText("Edited locally", replacementRange: text.selectedRange())
    screen.refresh()
    try checks.check("Calendar refresh preserves native draft and selection", editor.title.stringValue == "Edited locally" && editor.title.currentEditor() === text)
    text.setSelectedRange(NSRange(location: 0, length: 4))
    for (appearance, expected) in [(NSAppearance.Name.darkAqua, CGFloat(0.38)), (.aqua, 0.75)] {
        window.appearance = NSAppearance(named: appearance)
        screen.layoutSubtreeIfNeeded()
        var color = NSColor.clear
        text.effectiveAppearance.performAsCurrentDrawingAppearance {
            color = (text.selectedTextAttributes[.backgroundColor] as! NSColor).usingColorSpace(.deviceRGB)!
        }
        try checks.check("Live theme change restyles selection without changing draft or range: color \(color), expected \(expected), range \(text.selectedRange()), field \(editor.title.effectiveAppearance.name), text \(text.effectiveAppearance.name)",
            abs(color.redComponent - expected) < 0.001 && text.selectedRange() == NSRange(location: 0, length: 4)
            && editor.title.stringValue == "Edited locally")
        window.makeFirstResponder(editor.expectation)
        let shared = editor.expectation.currentEditor() as! NSTextView
        var next = NSColor.clear
        shared.effectiveAppearance.performAsCurrentDrawingAppearance {
            next = (shared.selectedTextAttributes[.backgroundColor] as! NSColor).usingColorSpace(.deviceRGB)!
        }
        try checks.check("Next field configures shared field editor for current theme", shared === text && abs(next.redComponent - expected) < 0.001)
        window.makeFirstResponder(editor.title); text.setSelectedRange(NSRange(location: 0, length: 4))
    }
    screen.closeEditor()
}
