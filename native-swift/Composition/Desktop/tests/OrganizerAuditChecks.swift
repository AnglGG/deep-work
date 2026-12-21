import AppKit
import ObjectiveC
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
import RoutinesDomain
@testable import TasksUI
@testable import PlannerUI
@testable import AppShell
import MotionSystem

// Fase 1 · auditoría ADA (solo medición, rama auditoria/ada-fase1; no forma parte del producto).
// Recorre el árbol NSView y NSAccessibility de renders reales del Organizador y del notch, y mide sobre píxeles:
// controles visibles, chrome ratio, contraste WCAG por etiqueta, bucle de teclado, elementos sin etiqueta y tiempos.

private struct AuditElement: Encodable {
    var source: String, cls: String, role: String, label: String
    var x: Double, y: Double, w: Double, h: Double
    var interactive: Bool, keyView: Bool
    var contrast: Double?, fontSize: Double?, large: Bool?, truncated: Bool?
}

private struct AuditState: Encodable {
    var name: String, appearance: String, width: Double, height: Double, png: String
    var elements: [AuditElement]
    var interactiveVisible: Int, labelsVisible: Int
    var chromeArea: Double, chromeInk: Double, inkRatio: Double, dataInk: Double = 0
    var contrastChecked: Int, contrastFails: [String]
    var keyLoop: [String], fullKeyboardAccess: Bool
    var a11yInteractive: Int, a11yUnlabeled: [String], hiddenClickables: [String]
    var truncatedLabels: [String], overflowing: [String]
    var timings: [String: [Double]] = [:]
}

private let interactiveRoles: Set<NSAccessibility.Role> = [.button, .checkBox, .radioButton, .radioGroup, .tabGroup, .popUpButton, .menuButton,
    .textField, .textArea, .comboBox, .slider, .link, .disclosureTriangle, .incrementor, .menuBarItem]

/// sRGB pixels of `view` with its scale.
private struct Pixels {
    let data: [UInt8], width: Int, height: Int, scale: CGFloat
    init(_ view: NSView, appearance: NSAppearance) {
        view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        appearance.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: bitmap) }
        let image = bitmap.cgImage!, space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        data = Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: image.width * image.height * 4))
        width = image.width; height = image.height; scale = CGFloat(image.width) / view.bounds.width
        png = bitmap.representation(using: .png, properties: [:])
    }
    var png: Data?
    /// 5-bit-per-channel colour bin of the pixel at byte offset `i`.
    func bin(_ i: Int) -> Int { ((Int(data[i]) >> 3) << 10) | ((Int(data[i + 1]) >> 3) << 5) | (Int(data[i + 2]) >> 3) }
    func rgb(_ x: Int, _ y: Int) -> (Double, Double, Double) {
        let i = (y * width + x) * 4
        return (Double(data[i]) / 255, Double(data[i + 1]) / 255, Double(data[i + 2]) / 255)
    }
    static func luminance(_ c: (Double, Double, Double)) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.0) + 0.7152 * lin(c.1) + 0.0722 * lin(c.2)
    }
    static func ratio(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
    /// Pixel rect (top-down rows) of a rect in the root's coordinates.
    func pixelRect(_ rect: NSRect, flipped: Bool, rootHeight: CGFloat) -> (Int, Int, Int, Int) {
        let top = flipped ? rect.minY : rootHeight - rect.maxY
        let x0 = max(0, Int(rect.minX * scale)), y0 = max(0, Int(top * scale))
        let x1 = min(width, Int(rect.maxX * scale)), y1 = min(height, Int((top + rect.height) * scale))
        return (x0, y0, x1, y1)
    }
    /// Text contrast in a rect: background = the most frequent colour, text = the 99.5th percentile of contrast against it.
    func contrast(in r: (Int, Int, Int, Int)) -> Double? {
        let (x0, y0, x1, y1) = r
        guard x1 - x0 > 2, y1 - y0 > 2 else { return nil }
        var counts: [Int: Int] = [:]
        for y in y0..<y1 { for x in x0..<x1 { let i = (y * width + x) * 4; counts[bin(i), default: 0] += 1 } }
        guard let mode = counts.max(by: { $0.value < $1.value })?.key else { return nil }
        // Average the exact pixels in the modal bin as the background.
        var bg = (0.0, 0.0, 0.0), n = 0.0
        var ratios: [Double] = []
        for y in y0..<y1 { for x in x0..<x1 {
            let i = (y * width + x) * 4
            if bin(i) == mode { let c = rgb(x, y); bg.0 += c.0; bg.1 += c.1; bg.2 += c.2; n += 1 }
        } }
        bg = (bg.0 / n, bg.1 / n, bg.2 / n)
        let lb = Self.luminance(bg)
        for y in y0..<y1 { for x in x0..<x1 { ratios.append(Self.ratio(Self.luminance(rgb(x, y)), lb)) } }
        ratios.sort()
        let top = ratios[min(ratios.count - 1, Int(Double(ratios.count) * 0.995))]
        return top < 1.05 ? nil : top
    }
}

@MainActor private final class Auditor {
    let root: NSView, window: NSWindow?, appearance: NSAppearance
    var elements: [AuditElement] = [], hidden: [String] = [], unlabeled: [String] = [], truncated: [String] = [], overflowing: [String] = []
    var a11yInteractive = 0
    init(_ root: NSView, appearance: NSAppearance) { self.root = root; window = root.window; self.appearance = appearance }

    func rect(_ view: NSView) -> NSRect { view.convert(view.bounds, to: root) }
    func visible(_ view: NSView) -> Bool {
        if view.isHiddenOrHasHiddenAncestor || view.visibleRect.isEmpty { return false }
        var v: NSView? = view
        while let current = v { if current.alphaValue < 0.02 { return false }; v = current.superview }
        return rect(view).intersects(root.bounds)
    }
    static func overridesMouseDown(_ view: NSView) -> Bool {
        let selector = #selector(NSView.mouseDown(with:))
        var cls: AnyClass? = type(of: view)
        let base = class_getMethodImplementation(NSView.self, selector)
        // Library classes (NSControl, NSScrollView, NSTextView…) are judged by role, not here.
        let name = NSStringFromClass(type(of: view))
        if name.hasPrefix("NS") || name.hasPrefix("_NS") { return false }
        while let current = cls, current != NSView.self {
            if let method = class_getInstanceMethod(current, selector), method_getImplementation(method) != base,
               let owner = class_getInstanceMethod(class_getSuperclass(current), selector), method_getImplementation(method) != method_getImplementation(owner) { return true }
            cls = class_getSuperclass(current)
        }
        return false
    }
    func label(_ object: Any) -> String {
        if let field = object as? NSTextField { return field.stringValue }
        if let button = object as? NSButton, !button.title.isEmpty { return button.title }
        if let element = object as? NSAccessibilityProtocol {
            let l = element.accessibilityLabel() ?? "", t = element.accessibilityTitle() ?? ""
            let v = (element.accessibilityValue() as? String) ?? ""
            return [l, t, v].first { !$0.isEmpty } ?? ""
        }
        return ""
    }

    func walk(_ view: NSView, path: String) {
        guard visible(view) else { return }
        let name = NSStringFromClass(type(of: view)).components(separatedBy: ".").last ?? "?"
        let frame = rect(view)
        let role = view.accessibilityRole() ?? .unknown
        let isControl = (view is NSControl && !(view is NSTextField && !(view as! NSTextField).isEditable)) || (view.isAccessibilityElement() && interactiveRoles.contains(role))
        let isLabel = view is NSTextField && !(view as! NSTextField).isEditable && !(view as! NSTextField).stringValue.isEmpty
        if isControl || isLabel {
            var element = AuditElement(source: "view", cls: name, role: role.rawValue, label: label(view), x: frame.minX, y: frame.minY, w: frame.width, h: frame.height,
                                       interactive: isControl, keyView: view.canBecomeKeyView)
            if let field = view as? NSTextField {
                element.fontSize = Double(field.font?.pointSize ?? 0)
                let bold = (field.font.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } ?? false)
                element.large = (field.font?.pointSize ?? 0) >= 18 || ((field.font?.pointSize ?? 0) >= 14 && bold)
                let needed = field.attributedStringValue.size().width, has = field.bounds.width - 4
                element.truncated = field.maximumNumberOfLines <= 1 && needed > has + 0.5
                if element.truncated == true { truncated.append(field.stringValue) }
            }
            elements.append(element)
            if isControl && element.label.isEmpty { unlabeled.append("\(name)@\(Int(frame.minX)),\(Int(frame.minY))") }
        } else if Self.overridesMouseDown(view) && !(view.isAccessibilityElement() && interactiveRoles.contains(role)) {
            // A view that reacts to clicks but tells VoiceOver nothing interactive.
            hidden.append("\(name) [\(role.rawValue)] «\(label(view).prefix(40))»")
        }
        // Content that leaves its superview (drawn clipped or over neighbours).
        if let superview = view.superview, !(superview is NSClipView), view.frame.width > 1, !superview.bounds.insetBy(dx: -1, dy: -1).contains(view.frame), !(view is NSScrollView) {
            overflowing.append("\(name) in \(NSStringFromClass(type(of: superview)).components(separatedBy: ".").last ?? "?")")
        }
        // Accessibility elements that are not views (drawn blocks, tabs…).
        for child in (view.accessibilityChildren() ?? []) where !(child is NSView) && !(child is NSCell) {
            guard let element = child as? NSAccessibilityElementProtocol & NSAccessibilityProtocol else { continue }
            collect(element, depth: 0)
        }
        for sub in view.subviews { walk(sub, path: path + "/" + name) }
    }
    func collect(_ element: NSAccessibilityElementProtocol & NSAccessibilityProtocol, depth: Int) {
        guard depth < 6 else { return }
        let role = element.accessibilityRole() ?? .unknown
        let screen = element.accessibilityFrame()
        var frame = NSRect.zero
        if let window { frame = root.convert(window.convertFromScreen(screen), from: nil) }
        let interactive = interactiveRoles.contains(role)
        let text = label(element)
        if interactive || !text.isEmpty {
            elements.append(AuditElement(source: "a11y", cls: NSStringFromClass(type(of: element)).components(separatedBy: ".").last ?? "?", role: role.rawValue,
                                         label: text, x: frame.minX, y: frame.minY, w: frame.width, h: frame.height, interactive: interactive, keyView: false))
            if interactive && text.isEmpty { unlabeled.append("a11y \(role.rawValue)") }
        }
        for child in (element.accessibilityChildren() ?? []) where !(child is NSView) && !(child is NSCell) {
            if let next = child as? NSAccessibilityElementProtocol & NSAccessibilityProtocol { collect(next, depth: depth + 1) }
        }
    }
    func a11yCount(_ object: Any, depth: Int = 0) {
        guard depth < 40, let element = object as? NSAccessibilityProtocol else { return }
        if let view = object as? NSView, !visible(view) { return }
        if element.isAccessibilityElement(), let role = element.accessibilityRole(), interactiveRoles.contains(role) { a11yInteractive += 1 }
        for child in element.accessibilityChildren() ?? [] { a11yCount(child, depth: depth + 1) }
    }

    func keyLoop() -> [String] {
        guard let window else { return [] }
        window.autorecalculatesKeyViewLoop = true; window.recalculateKeyViewLoop()
        // Raw loop (what Tab walks with Full Keyboard Access on): every view in it that is visible and takes focus.
        var raw: [String] = [], seenRaw: Set<ObjectIdentifier> = []
        var node: NSView? = root.nextKeyView ?? window.contentView?.nextKeyView
        while let view = node, !seenRaw.contains(ObjectIdentifier(view)), seenRaw.count < 400 {
            seenRaw.insert(ObjectIdentifier(view))
            if visible(view) && view.acceptsFirstResponder { raw.append("\(NSStringFromClass(type(of: view)).components(separatedBy: ".").last ?? "?") «\(label(view).prefix(30))»") }
            node = view.nextKeyView
        }
        if !raw.isEmpty { return raw }
        var start: NSView? = window.initialFirstResponder ?? root.nextValidKeyView ?? root
        var seen: [ObjectIdentifier] = [], names: [String] = []
        if let first = start, !first.canBecomeKeyView { start = first.nextValidKeyView }
        var current = start
        while let view = current, !seen.contains(ObjectIdentifier(view)), seen.count < 300 {
            seen.append(ObjectIdentifier(view))
            if visible(view) { names.append("\(NSStringFromClass(type(of: view)).components(separatedBy: ".").last ?? "?") «\(label(view).prefix(30))»") }
            current = view.nextValidKeyView
        }
        return names
    }

    func state(_ name: String, png: URL) throws -> AuditState {
        elements = []; hidden = []; unlabeled = []; truncated = []; overflowing = []; a11yInteractive = 0
        root.layoutSubtreeIfNeeded()
        let pixels = Pixels(root, appearance: appearance)
        try pixels.png?.write(to: png)
        walk(root, path: "")
        a11yCount(root)
        // Contrast of every visible label and titled control, on pixels.
        var fails: [String] = [], checked = 0
        for index in elements.indices where !elements[index].label.isEmpty && elements[index].w > 4 && elements[index].h > 4 {
            let e = elements[index]
            let r = pixels.pixelRect(NSRect(x: e.x, y: e.y, width: e.w, height: e.h), flipped: root.isFlipped, rootHeight: root.bounds.height)
            guard let value = pixels.contrast(in: r) else { continue }
            elements[index].contrast = (value * 100).rounded() / 100; checked += 1
            let needed = e.interactive && e.cls != "NSTextField" ? 3.0 : (e.large == true ? 3.0 : 4.5)
            if value < needed { fails.append("\(e.label.prefix(40)) · \(String(format: "%.2f", value)):1 (<\(needed)) · \(e.cls)") }
        }
        // Ink: pixels that differ from their 8×8-pt tile's modal colour; chrome ink = ink inside interactive, non-content controls.
        let tile = Int(8 * pixels.scale)
        var ink = [Bool](repeating: false, count: pixels.width * pixels.height)
        for ty in stride(from: 0, to: pixels.height, by: tile) { for tx in stride(from: 0, to: pixels.width, by: tile) {
            var counts: [Int: Int] = [:]
            for y in ty..<min(pixels.height, ty + tile) { for x in tx..<min(pixels.width, tx + tile) {
                let i = (y * pixels.width + x) * 4; counts[pixels.bin(i), default: 0] += 1 } }
            let mode = counts.max { $0.value < $1.value }!.key
            let bg = (Double(mode >> 10 & 31) / 31, Double(mode >> 5 & 31) / 31, Double(mode & 31) / 31), lb = Pixels.luminance(bg)
            for y in ty..<min(pixels.height, ty + tile) { for x in tx..<min(pixels.width, tx + tile) {
                if Pixels.ratio(Pixels.luminance(pixels.rgb(x, y)), lb) > 1.12 { ink[y * pixels.width + x] = true } } }
        } }
        var chromeMask = [Bool](repeating: false, count: ink.count)
        for e in elements where e.interactive && !Self.isContent(e) {
            let (x0, y0, x1, y1) = pixels.pixelRect(NSRect(x: e.x, y: e.y, width: e.w, height: e.h), flipped: root.isFlipped, rootHeight: root.bounds.height)
            guard x1 > x0, y1 > y0 else { continue }
            for y in y0..<y1 { for x in x0..<x1 { chromeMask[y * pixels.width + x] = true } }
        }
        // Data-ink (Tufte): ink inside the views that carry the user's data (task rows, planner items, notch task rows).
        var dataMask = [Bool](repeating: false, count: ink.count)
        func dataViews(_ view: NSView) {
            guard visible(view) else { return }
            let name = NSStringFromClass(type(of: view))
            if name.hasSuffix("TaskRowView") || name.hasSuffix("PlannerItemView") {
                let (x0, y0, x1, y1) = pixels.pixelRect(rect(view).intersection(root.bounds), flipped: root.isFlipped, rootHeight: root.bounds.height)
                if x1 > x0 && y1 > y0 { for y in y0..<y1 { for x in x0..<x1 { dataMask[y * pixels.width + x] = true } } }
                return
            }
            view.subviews.forEach(dataViews)
        }
        dataViews(root)
        let dataInkCount = zip(ink, dataMask).filter { $0 && $1 }.count
        let inkCount = ink.filter { $0 }.count
        let chromeInk = zip(ink, chromeMask).filter { $0 && $1 }.count, chromeArea = chromeMask.filter { $0 }.count
        return AuditState(name: name, appearance: appearance.name.rawValue, width: root.bounds.width, height: root.bounds.height, png: png.lastPathComponent,
            elements: elements, interactiveVisible: elements.filter(\.interactive).count, labelsVisible: elements.filter { !$0.interactive && !$0.label.isEmpty }.count,
            chromeArea: Double(chromeArea) / Double(ink.count), chromeInk: inkCount == 0 ? 0 : Double(chromeInk) / Double(inkCount), inkRatio: Double(inkCount) / Double(ink.count), dataInk: inkCount == 0 ? 0 : Double(dataInkCount) / Double(inkCount),
            contrastChecked: checked, contrastFails: fails, keyLoop: keyLoop(), fullKeyboardAccess: NSApp.isFullKeyboardAccessEnabled,
            a11yInteractive: a11yInteractive, a11yUnlabeled: unlabeled, hiddenClickables: Array(Set(hidden)).sorted(), truncatedLabels: truncated, overflowing: Array(Set(overflowing)).sorted())
    }
    /// Task checkboxes and the block cards' own rows are content, not chrome.
    static func isContent(_ e: AuditElement) -> Bool { e.role == NSAccessibility.Role.checkBox.rawValue || e.cls.hasPrefix("TaskRow") || e.cls.hasPrefix("PlannerItem") }
}

@MainActor private func timings(_ label: String, _ count: Int, _ work: () -> Void) -> [Double] {
    var values: [Double] = []
    for _ in 0..<count { let start = CFAbsoluteTimeGetCurrent(); work(); values.append((CFAbsoluteTimeGetCurrent() - start) * 1000) }
    values.sort()
    func p(_ q: Double) -> Double { (values[min(values.count - 1, Int(Double(values.count) * q))] * 100).rounded() / 100 }
    return [p(0.5), p(0.95), values.last.map { ($0 * 100).rounded() / 100 } ?? 0]
}

@MainActor func organizerAuditChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    var states: [AuditState] = []
    var highContrast: [String: Double] = [:]
    let light = NSAppearance(named: .aqua)!, dark = NSAppearance(named: .darkAqua)!
    let hcLight = NSAppearance(named: .accessibilityHighContrastAqua)!, hcDark = NSAppearance(named: .accessibilityHighContrastDarkAqua)!

    func capture(_ fixture: OrganizerFixture, _ name: String, _ appearance: NSAppearance, size: NSSize = NSSize(width: 1440, height: 900), hour: Double? = 8.5, after: ((NSView) -> Void)? = nil) throws {
        let shell = fixture.app.shell!
        shell.chooseAppearance(appearance.name == .darkAqua || appearance.name == .accessibilityHighContrastDarkAqua ? .dark : .light)
        shell.view.appearance = appearance; fixture.window.window.appearance = appearance
        fixture.organizer.screen.drawsWindowButtons = true
        shell.view.frame.size = size; fixture.window.window.setContentSize(size)
        shell.view.layoutSubtreeIfNeeded()
        fixture.organizer.render()
        if let hour { fixture.organizer.screen.planner.scroll(toHour: hour) }
        after?(shell.view)
        let auditor = Auditor(shell.view, appearance: appearance)
        states.append(try auditor.state(name, png: root.appendingPathComponent("\(name).png")))
    }
    func loaded(_ fixture: OrganizerFixture) throws {
        _ = try fixture.start()
        let block = fixture.event("Práctica 4 de Redes", fixture.at(9), fixture.at(10, 30), url: OrganizerPlan.blockURL(taskID: fixture.taskID("t1")))
        let meeting = fixture.event("Reunión de equipo", fixture.at(11), fixture.at(12), account: "CutMax", guests: true, foreign: true)
        let focus = fixture.event("Escribir memoria", fixture.at(16), fixture.at(17, 30))
        fixture.service.events = [block, meeting, focus]
        try fixture.finishedSession(from: block, fixture.at(9, 5), fixture.at(10, 20))
        fixture.organizer.render()
        // Rest: the morning block's closing (it just ended in the fixture) is dismissed with esc, as Ángel would.
    }

    // 1 · Vacío: primeros 60 s (0 tareas, sin eventos).
    do {
        let fixture = try OrganizerFixture(root.appendingPathComponent("f-empty"), tasks: [])
        _ = try fixture.start()
        for (n, a) in [("empty-light", light), ("empty-dark", dark)] { try capture(fixture, n, a) }
        fixture.organizer.stop()
    }
    // 2 · Cargado, normal y compacta, claro/oscuro e Increase Contrast.
    do {
        let fixture = try OrganizerFixture(root.appendingPathComponent("f-loaded"))
        try loaded(fixture)
        for (n, a) in [("loaded-light", light), ("loaded-dark", dark), ("loaded-hc-light", hcLight), ("loaded-hc-dark", hcDark)] { try capture(fixture, n, a) }
        // Increase Contrast: share of pixels that change between the normal and the high-contrast appearance.
        for (base, high) in [(light, hcLight), (dark, hcDark)] {
            let shell = fixture.app.shell!
            func pixels(_ a: NSAppearance) -> Pixels { shell.view.appearance = a; fixture.window.window.appearance = a; fixture.organizer.render(); return Pixels(shell.view, appearance: a) }
            // «Aumentar contraste» in production: the system flag (a fixed app theme hides the high-contrast appearance).
            let one = pixels(base)
            MotionSystem.Theme.systemIncreasesContrast = true
            let two = pixels(high)
            MotionSystem.Theme.systemIncreasesContrast = false
            var changed = 0
            for i in stride(from: 0, to: min(one.data.count, two.data.count), by: 4) where abs(Int(one.data[i]) - Int(two.data[i])) + abs(Int(one.data[i + 1]) - Int(two.data[i + 1])) + abs(Int(one.data[i + 2]) - Int(two.data[i + 2])) > 6 { changed += 1 }
            highContrast[base.name.rawValue] = Double(changed) / Double(one.data.count / 4)
        }
        for (n, a) in [("compact-light", light), ("compact-dark", dark)] { try capture(fixture, n, a, size: NSSize(width: 960, height: 600)) }
        // Editores relajados (21/12/2026): the task editor open on a row (title, project, flag, «Guardar»), in every appearance.
        if let row = fixture.organizer.screen.column.rows[fixture.taskID("t1")] {
            for (n, a) in [("task-editor-light", light), ("task-editor-dark", dark), ("task-editor-hc-light", hcLight), ("task-editor-hc-dark", hcDark)] {
                try capture(fixture, n, a, after: { _ in if row.editor == nil { row.beginEditing() } })
            }
            // Reduce Motion: the editor's controls only fade (no rise, no scale, no blur).
            let saved = MotionSystem.Motion.policy
            MotionSystem.Motion.policy = MotionSystem.MotionPolicy(reduceMotion: { true }, visible: { _ in true })
            row.cancelEditing(); row.beginEditing()
            let entrances = row.editor?.buttons.compactMap { $0.layer?.animation(forKey: MotionSystem.Motion.revealKey) } ?? []
            try check("Audit · Reduce Motion: the task editor's controls only fade in",
                      !entrances.isEmpty && entrances.allSatisfy { ($0 as? CABasicAnimation)?.keyPath == "opacity" }
                      && row.editor?.buttons.allSatisfy { $0.contentFilters.isEmpty } == true)
            MotionSystem.Motion.policy = saved
            row.cancelEditing()
        }
        // The block editor (variant A), new block with its destinations, in every appearance; Reduce Motion: the card only fades.
        let organizer = fixture.organizer
        organizer.openEditor(organizer.newDraft(start: fixture.at(18), end: fixture.at(19), title: "Estudiar Redes"))
        for (n, a) in [("block-editor-light", light), ("block-editor-dark", dark), ("block-editor-hc-light", hcLight), ("block-editor-hc-dark", hcDark)] {
            try capture(fixture, n, a, hour: 14)
        }
        organizer.closeEditor()
        let savedPolicy = MotionSystem.Motion.policy
        MotionSystem.Motion.policy = MotionSystem.MotionPolicy(reduceMotion: { true }, visible: { _ in true })
        organizer.openEditor(organizer.newDraft(start: fixture.at(18), end: fixture.at(19), title: "Estudiar Redes"))
        let sheetEntrance = (organizer.screen.blockEditor?.subviews.first?.layer?.animation(forKey: MotionSystem.Motion.revealKey)) as? CABasicAnimation
        try check("Audit · Reduce Motion: the block editor's card only fades in (no scale, no blur)",
                  sheetEntrance?.keyPath == "opacity" && organizer.screen.blockEditor?.subviews.first?.contentFilters.isEmpty == true)
        MotionSystem.Motion.policy = savedPolicy
        organizer.closeEditor()
        // Experimento de sustracción sobre el árbol real: se ocultan los controles marcados PARCHE/duplicados
        // (pill ⌘K, ‹ ›, tema, ajustes → menú, «Repaso» sin vencidas, pestaña «Todo», leyenda) y se vuelve a medir.
        func subtract(_ root: NSView) {
            func visit(_ view: NSView) {
                let label = view.accessibilityLabel() ?? "", title = (view as? NSButton)?.title ?? ""
                let name = NSStringFromClass(type(of: view))
                if ["Buscar o apuntar, Comando K", "Anterior", "Siguiente", "Ajustes", "Repaso", "Mostrar u ocultar el repaso"].contains(label) || label.hasPrefix("Tema ") || label.hasPrefix("Buscar o apuntar") || title == "Repaso"
                    || (name.hasSuffix("TaskButton") && (view as? NSButton)?.title == "Todo") || name.hasSuffix("PlannerLegend") { view.isHidden = true }
                view.subviews.forEach(visit)
            }
            visit(root)
        }
        for (n, a) in [("subtracted-light", light), ("subtracted-dark", dark)] { try capture(fixture, n, a, after: subtract) }
        // Planificación: vista previa de arrastre sobre las 18:00 de hoy, el bloque de 1 h recién soltado, ficha de bloque abierta.
        let planner = fixture.organizer.screen.planner, grid = planner.grid
        let point = NSPoint(x: grid.geometry.columnX(0) + 40, y: grid.geometry.y(fixture.at(18), day: 0) + 4)
        grid.showDrop(at: point, taskID: fixture.taskID("t4"))
        for (n, a) in [("dragging-light", light), ("dragging-dark", dark)] {
            try capture(fixture, n, a, hour: 14)
            grid.showDrop(at: point, taskID: fixture.taskID("t4"))
        }
        planner.onDropTask(fixture.taskID("t4"), fixture.at(18))
        for (n, a) in [("dropped-light", light), ("dropped-dark", dark)] { try capture(fixture, n, a, hour: 14) }
        if let id = fixture.organizer.screen.planner.state.items.first(where: { $0.kind == .block && $0.title == "Escribir memoria" })?.id {
            planner.showDetail(id)
            for (n, a) in [("block-card-light", light), ("block-card-dark", dark)] { try capture(fixture, n, a, hour: 14); planner.showDetail(id) }
            planner.closeDetail()
        }
        fixture.organizer.stop()
    }
    // 3 · Bloque en marcha (soltar en la hora actual) y cierre.
    do {
        let fixture = try OrganizerFixture(root.appendingPathComponent("f-running"))
        _ = try fixture.start()
        let organizer = fixture.organizer, planner = organizer.screen.planner
        planner.onDropTask(fixture.taskID("t1"), fixture.at(14))
        fixture.clock.now = fixture.at(14, 40).timeIntervalSince1970 * 1000
        planner.onDropTaskInBlock(fixture.taskID("t2"), fixture.service.events.first { OrganizerPlan.taskID(url: $0.url) == fixture.taskID("t1") }?.eventID ?? "")
        fixture.clock.now = fixture.at(14, 55).timeIntervalSince1970 * 1000
        organizer.render()
        try check("Audit: a block runs with an active task", organizer.openSession != nil && organizer.activeTask != nil)
        for (n, a) in [("running-light", light), ("running-dark", dark)] { try capture(fixture, n, a, hour: 12) }
        if let block = fixture.service.events.first(where: { OrganizerPlan.taskID(url: $0.url) == fixture.taskID("t1") })?.eventID {
            organizer.finishBlock(block)
            planner.showDetail(block)
            for (n, a) in [("closing-light", light), ("closing-dark", dark)] { try capture(fixture, n, a, hour: 12); planner.showDetail(block) }
        }
        organizer.stop()
    }
    // 4 · Origen sin red.
    do {
        let fixture = try OrganizerFixture(root.appendingPathComponent("f-offline"))
        _ = try fixture.start()
        fixture.source.failPull = true
        Task { await fixture.organizer.refresh() }
        spin { !fixture.organizer.refreshing && fixture.organizer.screen.barNotice != nil }
        for (n, a) in [("offline-light", light), ("offline-dark", dark)] { try capture(fixture, n, a) }
        fixture.organizer.stop()
    }
    // 5 · Estrés: 60 tareas con títulos largos, bloques de 15 min y tres solapados.
    do {
        let now = Date(timeIntervalSince1970: Clock().now / 1000), key = OrganizerFixture.day(now)
        let long = "Revisar y reescribir la sección de resultados del TFG con las tablas corregidas de la tutora antes del viernes"
        let tasks = (1...60).map { i in
            TaskItem(origin: .todoist, originID: "s\(i)", title: i % 3 == 0 ? "\(long) #\(i)" : "Tarea \(i) · preparar entrega", project: ["CutMax", "Universidad", "Budgy", "Personal"][i % 4],
                     due: TaskDue(date: OrganizerFixture.day(now, i % 5 == 0 ? -2 : 0)), estimateMinutes: [15, 30, 45, 60, 120][i % 5], version: "v1")
        }
        _ = key
        let fixture = try OrganizerFixture(root.appendingPathComponent("f-stress"), tasks: tasks)
        _ = try fixture.start()
        var events: [CalendarEvent] = []
        for i in 0..<4 { events.append(fixture.event("Bloque corto \(i) \(long)", fixture.at(9).addingTimeInterval(Double(i) * 900), fixture.at(9).addingTimeInterval(Double(i + 1) * 900))) }
        for i in 0..<3 { events.append(fixture.event("Solapado \(i) · \(long)", fixture.at(11, i * 10), fixture.at(12, 30))) }
        fixture.service.events = events
        fixture.organizer.render()
        try check("Audit: stress fixture lists 60 tasks", fixture.organizer.screen.column.items.count == 60)
        for (n, a) in [("stress-light", light), ("stress-dark", dark)] { try capture(fixture, n, a, hour: 8.5) }
        try capture(fixture, "stress-compact-light", light, size: NSSize(width: 960, height: 600), hour: 8.5)
        // Tiempos de hilo principal con 60 tareas (ventana oculta: sin compositor; cota inferior del coste real).
        let shell = fixture.app.shell!, column = fixture.organizer.screen.column, planner = fixture.organizer.screen.planner
        var index = 0
        // Each frame is drawn for real (cacheDisplay into a reused bitmap): layout + draw on the main thread.
        let rep = shell.view.bitmapImageRepForCachingDisplay(in: shell.view.bounds)!
        func draw(_ view: NSView) { view.cacheDisplay(in: view.bounds, to: rep) }
        let scroll = column.descendants().compactMap { $0 as? NSScrollView }.first
        try check("Audit: the column scroll view is found for timing", scroll != nil)
        let full = timings("render", 40) { fixture.organizer.render(); shell.view.layoutSubtreeIfNeeded(); draw(shell.view) }
        let scrollPlanner = timings("planner-scroll", 80) { index += 1; planner.scroll(toHour: 7 + Double(index % 24) * 0.25); planner.layoutSubtreeIfNeeded(); draw(planner) }
        let scrollColumn = timings("column-scroll", 80) {
            index += 1
            if let scroll { scroll.contentView.scroll(to: NSPoint(x: 0, y: CGFloat(index % 40) * 37)); scroll.reflectScrolledClipView(scroll.contentView); column.layoutSubtreeIfNeeded(); draw(column) }
        }
        let grid = planner.grid
        let drag = timings("drag-preview", 80) {
            index += 1
            grid.showDrop(at: NSPoint(x: grid.geometry.columnX(0) + 40, y: grid.geometry.y(hour: 8 + Double(index % 40) * 0.25)), taskID: fixture.taskID("s1"))
            draw(planner)
        }
        states[states.count - 1].timings = ["render": full, "planner-scroll": scrollPlanner, "column-scroll": scrollColumn, "drag-preview": drag]
        fixture.organizer.stop()
    }
    // 6 · Notch: Bloque (en marcha, con su lista y lo siguiente) y Tareas.
    do {
        var running = ShellPresentation(phase: "running", clock: "32:10", objective: "Bloque de Budgy · pagos", worked: "27 min", mode: "timer", today: "Hoy 2 h 10")
        running.progress = "27:50 de 60:00"; running.progressMinutes = "27 / 60 min"; running.fraction = 27.8 / 60; running.planned = "60 min"; running.deepMinutes = 130
        var state = ShellNotchState(notchWidth: 185, notchHeight: 32, presentation: running)
        state.tabsEnabled = true; state.tab = .block; state.hover(true)
        let view = ShellNotchView(state: state) { _ in }
        let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = view
        var feed = ShellNotchFeed()
        feed.blockTask = "Conectar pagos con Stripe"; feed.activeTaskID = "a"
        feed.tasks = [ShellNotchTask(id: "a", title: "Conectar pagos con Stripe", detail: "Budgy · Todoist", done: false, tint: nil),
                      ShellNotchTask(id: "b", title: "Tests del webhook", detail: "Budgy · Todoist", done: false, tint: nil)]
        feed.blockTasks = [ShellNotchTask(id: "a", title: "Conectar pagos con Stripe", detail: "", done: false, tint: nil),
                           ShellNotchTask(id: "b", title: "Tests del webhook", detail: "", done: true, tint: nil)]
        feed.nextBlock = "16:00 · Escribir memoria"
        view.feed = feed
        for tab in [ShellNotchTab.block, .tasks] {
            view.state.tab = tab
            view.frame.size = NSSize(width: view.state.width, height: view.state.height); view.layoutSubtreeIfNeeded(); view.layout()
            window.setContentSize(view.frame.size)
            let auditor = Auditor(view, appearance: dark)
            states.append(try auditor.state("notch-\(tab.rawValue)", png: root.appendingPathComponent("notch-\(tab.rawValue).png")))
        }
    }
    // Reduce Motion: la política inyectable dice si la app la consulta en este proceso.
    let motionReduced = MotionPolicy().reduceMotion()

    let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    struct Report: Encodable { let states: [String]; let reduceMotionHost: Bool; let highContrastChangedPixels: [String: Double] }
    try encoder.encode(states).write(to: root.appendingPathComponent("audit.json"))
    try encoder.encode(Report(states: states.map(\.name), reduceMotionHost: motionReduced, highContrastChangedPixels: highContrast)).write(to: root.appendingPathComponent("audit-index.json"))
    try check("Audit: every state rendered and measured", states.count >= 22 && states.allSatisfy { FileManager.default.fileExists(atPath: root.appendingPathComponent($0.png).path) })
}

private extension NSView {
    func descendants() -> [NSView] { subviews + subviews.flatMap { $0.descendants() } }
}
