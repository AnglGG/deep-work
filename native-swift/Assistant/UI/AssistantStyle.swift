import AppKit

/// The only colour table of the assistant panel (DESIGN.md tokens; dynamic, so a view follows its appearance).
enum AssistantStyle {
    struct Pair { let light: NSColor, dark: NSColor }

    static func gray(_ value: CGFloat) -> NSColor { NSColor(srgbRed: value / 255, green: value / 255, blue: value / 255, alpha: 1) }
    static func hex(_ value: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(value >> 16 & 0xff) / 255, green: CGFloat(value >> 8 & 0xff) / 255,
                blue: CGFloat(value & 0xff) / 255, alpha: 1)
    }
    static func dynamic(_ pair: Pair) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? pair.dark : pair.light }
    }

    static let pairs: [String: Pair] = [
        "foreground": Pair(light: gray(22), dark: gray(237)),
        "background": Pair(light: gray(250), dark: gray(17)),
        "muted": Pair(light: gray(97), dark: gray(170)),
        "line": Pair(light: gray(230), dark: gray(51)),
        "soft": Pair(light: gray(239), dark: gray(29)),
        // Dashed outline of a proposal: informative border, ≥ 3:1 on both backgrounds.
        "proposal": Pair(light: gray(118), dark: gray(140)),
        "error": Pair(light: hex(0xB3261E), dark: hex(0xFF8A80)),
        "todoist": Pair(light: hex(0xDB4035), dark: hex(0xE8675D)),
        "notion": Pair(light: gray(97), dark: gray(170)),
        "budgy": Pair(light: hex(0x2E8B57), dark: hex(0x4CB782)),
        "google": Pair(light: hex(0x3B78E7), dark: hex(0x6C9BF0)),
    ]
    static func color(_ name: String) -> NSColor { dynamic(pairs[name]!) }
    static let foreground = color("foreground"), background = color("background"), muted = color("muted")
    static let line = color("line"), soft = color("soft"), proposal = color("proposal"), error = color("error")
    static let google = color("google")

    /// Dot colour of a task origin, by the name the origin shows in text.
    static func origin(_ source: String) -> NSColor {
        switch source {
        case "Todoist": return color("todoist")
        case "Notion Budgy": return color("budgy")
        case let name where name.hasPrefix("Notion"): return color("notion")
        default: return muted
        }
    }

    static func font(_ size: CGFloat = 12, _ weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }
    static let mono = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
    /// Minimum hit height of every control (the design prefers 28 px).
    static let control: CGFloat = 28
}
