import Foundation

// Pure geometry and state. No legacy NativeStatus or mouse/timer authority.
public struct ShellNotchState {
    public var notchWidth: Double
    public var notchHeight: Double
    public var enabled = true
    public var expanded = false
    public var menuTracking = false
    public var reduceMotion = false
    public var presentation: ShellPresentation
    public init(notchWidth: Double = 0, notchHeight: Double = 32, presentation: ShellPresentation) {
        self.notchWidth = notchWidth; self.notchHeight = notchHeight; self.presentation = presentation
    }
    public var shown: Bool { enabled && presentation.phase != "ready" }
    public var isOpen: Bool { expanded && presentation.phase != "finished" }
    public var clockWidth: Double { Double(presentation.phase == "finished" ? 66 : 56) + Double(max(0, presentation.clock.count - 5)) * 8 }
    public var collapsedWidth: Double { notchWidth + clockWidth * (presentation.phase == "finished" ? 2 : 1) }
    public var width: Double { isOpen ? max(collapsedWidth + 60, 420) : collapsedWidth }
    public var height: Double { isOpen ? notchHeight + 154 : notchHeight }
    public var collapsedOffset: Double { shown && notchWidth > 0 && presentation.phase != "finished" && !isOpen ? clockWidth / 2 : 0 }
    public mutating func hover(_ inside: Bool) { if !menuTracking { expanded = inside } }
    public mutating func update(_ value: ShellPresentation) {
        presentation = value
        if value.phase == "finished" || value.phase == "ready" { expanded = false }
    }
}
