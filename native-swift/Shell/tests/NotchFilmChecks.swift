import AppKit
@testable import AppShell

/// The notch's own movements, frame by frame as they are drawn: the spring is stepped by hand, a sixtieth at a time.
func notchFilmChecks(_ root: URL, _ checks: Checks) throws {
    let folder = root.appendingPathComponent("pelicula"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let surface = SystemNotchSurface(preferences: NotchFilmPreferences(), present: { _ in }, makeWindow: { panel }, reduceMotion: { false }, watchesScreenCapture: false) { _ in }
    defer { surface.stop() }
    surface.tabsEnabled = true
    let view = surface.view
    var feed = ShellNotchFeed()
    let tint = NSColor(srgbRed: 0.37, green: 0.84, blue: 0.63, alpha: 1)
    feed.tasks = [("a", "Conectar pagos", "Tienda · Todoist"), ("b", "Llamar al gestor", "Personal · Todoist"), ("c", "Práctica 4 de Danza", "Universidad · Notion")].map { ShellNotchTask(id: $0.0, title: $0.1, detail: $0.2, done: false, tint: tint) }
    feed.sky = [NSColor(srgbRed: 1, green: 0.85, blue: 0.45, alpha: 1), NSColor(srgbRed: 1, green: 0.55, blue: 0.4, alpha: 1)]
    surface.updateFeed(feed)
    func session(_ phase: String) -> ShellPresentation {
        var value = ShellPresentation(phase: phase, clock: phase == "ready" ? "0:00" : "42:10", objective: phase == "ready" ? "" : "Conectar pagos", worked: "18 min", mode: "timer"); value.fraction = 0.45; return value
    }
    func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.enterExitEvent(with: type, location: .zero, modifierFlags: [], timestamp: 1, windowNumber: panel.windowNumber, context: nil, eventNumber: 1, trackingNumber: 0, userData: nil)!
    }
    /// How much light each picture has, how much of it beside the camera, and where it is bright enough to read.
    func light(_ rep: NSBitmapImageRep) -> (sum: Int, top: Int, read: [(x: Int, y: Int)]) {
        let strip = Int(view.state.notchHeight)
        var sum = 0, top = 0, read: [(x: Int, y: Int)] = []; let data = rep.bitmapData!, row = rep.bytesPerRow, step = rep.samplesPerPixel
        for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide {
            let at = y * row + x * step; guard data[at + 3] > 200 else { continue }
            let value = Int(max(data[at], data[at + 1], data[at + 2])); sum += value; if y < strip { top += value }; if value > 70 { read.append((x, y)) }
        } }
        return (sum, top, read)
    }
    /// How many places of the notch answer a press.
    func pressable() -> Int {
        var count = 0
        for y in stride(from: 4, to: view.bounds.height, by: 8) { for x in stride(from: 4, to: view.bounds.width, by: 8) {
            if let hit = view.hitTest(view.convert(NSPoint(x: x, y: y), to: view.superview)), hit !== view { count += 1 }
        } }
        return count
    }
    /// The most light seen with a session and at rest.
    var open: [Bool: Int] = [:]
    /// `back`: the frame where the pointer turns round.
    func film(_ name: String, watched: Bool = false, back: Int? = nil, _ begin: () -> Void) throws {
        begin()
        guard var spring = surface.transition else { try checks.expect("\(name) moves", false); return }
        spring.stop()
        var frames: [NSBitmapImageRep] = [], index = 0, count = Int((spring.duration * 60).rounded(.up)), turned = false, turn = 0
        while index <= count {
            spring.currentProgress = Float(index) / Float(count)
            view.layoutSubtreeIfNeeded()
            let size = view.bounds.size
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = size; view.cacheAll(in: view.bounds, to: rep)
            if let fade = view.fade, let context = NSGraphicsContext(bitmapImageRep: rep) {
                // The render leaves its mask out, and it cuts all.
                try checks.expect("\(name), frame \(frames.count): cut to the notch's shape", view.layer?.mask === fade.shape && fade.shape.path?.boundingBox == view.bounds)
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
                context.cgContext.translateBy(x: 0, y: size.height); context.cgContext.scaleBy(x: 1, y: -1)
                context.cgContext.setBlendMode(.clear); context.cgContext.addRect(view.bounds); context.cgContext.addPath(fade.shape.path!); context.cgContext.fillPath(using: .evenOdd)
                NSGraphicsContext.restoreGraphicsState()
            }
            frames.append(rep)
            if watched, !view.state.isOpen { try checks.expect("\(name), frame \(frames.count - 1): nothing to press while it leaves", pressable() == 0) }
            if watched, view.state.isOpen { try checks.expect("\(name), frame \(frames.count - 1): no press while what is seen is not in its place", (pressable() > 0) == !(view.fade != nil && view.bounds.width < 0.95 * view.state.width)) }
            if let back, !turned, index == back {
                turned = true; turn = frames.count
                if view.state.isOpen { view.mouseExited(with: event(.mouseExited)) } else { view.mouseEntered(with: event(.mouseEntered)) }
                guard let next = surface.transition, next !== spring else { try checks.expect("\(name) turns round", false); return }
                next.stop(); spring = next; index = 0; count = Int((spring.duration * 60).rounded(.up))
            } else { index += 1 }
        }
        try checks.expect("\(name): over, nothing is left on top nor cut", view.fade == nil && view.layer?.mask == nil && view.layer?.sublayers?.contains { $0.name == "fade" } != true)
        try checks.expect("\(name): over, its controls are whole, and only there when open", view.stage.alphaValue == 1 && CATransform3DIsIdentity(view.stage.layer!.sublayerTransform)
            && (view.state.isOpen || pressable() == 0))
        surface.update(view.state.presentation)
        if watched {
            let lights = frames.map(light), strip = Int(view.state.notchHeight), row = lights.map(\.top).max()!
            // In a session, from the first to the last. At rest over the camera there is nothing to read: from where there is, until there is no more;
            // and there is soon.
            let rest = name.hasSuffix("en-reposo"), first = rest ? lights.firstIndex { $0.read.count > 60 } ?? 0 : 0, last = rest ? lights.lastIndex { $0.read.count > 60 } ?? 0 : lights.count - 1
            // Against the notch wholly open, which a film that turns round never shows.
            let most = max(lights.map(\.sum).max()!, open[rest] ?? 0); open[rest] = most
            try checks.expect("\(name): there is something to look at", last > first)
            if rest, name.hasPrefix("abrir") { try checks.expect("\(name): something to read in less than a tenth of a second (\(first))", first <= 4) }
            for (index, light) in lights.enumerated() {
                let edge = (light.read.map(\.x).min() ?? 9, frames[index].pixelsWide - 1 - (light.read.map(\.x).max() ?? frames[index].pixelsWide - 10))
                if index >= first, index <= last { try checks.expect("\(name), frame \(index): something to read, never an empty black (\(light.read.count) lit)", light.read.count > 60) }
                try checks.expect("\(name), frame \(index): nothing cut at the sides (\(edge) to spare)", edge.0 >= 4 && edge.1 >= 4)
                if index > 0 { let change = abs(light.sum - lights[index - 1].sum); try checks.expect("\(name), frame \(index): nothing comes or goes at once (\(change * 100 / most) % of its light)", change * 100 < 40 * most) }
                // The row beside the camera is little light next to all the rest: on its own.
                if index > 0, !rest { let change = abs(light.top - lights[index - 1].top); try checks.expect("\(name), frame \(index): the row beside the camera comes and goes little by little (\(change * 100 / row) %)", change * 100 < 40 * row) }
            }
            // Turning round goes on from what was seen: nothing dims nor lights up. The picture has twice the points of this film, and thin letters
            // change up to 7 % of their light between one and the other; the fade laid twice took half of it.
            if back != nil {
                let before = lights[turn - 1].sum, after = lights[turn].sum
                try checks.expect("\(name): turning round keeps the light (\(before) and then \(after))", abs(after - before) * 100 <= 10 * max(before, after))
            }
            // The folded row does not move from its place: folding, turning round or at rest its first letter is where it ends.
            // Without a camera there is no beside: the tabs that leave cross that strip, further out than the first letter.
            if view.state.notchWidth > 0, !rest, name == "cerrar" || back != nil, !view.state.isOpen {
                func start(_ index: Int) -> CGFloat? { lights[index].read.filter { $0.y < strip }.map { CGFloat($0.x) }.min().map { $0 - CGFloat(frames[index].pixelsWide) / 2 } }
                let end = start(frames.count - 1)!
                for index in lights.indices { if let at = start(index) { try checks.expect("\(name), frame \(index): the task keeps its place beside the camera (\(at) of \(end))", abs(at - end) <= 1.5) } }
            }
            if name.hasPrefix("cerrar") || back != nil, !view.state.isOpen { try checks.expect("\(name): what is left is beside the camera", lights.last!.read.allSatisfy { $0.y < strip }) }
        }
        let cell = NSSize(width: 520, height: 300), shown = Array(frames.prefix(24)), columns = 4, rows = (shown.count + columns - 1) / columns
        let sheet = NSImage(size: NSSize(width: cell.width * CGFloat(columns), height: cell.height * CGFloat(rows)), flipped: false) { rect in
            NSColor(white: 0.45, alpha: 1).setFill(); rect.fill()
            for (index, rep) in shown.enumerated() {
                let x = CGFloat(index % columns) * cell.width, top = rect.height - CGFloat(index / columns) * cell.height
                rep.draw(in: NSRect(x: x + (cell.width - rep.size.width) / 2, y: top - rep.size.height, width: rep.size.width, height: rep.size.height))
                ("\(index)" as NSString).draw(at: NSPoint(x: x + 4, y: top - cell.height + 4), withAttributes: [.foregroundColor: NSColor.white])
            }
            return true
        }
        let out = NSBitmapImageRep(data: sheet.tiffRepresentation!)!
        try out.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
    }
    surface.update(session("running")); surface.transition?.stop(); surface.transition?.currentProgress = 1; surface.update(session("running"))
    try film("abrir", watched: true) { view.mouseEntered(with: event(.mouseEntered)) }
    try film("cerrar", watched: true) { view.mouseExited(with: event(.mouseExited)) }
    for turn in [2, 5, 9, 12] { try film("vuelta-\(turn)", watched: true, back: turn) { view.mouseEntered(with: event(.mouseEntered)) } }
    // And the other way: back in while it was leaving.
    try film("abrir-otra-vez") { view.mouseEntered(with: event(.mouseEntered)) }
    try film("vuelta-a-abrir", watched: true, back: 4) { view.mouseExited(with: event(.mouseExited)) }
    try film("cerrar-otra-vez") { view.mouseExited(with: event(.mouseExited)) }
    try film("terminar") { surface.update(session("finished")) }
    try film("en-reposo") { surface.update(session("ready")) }
    if view.state.notchWidth > 0 {
        try film("abrir-en-reposo", watched: true) { view.mouseEntered(with: event(.mouseEntered)) }
        try film("cerrar-en-reposo", watched: true) { view.mouseExited(with: event(.mouseExited)) }
        for turn in [5, 17, 20] { try film("vuelta-\(turn)-en-reposo", watched: true, back: turn) { view.mouseEntered(with: event(.mouseEntered)) } }
    }
    try film("empezar") { surface.update(session("running")) }
}
private final class NotchFilmPreferences: ShellNotchPreferences { var notchEnabled = true }
