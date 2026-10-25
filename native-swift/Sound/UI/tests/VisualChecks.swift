import AppKit
@testable import SoundUI
import SoundDomain

@MainActor func capture(_ view: NSView, _ url: URL) throws {
    view.layoutSubtreeIfNeeded()
    func invalidate(_ target: NSView) {
        target.needsDisplay = true
        for child in target.subviews { invalidate(child) }
    }
    invalidate(view)
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
        pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = view.bounds.size
    bitmap.bitmapData!.initialize(repeating: 0, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
    view.displayIgnoringOpacity(view.bounds, in: context)
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    if let surface = view.subviews.first, let pixels = bitmap.bitmapData {
        var opaque = 0
        for row in 0..<bitmap.pixelsHigh {
            for column in 0..<bitmap.pixelsWide {
                if pixels[row * bitmap.bytesPerRow + column * 4 + 3] > 240 { opaque += 1 }
            }
        }
        guard Double(opaque) > Double(surface.bounds.width * surface.bounds.height * 4) * 0.9 else {
            throw NSError(domain: "incomplete-hidden-render-" + url.lastPathComponent, code: 1)
        }
    }
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
    let dark = view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    NSColor(white: dark ? 0.045 : 0.98, alpha: 1).setFill()
    view.bounds.fill(using: .destinationOver)
    context.flushGraphics(); NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}
@MainActor func visualChecks(_ root: URL, _ view: SoundPanel, _ sound: SoundController, _ player: Player, _ c: Checks, expireUndo: () -> Void) throws {
    if view.adding { click(view, "youtube-add-toggle") }
    for (theme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        for (size, dimensions) in [("normal", NSSize(width: 560, height: 660)), ("compact", NSSize(width: 420, height: 520))] {
            view.appearance = NSAppearance(named: appearance)
            view.window?.setContentSize(dimensions); view.frame.size = dimensions
            try sound.choose(.music); view.refresh()
            try capture(view, root.appendingPathComponent("\(theme)-\(size)-music.png"))
            try c.expect("Music actions do not overlap " + theme + size,
                !find(view, "sound-next")!.frame.intersects(find(view, "music-import")!.frame))
            try sound.choose(.youtube)
            for item in sound.snapshot.library { try sound.remove(item.id) }
            expireUndo(); sound.clearMessage(); view.refresh()
            try capture(view, root.appendingPathComponent("\(theme)-\(size)-empty.png"))
            player.snapshot.error = "No se puede cargar esta lista."; sound.refresh()
            try capture(view, root.appendingPathComponent("\(theme)-\(size)-empty-error.png"))
            try c.expect("Empty error retry stays above volume " + theme + size,
                !find(view, "youtube-connect")!.frame.intersects(find(view, "sound-volume")!.frame))
            player.snapshot.error = ""; sound.clearMessage(); sound.refresh()
            try sound.add((0..<12).map { "https://youtube.com/playlist?list=PL123456789" + String($0) }.joined(separator: " "))
            try sound.selectSource("list:PL1234567890")
            player.snapshot.loading = true; sound.refresh()
            try capture(view, root.appendingPathComponent("\(theme)-\(size)-loading.png"))
            try c.expect("Loading cancel avoids add " + theme + size,
                !find(view, "youtube-cancel")!.frame.intersects(find(view, "youtube-save")!.frame))
            player.snapshot.loading = false
            player.snapshot.playing = true
            player.snapshot.title = "The Theory of Everything — Jóhann Jóhannsson · Cambridge, 1963"
            player.snapshot.playlistTitle = "Bandas sonoras para estudiar · Selección instrumental de cine"
            sound.clearMessage(); sound.refresh(); view.refresh()
            try capture(view, root.appendingPathComponent("\(theme)-\(size)-playing.png"))
            player.snapshot.playing = false; sound.refresh()
            player.snapshot.error = "No se pudo cargar la lista. Reintenta o elige otra."
            sound.refresh()
            try capture(view, root.appendingPathComponent("\(theme)-\(size)-error.png"))
            try c.expect("Retry avoids volume " + theme + size,
                !find(view, "youtube-connect")!.frame.intersects(find(view, "sound-volume")!.frame))
            try sound.remove("list:PL1234567891"); view.refresh(); view.layoutSubtreeIfNeeded()
            try c.expect("Error and delete undo keep track and volume reachable " + theme + size, !view.undo.frame.intersects(view.current.frame) && !view.retry.frame.intersects(view.volume.frame) && view.feedback.frame.height >= 30 && view.scroll.frame.height >= 64 && view.viewport.frame.maxY <= view.footer.frame.minY - 8)
            try capture(view, root.appendingPathComponent("\(theme)-\(size)-error-undo.png"))
            try soundLayoutChecks(view, c, theme + size + "error-undo")
            try sound.undoRemove(); expireUndo()
            player.snapshot.error = ""; sound.clearMessage(); sound.refresh()
            try sound.setShuffle(false)
            try capture(view, root.appendingPathComponent("\(theme)-\(size)-ordered.png"))
            let row = find(view, "list:PL1234567890")!
            let rename = row.subviews.compactMap { $0 as? NSButton }.first(where: { $0.title == "Renombrar" })!
            rename.performClick(nil)
            try capture(view, root.appendingPathComponent("\(theme)-\(size)-editing.png"))
            let edit = row.subviews.compactMap { $0 as? NSTextField }.first(where: { $0.isEditable })!
            if let text = view.window?.fieldEditor(true, for: edit) as? NSTextView {
                text.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            }
            try sound.setShuffle(true)
            try c.expect("Layout fits " + theme + size, view.subviews.allSatisfy { view.bounds.contains($0.frame) })
            try c.expect("Bounded native library scrolls " + theme + size,
                (find(view, "youtube-library") as! NSScrollView).documentView!.bounds.height > (size == "compact" ? 100 : 156))
        }
    }
}
