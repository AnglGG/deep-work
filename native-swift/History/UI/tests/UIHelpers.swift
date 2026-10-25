import AppKit

func find(_ view: NSView, _ id: String) -> NSView? {
    if view.identifier?.rawValue == id { return view }
    for child in view.subviews { if let result = find(child, id) { return result } }
    return nil
}
func click(_ view: NSView, _ id: String) throws {
    if let control = find(view, id), control.isHidden, let row = control.superview,
       let details = row.subviews.first(where: { $0.identifier?.rawValue.hasPrefix("details-") == true }) as? NSButton { details.performClick(nil); view.layoutSubtreeIfNeeded() }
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
