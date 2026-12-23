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
    func film(_ name: String, _ begin: () -> Void) throws {
        begin()
        guard let spring = surface.transition else { try checks.expect("\(name) moves", false); return }
        spring.stop()
        let count = Int((spring.duration * 60).rounded(.up)); var frames: [NSBitmapImageRep] = [], sizes: [NSSize] = [], fades: [(leaving: Double, coming: Double)] = []
        for index in 0...count {
            spring.currentProgress = Float(index) / Float(count)
            view.layoutSubtreeIfNeeded()
            let size = view.bounds.size
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = size; view.cacheDisplay(in: view.bounds, to: rep)
            if let cover = view.fade?.cover, let context = NSGraphicsContext(bitmapImageRep: rep) {
                // The render draws the views; the fade is plain layers over them, hung from the top.
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
                context.cgContext.translateBy(x: 0, y: size.height); context.cgContext.scaleBy(x: 1, y: -1); cover.render(in: context.cgContext)
                context.cgContext.setBlendMode(.clear); context.cgContext.addRect(view.bounds); context.cgContext.addPath(view.fade!.shape.path!); context.cgContext.fillPath(using: .evenOdd)
                NSGraphicsContext.restoreGraphicsState()
            }
            frames.append(rep); sizes.append(size); fades.append((view.fade?.leaving ?? 0, view.fade?.coming ?? 1))
        }
        surface.update(view.state.presentation)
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
        for (index, rep) in frames.enumerated() where name == "abrir" || name == "cerrar" {
            let lit = light(rep), strip = Int(view.state.notchHeight)
            try checks.expect("\(name), frame \(index): something to read, never an empty black (\(lit.count) lit)", lit.count > 60)
            try checks.expect("\(name), frame \(index): nothing cut at the sides (\(lit.map(\.x).min() ?? 0)…\(lit.map(\.x).max() ?? 0) of \(rep.pixelsWide))", lit.allSatisfy { $0.x >= 4 && $0.x < rep.pixelsWide - 4 })
            // The folded row lives beside the camera: below it, only what the open notch had, leaving.
            if name == "cerrar", fades[index].leaving == 0 { try checks.expect("cerrar, frame \(index): the task stays beside the camera (lowest \(lit.map(\.y).max() ?? 0))", lit.allSatisfy { $0.y < strip }) }
            if index > 0 { try checks.expect("\(name), frame \(index): nothing comes or goes at once (\(fades[index - 1]) → \(fades[index]))", abs(fades[index].leaving - fades[index - 1].leaving) < 0.3 && abs(fades[index].coming - fades[index - 1].coming) < 0.3) }
        }
        try checks.expect("\(name): over, nothing is left on top", view.fade == nil && view.layer?.mask == nil && view.layer?.sublayers?.contains { $0.zPosition == 1000 } != true)
        print(name, "fotogramas", frames.count, "tamaños", sizes.prefix(24).map { "\(Int($0.width))×\(Int($0.height))" }.joined(separator: " "))
    }
    /// Pixels bright enough to read.
    func light(_ rep: NSBitmapImageRep) -> [(x: Int, y: Int)] {
        var found: [(x: Int, y: Int)] = []; let data = rep.bitmapData!, row = rep.bytesPerRow, step = rep.samplesPerPixel
        for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide { let at = y * row + x * step; if data[at + 3] > 200, max(data[at], data[at + 1], data[at + 2]) > 70 { found.append((x, y)) } } }
        return found
    }
    surface.update(session("running")); surface.transition?.stop(); surface.transition?.currentProgress = 1; surface.update(session("running"))
    try film("abrir") { view.mouseEntered(with: event(.mouseEntered)) }
    try film("cerrar") { view.mouseExited(with: event(.mouseExited)) }
    try film("terminar") { surface.update(session("finished")) }
    try film("en-reposo") { surface.update(session("ready")) }
    try film("empezar") { surface.update(session("running")) }
}
private final class NotchFilmPreferences: ShellNotchPreferences { var notchEnabled = true }
