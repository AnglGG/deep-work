import AppKit
import ObjectiveC
@testable import DesktopComposition
@testable import AppShell
import CaptureUI
import MotionSystem
import TasksDomain

// The whole Mac app over sample data and doubles, used from the outside with a hand: `scripts/mando.py` sends clicks,
// drags, keys and text, and each answers with a picture of the screen. No window is ever ordered in, so it takes no
// focus, pointer nor keyboard; what only a window on screen has (glass, shadows, animations) is not in the pictures.

@MainActor final class Hand: NSObject {
    static let menu = 24.0, size = NSSize(width: 1440, height: 924)
    static var shared: Hand!
    let fixture: OrganizerFixture, panel: CapturePanel, folder: URL
    let window: NSWindow, notch: SystemNotchSurface
    var tabs: OrganizerNotch?
    var capture = false
    /// Menus open now, the submenu last, each at its place on the canvas.
    var menus: [(menu: NSMenu, origin: NSPoint, view: NSView?)] = []
    var drag: (item: NSPasteboardWriting, source: NSDraggingSource, target: NSView?)?
    var hovered: [(NSTrackingArea, NSView)] = [], pointer = NSPoint(x: 700, y: 12)
    var shots = 0, closed = 0

    init(_ folder: URL, _ kind: Sample.Kind) throws {
        self.folder = folder
        let sample = Sample(kind: kind)
        let clock = Clock.sample
        clock.now = Sample.start.timeIntervalSince1970 * 1000
        fixture = try OrganizerFixture(folder.appendingPathComponent("datos"), tasks: sample.tasks)
        fixture.clock.now = clock.now
        let service = fixture.service
        sample.events { service.events.append($0) }
        panel = CapturePanel(content: fixture.organizer.capture)
        window = fixture.window.window
        var surface: SystemNotchSurface!
        final class On: ShellNotchPreferences { var notchEnabled = true }
        surface = SystemNotchSurface(preferences: On(), present: { _ in }, watchesScreenCapture: false, action: { _ in })
        notch = surface
        super.init()
        Hand.shared = self
        window.setContentSize(NSSize(width: 1440, height: 900))
        object_setClass(window, KeyWindow.self)
        fixture.organizer.presentCapture = { [weak self] _ in self?.capture = true; self?.panel.content.focusField() }
        panel.content.onDismiss = { [weak self] in self?.capture = false; self?.panel.content.reset() }
        NSApp.mainMenu = fixture.app.shell.makeMenu()
        fixture.app.shell.windowVisible = true; fixture.app.shell.applicationActive = true
        _ = try fixture.start()
        try sample.work(fixture)
        fixture.organizer.screen.drawsWindowButtons = true
        fixture.organizer.screen.planner.scrollToOpening()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [fixture] _ in MainActor.assumeIsolated { fixture.clock.now += 1000; fixture.app.shell.pulse() } }
        // AppKit links the views for ⇥ when a window first comes on screen; this one never does.
        window.recalculateKeyViewLoop()
    }

    // MARK: Where things are

    /// The view and its window under a canvas point: the capture over everything, then the window.
    func root(at point: NSPoint) -> (window: NSWindow, view: NSView, local: NSPoint)? {
        if capture {
            let frame = captureFrame
            if frame.contains(point) { return (panel, panel.contentView!, NSPoint(x: point.x - frame.minX, y: frame.maxY - point.y)) }
        }
        guard point.y >= Self.menu, let content = window.contentView else { return nil }
        return (window, content, NSPoint(x: point.x, y: content.bounds.height - (point.y - Self.menu)))
    }
    var captureFrame: NSRect { NSRect(x: (Self.size.width - panel.frame.width) / 2, y: Self.menu + 200, width: panel.frame.width, height: panel.frame.height) }
    func hit(_ point: NSPoint) -> (window: NSWindow, view: NSView, local: NSPoint)? {
        guard let root = root(at: point) else { return nil }
        let content = root.view
        guard let view = content.hitTest(content.superview?.convert(root.local, from: nil) ?? root.local) else { return nil }
        return (root.window, view, root.local)
    }
    func event(_ type: NSEvent.EventType, _ window: NSWindow, _ local: NSPoint, _ clicks: Int = 1, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: local, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                           context: nil, eventNumber: 0, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1)!
    }

    // MARK: The hand

    func move(_ point: NSPoint) {
        pointer = point
        var now: [(NSTrackingArea, NSView)] = []
        if menus.isEmpty, let hit = hit(point) {
            var view: NSView? = hit.view
            while let each = view {
                for area in each.trackingAreas {
                    let inside = area.options.contains(.inVisibleRect) ? each.visibleRect : area.rect
                    if inside.contains(each.convert(hit.local, from: nil)) { now.append((area, each)) }
                }
                view = each.superview
            }
            for (area, view) in hovered where !now.contains(where: { $0.0 === area }) { send(area, view, .mouseExited) }
            for (area, view) in now {
                if area.options.contains(.mouseEnteredAndExited), !hovered.contains(where: { $0.0 === area }) { send(area, view, .mouseEntered) }
                if area.options.contains(.mouseMoved) { (area.owner as AnyObject?)?.mouseMoved?(with: event(.mouseMoved, hit.window, hit.local, 0)) }
            }
        } else { for (area, view) in hovered { send(area, view, .mouseExited) } }
        hovered = now
    }
    private func send(_ area: NSTrackingArea, _ view: NSView, _ type: NSEvent.EventType) {
        guard let window = view.window, area.options.contains(.mouseEnteredAndExited) else { return }
        let local = root(at: pointer)?.local ?? .zero
        guard let event = NSEvent.enterExitEvent(with: type, location: local, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                 eventNumber: 0, trackingNumber: 0, userData: nil) else { return }
        let owner = area.owner as AnyObject?
        if type == .mouseEntered { owner?.mouseEntered?(with: event) } else { owner?.mouseExited?(with: event) }
    }

    func press(_ point: NSPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) {
        if !menus.isEmpty { choose(point); return }
        if point.y < Self.menu { openMenuBar(point); return }
        if capture, !captureFrame.contains(point) { panel.content.onDismiss(); return }
        for count in 1...clicks {
            move(point)
            guard let hit = hit(point) else { return }
            down(hit, count, flags); up(point, count, flags)
            pump(0.05)
        }
    }
    private var held: (window: NSWindow, view: NSView)?
    private func down(_ hit: (window: NSWindow, view: NSView, local: NSPoint), _ count: Int, _ flags: NSEvent.ModifierFlags) {
        let down = event(.leftMouseDown, hit.window, hit.local, count, flags)
        if let popup = hit.view as? NSPopUpButton, let menu = popup.menu { open(menu, at: canvas(popup, NSPoint(x: 0, y: popup.isFlipped ? popup.bounds.maxY : 0)), popup); return }
        // What the app watches with a local monitor (a click outside a card) sees the event as the system's queue gives it.
        NSApp.postEvent(down, atStart: false)
        let seen = NSApp.nextEvent(matching: .leftMouseDown, until: Date().addingTimeInterval(0.2), inMode: .default, dequeue: true)
        guard seen != nil || down.window == nil else { return }
        // A control of the system follows the pointer until it goes up: the release waits in the queue.
        if hit.view is NSControl || hit.view is NSTextView { NSApp.postEvent(event(.leftMouseUp, hit.window, hit.local, count, flags), atStart: false) }
        if hit.view.acceptsFirstResponder, !(hit.view is NSButton), hit.view.needsPanelToBecomeKey || hit.view is NSTextView { hit.window.makeFirstResponder(hit.view) }
        // A plain button of the system on a window that is not on screen loses the pointer it tracks: pressed as the keyboard presses it.
        if let button = hit.view as? NSButton, Self.plain(button) {
            _ = NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .default, dequeue: true)
            if button.isEnabled { button.performClick(nil) }
            return
        }
        held = (hit.window, hit.view)
        hit.view.mouseDown(with: down)
    }
    private static func plain(_ button: NSButton) -> Bool {
        let selector = #selector(NSResponder.mouseDown(with:))
        return class_getMethodImplementation(type(of: button), selector) == class_getMethodImplementation(NSButton.self, selector)
    }
    private func up(_ point: NSPoint, _ count: Int, _ flags: NSEvent.ModifierFlags) {
        guard let held else { return }
        self.held = nil
        let waiting = held.view is NSControl || held.view is NSTextView
        // A tracking loop already took it; one still there belongs to a view of the app.
        if waiting, NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .default, dequeue: true) == nil { return }
        guard let local = root(at: point)?.local else { return }
        held.view.mouseUp(with: event(.leftMouseUp, held.window, local, count, flags))
    }
    func dragTo(_ from: NSPoint, _ to: NSPoint, flags: NSEvent.ModifierFlags = []) {
        move(from)
        guard let hit = hit(from) else { return }
        down(hit, 1, flags)
        for step in 1...20 {
            let point = NSPoint(x: from.x + (to.x - from.x) * CGFloat(step) / 20, y: from.y + (to.y - from.y) * CGFloat(step) / 20)
            guard let local = root(at: point)?.local else { continue }
            if drag == nil { held?.view.mouseDragged(with: event(.leftMouseDragged, hit.window, local, 1, flags)) } else { carry(point) }
            pump(0.01)
        }
        if drag != nil { drop(to); held = nil } else { up(to, 1, flags) }
        pointer = to
    }
    private func carry(_ point: NSPoint) {
        guard let root = root(at: point), let drag else { return }
        let info = Carried(window: root.window, local: root.local, item: drag.item, source: drag.source)
        var target: NSView? = hit(point)?.view
        while let view = target, !view.registeredDraggedTypes.contains(where: { info.draggingPasteboard.types?.contains($0) == true }) { target = view.superview }
        if target !== drag.target { drag.target?.draggingExited(info); _ = target?.draggingEntered(info); self.drag?.target = target }
        _ = target?.draggingUpdated(info)
    }
    private func drop(_ point: NSPoint) {
        guard let root = root(at: point), let drag else { return }
        let info = Carried(window: root.window, local: root.local, item: drag.item, source: drag.source)
        if let target = drag.target, target.prepareForDragOperation(info) { _ = target.performDragOperation(info); target.concludeDragOperation(info) }
        self.drag = nil
    }
    func scroll(_ point: NSPoint, _ dy: Double, _ dx: Double) {
        guard let hit = hit(point), let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(-dy), wheel2: Int32(-dx), wheel3: 0), let event = NSEvent(cgEvent: cg) else { return }
        hit.view.scrollWheel(with: event)
    }

    // MARK: Menus: noted instead of popped up, drawn by the picture, chosen by a click or its name

    func canvas(_ view: NSView, _ point: NSPoint) -> NSPoint {
        let local = view.convert(point, to: nil), content = view.window?.contentView?.bounds.height ?? 0
        if view.window === panel { return NSPoint(x: captureFrame.minX + local.x, y: captureFrame.maxY - local.y) }
        return NSPoint(x: local.x, y: Self.menu + content - local.y)
    }
    func open(_ menu: NSMenu, at point: NSPoint, _ view: NSView?) {
        guard !menu.items.isEmpty else { return }
        menu.delegate?.menuNeedsUpdate?(menu); menu.update()
        let size = MenuPicture.size(menu)
        menus.append((menu, NSPoint(x: max(4, min(point.x, Self.size.width - size.width - 4)), y: max(4, min(point.y, Self.size.height - size.height - 4))), view))
    }
    func openMenuBar(_ point: NSPoint) {
        for (item, frame) in MenuPicture.bar() where frame.contains(point) { if let menu = item.submenu { open(menu, at: NSPoint(x: frame.minX, y: Self.menu), nil) } }
    }
    func rightPress(_ point: NSPoint) {
        move(point)
        guard let hit = hit(point) else { return }
        let event = event(.rightMouseDown, hit.window, hit.local)
        var view: NSView? = hit.view
        while let each = view {
            if let menu = each.menu(for: event) { open(menu, at: point, each); return }
            view = each.superview
        }
    }
    func choose(_ point: NSPoint) {
        while let last = menus.last {
            if let item = MenuPicture.item(last.menu, last.origin, point) { choose(item); return }
            if NSRect(origin: last.origin, size: MenuPicture.size(last.menu)).contains(point) { return }
            menus.removeLast()
        }
    }
    func choose(_ item: NSMenuItem) {
        guard item.isEnabled, !item.isSeparatorItem, let owner = menus.last else { return }
        if let submenu = item.submenu {
            let frame = MenuPicture.frame(item, in: owner.menu, owner.origin)
            open(submenu, at: NSPoint(x: frame.maxX, y: frame.minY - 5), owner.view); return
        }
        menus = []
        if let popup = owner.view as? NSPopUpButton { popup.select(item) }
        owner.menu.performActionForItem(at: owner.menu.index(of: item))
        if let popup = owner.view as? NSPopUpButton, item.action == nil { popup.sendAction(popup.action, to: popup.target) }
    }

    // MARK: Keyboard

    static let named: [String: (UInt16, String)] = ["intro": (36, "\r"), "esc": (53, "\u{1b}"), "tab": (48, "\t"), "espacio": (49, " "), "borrar": (51, "\u{7f}"), "supr": (117, "\u{F728}"),
        "arriba": (126, "\u{F700}"), "abajo": (125, "\u{F701}"), "izquierda": (123, "\u{F702}"), "derecha": (124, "\u{F703}")]
    static let codes: [String: UInt16] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
        "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, ",": 43, "n": 45, "m": 46, ".": 47]
    /// «cmd+z», «shift+tab», «intro», «opt+espacio».
    func key(_ name: String) -> Bool {
        var parts = name.lowercased().components(separatedBy: "+"), flags: NSEvent.ModifierFlags = []
        guard let last = parts.popLast() else { return false }
        for part in parts { flags.insert(["cmd": .command, "shift": .shift, "opt": .option, "ctrl": .control][part] ?? []) }
        if !menus.isEmpty { if last == "esc" { menus.removeLast() }; return true }
        if last == "espacio", flags == .option { fixture.organizer.openCapture(); return true }
        guard let (code, plain) = Self.named[last] ?? Self.codes[last].map({ ($0, last) }) else { return false }
        if Self.named[last]?.1.unicodeScalars.first.map({ $0.value >= 0xF700 }) == true { flags.formUnion([.function, .numericPad]) }
        let text = flags.contains(.shift) ? (last == "tab" ? "\u{19}" : plain.uppercased()) : plain
        let window = capture ? panel : self.window
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                     characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
        // As NSApplication sends a key: what the window's views take first, the menu bar, and then who has the keyboard.
        if window.performKeyEquivalent(with: event) || NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return true }
        let first = window.firstResponder
        if last == "tab" {
            if first is NSTextView || !(first is NSView) { flags.contains(.shift) ? window.selectPreviousKeyView(nil) : window.selectNextKeyView(nil) } else { first?.keyDown(with: event) }
            return true
        }
        first?.keyDown(with: event)
        return true
    }
    func write(_ text: String) -> Bool {
        let window = capture ? panel : self.window
        if let field = window.firstResponder as? NSTextView { field.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)); return true }
        for letter in text { if !key(letter == " " ? "espacio" : String(letter)) { return false } }
        return true
    }

    // MARK: The picture

    func pump(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    func picture(_ zoom: NSRect? = nil) -> URL {
        fixture.organizer.flushRender()
        let scale = zoom.map { min(4, Self.size.width / $0.width) } ?? 1, area = zoom ?? NSRect(origin: .zero, size: Self.size)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(area.width * scale), pixelsHigh: Int(area.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: .sRGB)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        context.imageInterpolation = .high
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        // Everything below draws from the top left corner of the canvas.
        context.cgContext.translateBy(x: 0, y: CGFloat(bitmap.pixelsHigh)); context.cgContext.scaleBy(x: scale, y: -scale); context.cgContext.translateBy(x: -area.minX, y: -area.minY)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
        NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
            MenuPicture.drawBar()
            draw(window.contentView!, NSRect(x: 0, y: Self.menu, width: 1440, height: 900))
            if capture {
                NSColor(srgbRed: 0.13, green: 0.13, blue: 0.14, alpha: 1).setFill()
                NSBezierPath(roundedRect: captureFrame, xRadius: 20, yRadius: 20).fill(); draw(panel.content, captureFrame)
                NSColor(white: 1, alpha: 0.18).setStroke(); NSBezierPath(roundedRect: captureFrame, xRadius: 20, yRadius: 20).stroke()
            }
            for open in menus { MenuPicture.draw(open.menu, open.origin) }
        }
        NSGraphicsContext.restoreGraphicsState()
        shots += 1
        let url = folder.appendingPathComponent(String(format: "%03d.png", shots))
        try? bitmap.representation(using: .png, properties: [:])!.write(to: url)
        return url
    }
    private func draw(_ view: NSView, _ frame: NSRect) {
        view.layoutSubtreeIfNeeded()
        // The offscreen drawing paints a hidden glass all the same (macOS 27).
        func glasses(_ view: NSView) { for each in view.subviews { if each is NSGlassEffectView { each.alphaValue = each.isHidden ? 0 : 1 }; glasses(each) } }
        glasses(view); view.displayIfNeeded()
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(frame.width * 2), pixelsHigh: Int(frame.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: .sRGB)!
        rep.size = frame.size; view.cacheDisplay(in: view.bounds, to: rep)
        rep.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// What VoiceOver would read, in its order: role, name, value and the actions offered.
    func spoken() -> String {
        var lines: [String] = []
        func walk(_ element: Any, _ depth: Int) {
            guard let object = element as? NSAccessibilityProtocol, depth < 30 else { return }
            if (object as? NSView)?.isHiddenOrHasHiddenAncestor == true { return }
            var next = depth
            if object.isAccessibilityElement() {
                let value = object.accessibilityValue().map { "\($0)" } ?? ""
                let actions = (object.accessibilityCustomActions() ?? []).map(\.name)
                lines.append(String(repeating: "  ", count: depth) + [object.accessibilityRole()?.rawValue.replacingOccurrences(of: "AX", with: "") ?? "?", "«\(object.accessibilityLabel() ?? object.accessibilityTitle() ?? "")»",
                    value.isEmpty ? "" : "= \(value)", object.accessibilityHelp().map { "(\($0))" } ?? "", actions.isEmpty ? "" : "[\(actions.joined(separator: " · "))]"].filter { !$0.isEmpty }.joined(separator: " "))
                next += 1
            }
            for child in object.accessibilityChildren() ?? [] { walk(child, next) }
        }
        walk(capture ? panel.content : window.contentView!, 0)
        return lines.joined(separator: "\n")
    }

    // MARK: Orders

    func run(_ words: [String]) -> String {
        func number(_ index: Int) -> Double { words.indices.contains(index) ? Double(words[index]) ?? 0 : 0 }
        func point(_ index: Int) -> NSPoint { NSPoint(x: number(index), y: number(index + 1)) }
        var note = ""
        switch words.first ?? "" {
        case "ver": break
        case "zoom": pump(0.05); return picture(NSRect(x: number(1), y: number(2), width: max(20, number(3)), height: max(20, number(4)))).path
        case "tocar": press(point(1))
        case "doble": press(point(1), clicks: 2)
        case "derecho": rightPress(point(1))
        case "pasar": move(point(1)); pump(0.7)
        case "arrastrar": dragTo(point(1), point(3))
        case "arrastrar-opt": dragTo(point(1), point(3), flags: .option)
        case "rueda": scroll(point(1), number(3), number(4))
        case "tecla": if !key(words.dropFirst().joined(separator: " ")) { note = "tecla desconocida · " }
        case "escribir": if !write(words.dropFirst().joined(separator: " ")) { note = "no hay dónde escribir · " }
        case "minutos": fixture.clock.now += number(1) * 60_000; fixture.app.refresh()
        case "sin-red": fixture.source.failPull = true; fixture.source.offline = Set(fixture.source.items.keys); fixture.service.fails = true; Task { await fixture.organizer.refresh() }
        case "con-red": fixture.source.failPull = false; fixture.source.offline = []; fixture.service.fails = false; Task { await fixture.organizer.refresh() }
        case "voz": return spoken()
        case "ancho": window.setContentSize(NSSize(width: number(1), height: number(2)))
        case "fin": exit(0)
        default: return "orden desconocida: " + words.joined(separator: " ")
        }
        pump(0.35)
        return note + picture().path
    }
}
extension Clock { static let sample = Clock() }

/// The window as while it is used: it has the keyboard. It is still never on screen (`isVisible` stays false).
final class KeyWindow: NSWindow { override var isKeyWindow: Bool { true }; override var isMainWindow: Bool { true } }

/// What a drag carries, as its destination asks for it.
final class Carried: NSObject, NSDraggingInfo {
    let draggingDestinationWindow: NSWindow?, draggingLocation: NSPoint, draggingPasteboard: NSPasteboard, draggingSource: Any?
    var draggingSourceOperationMask: NSDragOperation { [.copy, .generic, .move] }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSequenceNumber = 1, draggingFormation = NSDraggingFormation.default, animatesToDestination = false, numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    init(window: NSWindow, local: NSPoint, item: NSPasteboardWriting, source: NSDraggingSource) {
        draggingDestinationWindow = window; draggingLocation = local; draggingSource = source
        draggingPasteboard = NSPasteboard(name: .init("deep-work-mando-\(getpid())"))
        super.init()
        draggingPasteboard.clearContents()
        // The writer belongs to the pasteboard it was first written to: a copy for each step.
        if let from = item as? NSPasteboardItem {
            let copy = NSPasteboardItem(); from.types.forEach { type in from.string(forType: type).map { copy.setString($0, forType: type) } }
            draggingPasteboard.writeObjects([copy])
        }
    }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}

/// A menu as the system lays it out, near enough to read it and to point at its lines.
@MainActor enum MenuPicture {
    static let line = 24.0, gap = 11.0, font = NSFont.menuFont(ofSize: 13)
    static func height(_ item: NSMenuItem) -> Double { item.isHidden ? 0 : item.isSeparatorItem ? gap : item.view.map { Double($0.frame.height) } ?? (item.subtitle?.isEmpty == false ? 38 : line) }
    static func shortcut(_ item: NSMenuItem) -> String {
        guard !item.keyEquivalent.isEmpty else { return "" }
        let flags = item.keyEquivalentModifierMask, names = ["\r": "↩", "\u{8}": "⌫", "\u{7f}": "⌫", "\u{F702}": "←", "\u{F703}": "→", " ": "Espacio"]
        return (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "") + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + (names[item.keyEquivalent] ?? item.keyEquivalent.uppercased())
    }
    static func width(_ text: String) -> Double { Double((text as NSString).size(withAttributes: [.font: font]).width) }
    static func size(_ menu: NSMenu) -> NSSize {
        let wide = menu.items.filter { !$0.isHidden }.map { item -> Double in
            let key = shortcut(item), keyed = key.isEmpty ? 0 : 30 + width(key), pictured: Double = item.image == nil ? 0 : 24
            return max(width(item.title) + keyed + pictured + 60, Double(item.view?.frame.width ?? 0))
        }.max() ?? 100
        return NSSize(width: max(120, wide), height: 10 + menu.items.reduce(0) { $0 + height($1) })
    }
    static func frame(_ item: NSMenuItem, in menu: NSMenu, _ origin: NSPoint) -> NSRect {
        var y = origin.y + 5
        for each in menu.items { if each === item { break }; y += height(each) }
        return NSRect(x: origin.x, y: y, width: size(menu).width, height: height(item))
    }
    static func item(_ menu: NSMenu, _ origin: NSPoint, _ point: NSPoint) -> NSMenuItem? { menu.items.first { !$0.isHidden && frame($0, in: menu, origin).contains(point) } }
    static func draw(_ menu: NSMenu, _ origin: NSPoint) {
        let box = NSBezierPath(roundedRect: NSRect(origin: origin, size: size(menu)), xRadius: 10, yRadius: 10)
        NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1).setFill(); box.fill(); NSColor(white: 1, alpha: 0.2).setStroke(); box.stroke()
        for item in menu.items where !item.isHidden {
            let frame = frame(item, in: menu, origin), ink = NSColor(white: 1, alpha: item.isEnabled ? 0.92 : 0.35)
            if item.isSeparatorItem { NSColor(white: 1, alpha: 0.15).setFill(); NSRect(x: frame.minX + 12, y: frame.midY, width: frame.width - 24, height: 1).fill(); continue }
            func text(_ value: String, _ x: Double, _ color: NSColor) { (value as NSString).draw(at: NSPoint(x: x, y: frame.minY + 3), withAttributes: [.font: font, .foregroundColor: color]) }
            if item.state == .on { text("✓", frame.minX + 9, ink) }
            var x = frame.minX + 26
            if let image = item.image { image.draw(in: NSRect(x: x, y: frame.minY + 4, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: item.isEnabled ? 1 : 0.4, respectFlipped: true, hints: nil); x += 24 }
            if let title = item.attributedTitle { title.draw(at: NSPoint(x: x, y: frame.minY + 3)) } else { text(item.title, x, ink) }
            if let subtitle = item.subtitle, !subtitle.isEmpty { (subtitle as NSString).draw(at: NSPoint(x: x, y: frame.minY + 20), withAttributes: [.font: NSFont.menuFont(ofSize: 11), .foregroundColor: NSColor(white: 1, alpha: 0.5)]) }
            let key = item.submenu != nil ? "›" : shortcut(item)
            if !key.isEmpty { text(key, frame.maxX - 14 - width(key), NSColor(white: 1, alpha: 0.5)) }
        }
    }
    static func bar() -> [(NSMenuItem, NSRect)] {
        var x = 16.0
        return (NSApp.mainMenu?.items ?? []).map { item in
            let wide = width(item.submenu?.title ?? "") + 20, frame = NSRect(x: x, y: 0, width: wide, height: Hand.menu); x += wide
            return (item, frame)
        }
    }
    static func drawBar() {
        NSColor(srgbRed: 0.2, green: 0.2, blue: 0.22, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: Hand.size.width, height: Hand.menu).fill()
        for (item, frame) in bar() { ((item.submenu?.title ?? "") as NSString).draw(at: NSPoint(x: frame.minX + 10, y: 4), withAttributes: [.font: NSFont.menuBarFont(ofSize: 13), .foregroundColor: NSColor.white]) }
    }
}

/// The two calls that would put something on Ángel's screen note it instead.
enum Quiet {
    static func install() {
        swap(NSMenu.self, #selector(NSMenu.popUp(positioning:at:in:)), #selector(NSMenu.mandoPopUp(positioning:at:in:)))
        swap(NSView.self, #selector(NSView.beginDraggingSession(with:event:source:)), #selector(NSView.mandoDrag(with:event:source:)))
    }
    private static func swap(_ type: AnyClass, _ old: Selector, _ new: Selector) {
        method_exchangeImplementations(class_getInstanceMethod(type, old)!, class_getInstanceMethod(type, new)!)
    }
}
@MainActor extension NSMenu {
    @objc func mandoPopUp(positioning item: NSMenuItem?, at point: NSPoint, in view: NSView?) -> Bool {
        Hand.shared.open(self, at: view.map { Hand.shared.canvas($0, point) } ?? point, view); return false
    }
}
@MainActor extension NSView {
    @objc func mandoDrag(with items: [NSDraggingItem], event: NSEvent, source: NSDraggingSource) -> NSDraggingSession {
        if let item = items.first?.item as? NSPasteboardWriting { Hand.shared.drag = (item, source, nil) }
        return NSDraggingSession()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
MainActor.assumeIsolated {
    Quiet.install()
    let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let hand: Hand
    do { hand = try Hand(folder, Sample.Kind(rawValue: CommandLine.arguments[2]) ?? .ejemplo) } catch { print("no arranca: \(error)"); exit(1) }
    // An order is a file; its answer, another. Nobody asking for five minutes ends it.
    let order = folder.appendingPathComponent("orden"), answer = folder.appendingPathComponent("respuesta")
    var last = Date()
    Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { _ in
        MainActor.assumeIsolated {
            if Date().timeIntervalSince(last) > 300 { exit(0) }
            guard let text = try? String(contentsOf: order, encoding: .utf8) else { return }
            try? FileManager.default.removeItem(at: order)
            last = Date()
            try? hand.run(text.components(separatedBy: "\u{1f}")).write(to: answer, atomically: true, encoding: .utf8)
        }
    }
    print("listo"); fflush(stdout)
}
app.run()
