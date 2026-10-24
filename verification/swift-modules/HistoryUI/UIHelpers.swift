import AppKit

func find(_ view: NSView, _ id: String) -> NSView? {
    if view.identifier?.rawValue == id { return view }
    for child in view.subviews { if let result = find(child, id) { return result } }
    return nil
}
func click(_ view: NSView, _ id: String) throws {
    guard let control = find(view, id) as? NSButton else { throw NSError(domain: "Missing control " + id, code: 1) }
    control.scrollToVisible(control.bounds)
    control.performClick(nil)
    view.layoutSubtreeIfNeeded()
}
func snapshot(_ view: NSView, _ url: URL) throws {
    view.layoutSubtreeIfNeeded()
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
        pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = view.bounds.size
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}

func hasText(_ view: NSView, _ text: String) -> Bool {
    (view as? NSTextField)?.stringValue == text || view.subviews.contains { hasText($0, text) }
}
