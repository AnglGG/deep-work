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
    /// The notice also shows over a running or paused session (a distraction alert).
    public var noticeOverSession = false
    /// False in the single-screen organizer: the open notch holds Pausar, Descanso and Terminar only (no sound row).
    public var soundControls = true
    /// T3 threads whose agent finished after Ángel last opened them: «N sin abrir» beside the session's minutes.
    public var unopened = 0
    public var presentation: ShellPresentation
    public init(notchWidth: Double = 0, notchHeight: Double = 32, presentation: ShellPresentation) {
        self.notchWidth = notchWidth; self.notchHeight = notchHeight; self.presentation = presentation
    }
    public var nudging: Bool {
        (nudge || notice != nil) && presentation.phase == "ready"
            || notice != nil && noticeOverSession && ["running", "paused"].contains(presentation.phase)
    }
    public var shown: Bool { enabled && (presentation.phase != "ready" || nudging) }
    public var isOpen: Bool { expanded && presentation.phase != "finished" && presentation.phase != "ready" && !nudging }
    /// Each side of the physical notch holds one half of the nudge (question left, dismissal right).
    public static let nudgeWing: Double = 150
    /// A running or paused session: the task on the left wing, «10 / 60 min» (or the break) on the right.
    public static let sessionWing: Double = 112
    /// «● N sin abrir» after the minutes, only over a running or paused session (never threads or subtasks).
    public var unopenedText: String? {
        unopened > 0 && !nudging && ["running", "paused"].contains(presentation.phase) ? "\(unopened) sin abrir" : nil
    }
    public var unopenedWing: Double { unopenedText.map { Double($0.count) * 6.6 + 24 } ?? 0 }
    public var clockWidth: Double { Double(presentation.phase == "finished" ? 66 : 56) + Double(max(0, presentation.clock.count - 5)) * 8 }
    public var collapsedWidth: Double {
        nudging ? notchWidth + Self.nudgeWing * 2
            : presentation.phase == "finished" ? notchWidth + clockWidth * 2 : notchWidth + Self.sessionWing * 2 + unopenedWing * 2
    }
    public var width: Double { isOpen ? max(collapsedWidth + 60, 420) : collapsedWidth }
    public var height: Double { isOpen ? notchHeight + (soundControls ? 154 : 114) : notchHeight }
    /// Every collapsed shape is symmetric around the physical notch.
    public var collapsedOffset: Double { 0 }
    public mutating func hover(_ inside: Bool) { if !menuTracking { expanded = inside } }
    public mutating func update(_ value: ShellPresentation) {
        presentation = value
        if value.phase == "finished" || value.phase == "ready" { expanded = false }
    }
}
