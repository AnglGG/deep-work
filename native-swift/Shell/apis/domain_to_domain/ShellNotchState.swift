import Foundation

// Pure geometry and state. No legacy NativeStatus or mouse/timer authority.
public struct ShellNotchState {
    public var notchWidth: Double
    public var notchHeight: Double
    public var enabled = true
    public var expanded = false
    public var menuTracking = false
    /// Typing a new task: the notch stays open until the field ends editing.
    public var editing = false
    public var reduceMotion = false
    /// No session and the work nudge is due: show the question instead of the clock.
    public var nudge = false
    /// A host notice (close the day) shown in the same wings as the nudge, before it; nil when none.
    public var notice: String?
    public var noticeFold = "Más tarde"
    /// The notice also shows over a running or paused session (a distraction alert).
    public var noticeOverSession = false
    /// The open notch has tabs (Bloque, Música, Tareas, Ritmo) and, on a screen with a physical notch, opens on hover
    /// even with no session. Off, it holds Pausar, Descanso and Terminar only. Set by composition.
    public var tabsEnabled = false
    public var tab: ShellNotchTab = .tasks
    /// Something is playing: the collapsed session shows its artwork instead of the task.
    public var playing = false
    /// T3 threads whose agent finished after Ángel last opened them: «N sin abrir» beside the session's minutes.
    public var unopened = 0
    /// macOS screen recording is active: its stop button can sit beside the notch, so the panel steps aside.
    public var screenCapture = false
    public var presentation: ShellPresentation
    public init(notchWidth: Double = 0, notchHeight: Double = 32, presentation: ShellPresentation) {
        self.notchWidth = notchWidth; self.notchHeight = notchHeight; self.presentation = presentation
    }
    public var nudging: Bool {
        (nudge || notice != nil) && presentation.phase == "ready"
            || notice != nil && noticeOverSession && ["running", "paused"].contains(presentation.phase)
    }
    public var sessionActive: Bool { ["running", "paused"].contains(presentation.phase) }
    public var shown: Bool { enabled && !screenCapture && (presentation.phase != "ready" || nudging) }
    /// No session, nothing to say, tabs on and a physical notch: an invisible black panel over the notch that opens on hover.
    public var resting: Bool { enabled && !screenCapture && tabsEnabled && notchWidth > 0 && presentation.phase == "ready" && !nudging }
    /// The panel is on screen, either showing something or resting over the notch.
    public var present: Bool { shown || resting }
    public var isOpen: Bool { present && expanded && !nudging && (sessionActive || resting) }
    public var tabs: [ShellNotchTab] { sessionActive ? ShellNotchTab.allCases : [.music, .tasks, .rhythm] }
    /// The tab the open notch shows: the chosen one when available, else Bloque in a session, else Tareas.
    public var shownTab: ShellNotchTab { tabs.contains(tab) ? tab : (sessionActive ? .block : .tasks) }
    /// Each side of the physical notch holds one half of the nudge (question left, dismissal right).
    public static let nudgeWing: Double = 150
    /// A running or paused session: the task on the left wing, «10 / 60 min» (or the break) on the right.
    public static let sessionWing: Double = 112
    public static let tabsWidth: Double = 560
    public static let tabsHeight: Double = 300
    /// «● N sin abrir» after the minutes, only over a running or paused session (never threads or subtasks).
    public var unopenedText: String? {
        unopened > 0 && !nudging && ["running", "paused"].contains(presentation.phase) ? "\(unopened) sin abrir" : nil
    }
    public var unopenedWing: Double { unopenedText.map { Double($0.count) * 6.6 + 24 } ?? 0 }
    public var clockWidth: Double { Double(presentation.phase == "finished" ? 66 : 56) + Double(max(0, presentation.clock.count - 5)) * 8 }
    public var collapsedWidth: Double {
        nudging ? notchWidth + Self.nudgeWing * 2
            : presentation.phase == "ready" ? notchWidth
            : presentation.phase == "finished" ? notchWidth + clockWidth * 2 : notchWidth + Self.sessionWing * 2 + unopenedWing * 2
    }
    public var width: Double { isOpen ? max(collapsedWidth + 60, tabsEnabled ? Self.tabsWidth : 420) : collapsedWidth }
    public var height: Double { isOpen ? notchHeight + (tabsEnabled ? Self.tabsHeight : 114) : notchHeight }
    /// Every collapsed shape is symmetric around the physical notch.
    public var collapsedOffset: Double { 0 }
    public mutating func hover(_ inside: Bool) { if !menuTracking && !editing { expanded = inside } }
    public mutating func update(_ value: ShellPresentation) {
        let changed = value.phase != presentation.phase
        presentation = value
        // A finished session, or the end of one, folds the notch; a resting notch keeps its hover between pulses.
        if changed && (value.phase == "finished" || value.phase == "ready") { expanded = false }
        if changed && sessionActive && expanded == false { tab = .block }
    }
}
