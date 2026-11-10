import AppKit
import DesktopComposition
@testable import SessionUI

@MainActor func typeObjectiveLocally(_ desktop: DesktopApplication, _ value: String,
                                    _ check: (String, Bool) throws -> Void) throws {
    desktop.session.layoutSubtreeIfNeeded()
    let field = desktop.session.objective, window = field.window!
    let point = field.convert(NSPoint(x: 32, y: field.bounds.midY), to: field.superview?.superview)
    try check("Composed objective is enabled and receives its own hit", field.isEnabled && field.isEditable
        && field.superview?.hitTest(point) === field)
    let location = field.convert(NSPoint(x: 32, y: field.bounds.midY), to: nil)
    func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    }
    let release = Timer(timeInterval: 0.02, repeats: false) { _ in
        MainActor.assumeIsolated { NSApp.postEvent(event(.leftMouseUp), atStart: true) }
    }
    RunLoop.main.add(release, forMode: .common)
    field.mouseDown(with: event(.leftMouseDown))
    release.invalidate()
    // Since the macOS 27 SDK a synthetic press no longer focuses a field in a window that was never shown (as
    // these test windows are, to stay out of sight); the field then takes focus the way a click gives it.
    if field.currentEditor() == nil { window.makeFirstResponder(field) }
    guard let editor = field.currentEditor() as? NSTextView else {
        throw NSError(domain: "Composed objective mouse input opens native editor", code: 1)
    }
    editor.selectAll(nil); editor.insertText(value, replacementRange: editor.selectedRange())
    editor.setSelectedRange(NSRange(location: 1, length: 3))
    desktop.refresh()
    try check("Refresh preserves typed objective and live selection", field.stringValue == value
        && window.firstResponder === editor && editor.selectedRange() == NSRange(location: 1, length: 3))
    window.makeFirstResponder(desktop.session.buttons["start"])
}
