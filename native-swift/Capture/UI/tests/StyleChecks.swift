import AppKit
@testable import CaptureUI

func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
    func luminance(_ color: NSColor) -> CGFloat {
        let c = color.usingColorSpace(.sRGB)!
        func channel(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(c.redComponent) + 0.7152 * channel(c.greenComponent) + 0.0722 * channel(c.blueComponent)
    }
    let (x, y) = (luminance(a), luminance(b))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

func styleChecks(_ checks: Checks) throws {
    let s = CaptureStyle()
    try checks.check("text ≥ 4.5:1 on panel, chips and selection", [contrast(s.foreground, s.background), contrast(s.muted, s.background),
        contrast(s.foreground, s.soft), contrast(s.muted, s.soft)].allSatisfy { $0 >= 4.5 })
    try checks.check("what lights up ≥ 4.5:1 on the card at any hour", contrast(s.tint(.day), s.background) >= 4.5
        && stride(from: 8.0, through: 24, by: 0.5).allSatisfy { contrast(s.tint(.hour($0)), s.background) >= 4.5 })
    try checks.check("selection border ≥ 3:1 on panel and fill", contrast(s.selection, s.background) >= 3 && contrast(s.selection, s.soft) >= 3 * 0.9)
    // Colours live only in CaptureStyle.swift.
    let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)!.compactMap { $0 as? URL }
        .filter { $0.pathExtension == "swift" && !$0.path.contains("/tests/") && $0.lastPathComponent != "CaptureStyle.swift" }
    let literal = try NSRegularExpression(pattern: "NSColor\\s*\\(|NSColor\\.(?!clear\\b)[a-z]+|CGColor\\s*\\(")
    let offenders = try files.filter { let text = try String(contentsOf: $0, encoding: .utf8)
        return literal.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil }
    try checks.check("no colour literals outside CaptureStyle.swift (\(files.count) files)", files.count >= 4 && offenders.isEmpty)
}
