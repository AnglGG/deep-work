import AppKit
@testable import SessionUI

func buttonRaster(_ button: NSButton) -> Data {
    let bitmap = button.bitmapImageRepForCachingDisplay(in: button.bounds)!
    button.cacheDisplay(in: button.bounds, to: bitmap)
    return bitmap.representation(using: .png, properties: [:])!
}
func opaqueWidth(_ data: Data) -> Int {
    let image = NSBitmapImageRep(data: data)!
    return (0..<image.pixelsWide).filter { (image.colorAt(x: $0, y: image.pixelsHigh / 2)?.alphaComponent ?? 0) > 0.95 }.count
}
func videoPressChecks(_ screen: SessionScreen, _ root: URL, _ name: String, _ checks: Checks) throws {
    let selector = screen.buttons["stopwatch"]!
    let idle = buttonRaster(selector)
    selector.highlight(true)
    let pressed = buttonRaster(selector)
    selector.highlight(false)
    try checks.expect("Pressing destination never paints a second selection capsule", idle == pressed)
    let start = screen.buttons["start"]!
    let reduced = start.reduceMotion
    start.reduceMotion = { false }
    defer { start.reduceMotion = reduced }
    let before = buttonRaster(start)
    start.highlight(true)
    let down = buttonRaster(start)
    try down.write(to: root.appendingPathComponent(name + "-start-pressed.png"))
    start.highlight(false)
    try checks.expect("Start visibly compresses and restores exactly on release", opaqueWidth(before) - opaqueWidth(down) >= 4 && buttonRaster(start) == before)
    start.reduceMotion = { true }; start.highlight(true)
    try checks.expect("Reduced Motion retains press feedback without compression", opaqueWidth(buttonRaster(start)) == opaqueWidth(before))
    start.highlight(false); start.reduceMotion = { false }
    let timestamp = ProcessInfo.processInfo.systemUptime
    func event(_ type: NSEvent.EventType, outside: Bool = false) -> NSEvent {
        let point = start.convert(NSPoint(x: outside ? -30 : start.bounds.midX, y: start.bounds.midY), to: nil)
        return NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: timestamp + (type == .leftMouseDown ? 0 : type == .leftMouseDragged ? 0.02 : 0.04),
            windowNumber: screen.window!.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    }
    NSApp.postEvent(event(.leftMouseUp, outside: true), atStart: true)
    NSApp.postEvent(event(.leftMouseDragged, outside: true), atStart: true)
    start.mouseDown(with: event(.leftMouseDown))
    try checks.expect("Dragging outside Start cancels without creating a session", screen.reading.snapshot().active == nil && !start.isHighlighted)
}
