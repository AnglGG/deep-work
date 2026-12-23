import AppKit

/// What is on the screen, as the window server composes it: glass, shadows, sheets, popovers and menus included. A window that is
/// not on screen has none of that. The system's tool takes the picture apart from the main thread, so a menu that is tracking stays open.
struct Camera {
    let folder: URL
    /// `rect` in AppKit's coordinates (origin at the bottom left of the first screen).
    func take(_ name: String, _ rect: NSRect) async {
        let top = await MainActor.run { NSScreen.screens[0].frame.height }
        let area = rect.integral, region = "\(Int(area.minX)),\(Int(top - area.maxY)),\(Int(area.width)),\(Int(area.height))"
        let output = folder.appendingPathComponent(name + ".png").path
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let task = Process(); task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); task.arguments = ["-x", "-t", "png", "-R", region, output]
            task.terminationHandler = { _ in done.resume() }
            do { try task.run() } catch { print("sin captura: \(error)"); done.resume() }
        }
        print("foto \(name) \(region)"); fflush(stdout)
    }
}

/// The pointer and the keyboard, through the same door as the real ones.
@MainActor enum Hand {
    static func point(_ point: NSPoint) -> CGPoint { CGPoint(x: point.x, y: NSScreen.screens[0].frame.height - point.y) }
    static func screen(_ view: NSView, _ x: CGFloat, _ y: CGFloat) -> NSPoint {
        let bounds = view.bounds, inside = NSPoint(x: bounds.minX + bounds.width * x, y: view.isFlipped ? bounds.minY + bounds.height * y : bounds.maxY - bounds.height * y)
        return view.window?.convertPoint(toScreen: view.convert(inside, to: nil)) ?? .zero
    }
    private static func post(_ type: CGEventType, _ at: NSPoint, _ button: CGMouseButton = .left, clicks: Int64 = 1) {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point(at), mouseButton: button)
        event?.setIntegerValueField(.mouseEventClickState, value: clicks); event?.post(tap: .cghidEventTap)
    }
    static func move(_ at: NSPoint) async { post(.mouseMoved, NSPoint(x: at.x - 2, y: at.y)); await wait(0.05); post(.mouseMoved, at); await wait(0.35) }
    static func click(_ at: NSPoint, count: Int = 1) async {
        await move(at)
        for click in 1...count { post(.leftMouseDown, at, clicks: Int64(click)); await wait(0.04); post(.leftMouseUp, at, clicks: Int64(click)); await wait(0.06) }
        await wait(0.8)
    }
    static func context(_ at: NSPoint) async { await move(at); post(.rightMouseDown, at, .right); await wait(0.05); post(.rightMouseUp, at, .right); await wait(0.8) }
    /// Presses, moves in steps and stays down: `drop` lets go.
    static func drag(_ from: NSPoint, _ to: NSPoint) async {
        await move(from); post(.leftMouseDown, from); await wait(0.1)
        for step in 1...12 {
            let part = CGFloat(step) / 12
            post(.leftMouseDragged, NSPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)); await wait(0.03)
        }
        await wait(0.5)
    }
    static func drop(_ at: NSPoint) async { post(.leftMouseUp, at); await wait(0.8) }
    static func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) async {
        for down in [true, false] { let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down); event?.flags = flags; event?.post(tap: .cghidEventTap); await wait(0.04) }
        await wait(0.6)
    }
    static func type(_ text: String) async {
        for character in text {
            var units = Array(String(character).utf16)
            for down in [true, false] { let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down); event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units); event?.flags = []; event?.post(tap: .cghidEventTap) }
            await wait(0.03)
        }
        await wait(0.6)
    }
}
func wait(_ seconds: TimeInterval) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
