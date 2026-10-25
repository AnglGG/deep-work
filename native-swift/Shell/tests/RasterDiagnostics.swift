import AppKit

// Capture evidence before the exact-pixel assertion, including failed runs.
func rasterDiagnostics(_ reference: NSView, _ host: NSView, _ root: URL, _ name: String, _ checks: Checks) throws {
    func capture(_ view: NSView) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
            pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = view.bounds.size; view.layoutSubtreeIfNeeded(); view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }
    func compare(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> [[String: Any]] {
        var result: [[String: Any]] = []
        let header = reference.bounds.height <= 580 ? 36 : 52
        let footer = reference.bounds.height <= 580 ? 80 : 88
        for y in stride(from: header * 2, to: Int(reference.bounds.height - CGFloat(footer)) * 2, by: 2) {
            for x in stride(from: 0, to: a.pixelsWide, by: 2) {
                var lhs = [Int](repeating: 0, count: 4), rhs = lhs
                a.getPixel(&lhs, atX: x, y: y); b.getPixel(&rhs, atX: x, y: y)
                if lhs != rhs { result.append(["x": x, "y": y, "lhs": lhs, "rhs": rhs]) }
            }
        }
        return result
    }
    let a = capture(reference), b = capture(host), aa = capture(reference), bb = capture(host)
    let decoded = NSBitmapImageRep(data: a.representation(using: .png, properties: [:])!)!
    let originalWindow = reference.window
    let wrapper = DiagnosticBackground(frame: reference.bounds)
    originalWindow?.contentView = wrapper; wrapper.addSubview(reference); reference.frame = wrapper.bounds
    wrapper.fill = nil; let nested = capture(wrapper)
    wrapper.fill = .black; let black = capture(wrapper)
    wrapper.fill = .white; let white = capture(wrapper)
    originalWindow?.contentView = reference
    let report: [String: Any] = ["nestedEmpty": compare(a,nested), "nestedBlack": compare(a,black), "nestedWhite": compare(a,white),
        "nestedBlackVsWhite": compare(black,white), "nestedVsHost": compare(nested,b), "pipeline": ["rawReferenceVsHost": compare(a,b), "referenceRepeat": compare(a,aa),
        "hostRepeat": compare(b,bb), "pngRoundtrip": compare(a,decoded),
        "referenceMetadata": "\(a.colorSpace) \(a.bitmapFormat.rawValue) \(a.bitsPerPixel) \(a.bytesPerRow)",
        "hostMetadata": "\(b.colorSpace) \(b.bitmapFormat.rawValue) \(b.bitsPerPixel) \(b.bytesPerRow)"]]
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        .write(to: root.appendingPathComponent(name + "-raster-diagnostic.json"))
    try checks.expect(name + " captures repeat exactly before PNG encoding", compare(a,aa).isEmpty && compare(b,bb).isEmpty)
    try checks.expect(name + " PNG encoding preserves raw samples", compare(a,decoded).isEmpty)
    try checks.expect(name + " parent background does not change opaque center", compare(black,white).isEmpty)
    try checks.expect(name + " matching nesting preserves exact center with unchanged content", compare(nested,b).isEmpty)
}

final class DiagnosticBackground: NSView {
    var fill: NSColor?
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { fill?.setFill(); if fill != nil { bounds.fill() } }
}
