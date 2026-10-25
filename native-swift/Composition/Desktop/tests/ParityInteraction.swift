import AppKit
import NativeApp
import Sessions
import AppShell
import DesktopComposition
import CalendarDomain
@testable import SessionUI
@testable import CalendarUI

func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
func localKey(_ value: String, _ window: NSWindow) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: value, charactersIgnoringModifiers: value,
        isARepeat: false, keyCode: value == "\u{f700}" ? 126 : value == "\r" ? 36 : 0)!
}

func ringEvent(_ type: NSEvent.EventType, _ angle: CGFloat, _ dial: NSView) -> NSEvent {
    let radians = angle * .pi / 180
    let point = NSPoint(x: dial.bounds.midX + sin(radians) * dial.bounds.width * 0.425,
        y: dial.bounds.midY - cos(radians) * dial.bounds.height * 0.425)
    return NSEvent.mouseEvent(with: type, location: dial.convert(point, to: nil), modifierFlags: [], timestamp: 0,
        windowNumber: dial.window!.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
}

@MainActor func stopwatchParity(_ app: DesktopApplication, _ clock: Clock, _ root: URL, _ name: String,
    _ check: (String, Bool) throws -> Void) throws {
    app.shell.navigate(.session); app.session.selectMode("stopwatch")
    try snapshot(app.shell.view, root.appendingPathComponent(name + "-stopwatch-ready.png"))
    find("Empezar    ⌘ ↵", in: app.session)!.performClick(nil)
    clock.now += 65000; app.refresh()
    try check(name + " composed stopwatch uses real elapsed time", app.session.dial.clockText == "1:05")
    try snapshot(app.shell.view, root.appendingPathComponent(name + "-stopwatch-running.png"))
    find("Terminar", in: app.session)!.performClick(nil)
    app.session.selectMode("timer"); app.session.selectDuration(minutes: 37)
}
