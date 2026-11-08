import Foundation

// Pure geometry and state. No legacy NativeStatus or mouse/timer authority.
public struct ShellNotchState {
    public var notchWidth: Double
    public var notchHeight: Double
    public var enabled = true
    public var expanded = false
    public var menuTracking = false
    public var reduceMotion = false
    /// No session and the work nudge is due: show the question instead of the clock.
    public var nudge = false
    /// A host notice (close the day) shown in the same wings as the nudge, before it; nil when none.
    public var notice: String?
    public var noticeFold = "Más tarde"
    public var presentation: ShellPresentation
    public init(notchWidth: Double = 0, notchHeight: Double = 32, presentation: ShellPresentation) {
        self.notchWidth = notchWidth; self.notchHeight = notchHeight; self.presentation = presentation
    }
    public var nudging: Bool { (nudge || notice != nil) && presentation.phase == "ready" }
    public var shown: Bool { enabled && (presentation.phase != "ready" || nudging) }
    public var isOpen: Bool { expanded && presentation.phase != "finished" && presentation.phase != "ready" }
    /// Each side of the physical notch holds one half of the nudge (question left, dismissal right).
    public static let nudgeWing: Double = 150
    public var clockWidth: Double { Double(presentation.phase == "finished" ? 66 : 56) + Double(max(0, presentation.clock.count - 5)) * 8 }
    public var collapsedWidth: Double { nudging ? notchWidth + Self.nudgeWing * 2 : notchWidth + clockWidth * (presentation.phase == "finished" ? 2 : 1) }
    public var width: Double { isOpen ? max(collapsedWidth + 60, 420) : collapsedWidth }
    public var height: Double { isOpen ? notchHeight + 154 : notchHeight }
    public var collapsedOffset: Double { shown && notchWidth > 0 && presentation.phase != "finished" && !nudging && !isOpen ? clockWidth / 2 : 0 }
    public mutating func hover(_ inside: Bool) { if !menuTracking { expanded = inside } }
    public mutating func update(_ value: ShellPresentation) {
        presentation = value
        if value.phase == "finished" || value.phase == "ready" { expanded = false }
    }
}
