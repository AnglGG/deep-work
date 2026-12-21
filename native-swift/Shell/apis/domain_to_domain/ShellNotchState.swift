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
    /// A host notice (close the day) shown in the wings instead of the hidden ready state; nil when none.
    public var notice: String?
    public var noticeFold = "Más tarde"
    /// The notice also shows over a running or paused session (a distraction alert).
    public var noticeOverSession = false
    /// The open notch has tabs (Bloque, Tareas) and, on a screen with a physical notch, opens on hover
    /// even with no session. Off, it holds Pausar, Descanso and Terminar only. Set by composition.
    public var tabsEnabled = false
    public var tab: ShellNotchTab = .tasks
    /// The «Despierto» tab exists (composition offers keep-awake). Set from the feed.
    public var keepAwakeTab = false
    /// macOS screen recording is active: its stop button can sit beside the notch, so the panel steps aside.
    public var screenCapture = false
    public var presentation: ShellPresentation
    public init(notchWidth: Double = 0, notchHeight: Double = 32, presentation: ShellPresentation) {
        self.notchWidth = notchWidth; self.notchHeight = notchHeight; self.presentation = presentation
    }
    public var nudging: Bool {
        notice != nil && presentation.phase == "ready"
            || notice != nil && noticeOverSession && ["running", "paused"].contains(presentation.phase)
    }
    public var sessionActive: Bool { ["running", "paused"].contains(presentation.phase) }
    public var shown: Bool { enabled && !screenCapture && (presentation.phase != "ready" || nudging) }
    /// No session, nothing to say, tabs on and a physical notch: an invisible black panel over the notch that opens on hover.
    public var resting: Bool { enabled && !screenCapture && tabsEnabled && notchWidth > 0 && presentation.phase == "ready" && !nudging }
    /// The panel is on screen, either showing something or resting over the notch.
    public var present: Bool { shown || resting }
    /// Hover always wins during a session: a notice over it («Quedan 5 min», «Tiempo cumplido») waits in the collapsed
    /// wings while the open notch shows its tabs. With no session a notice keeps the notch collapsed (it has no tabs to show).
    public var isOpen: Bool { present && expanded && (sessionActive || resting) }
    /// A notice in the collapsed wings: nudging and not opened over by hover.
    public var noticeInWings: Bool { nudging && !isOpen }
    public var tabs: [ShellNotchTab] { (sessionActive ? [.block, .tasks] : [.tasks]) + (keepAwakeTab ? [.awake] : []) }
    /// The tab the open notch shows: the chosen one when available, else Bloque in a session, else Tareas.
    public var shownTab: ShellNotchTab { tabs.contains(tab) ? tab : (sessionActive ? .block : .tasks) }
    /// Each side of the physical notch holds one half of the notice (text left, its fold button right).
    public static let nudgeWing: Double = 150
    /// A running or paused session: the task on the left wing, the clock and its ring (or the break) on the right.
    public static let sessionWing: Double = 130
    /// Compact open notch: 420 pt of content between 16 pt margins, room for Bloque's three buttons (wider only when the
    /// collapsed session is).
    public static let tabsWidth: Double = 452
    public static let margin: Double = 16
    /// The tab bar over the content: 2 under the physical notch (its height is `notchHeight`), 28 tall, 8 above the content.
    public static let tabBarHeight: Double = 38
    /// The tallest a tab's content gets; each tab asks for what it needs (`contentHeight`).
    public static let maxContentHeight: Double = 340
    public var contentHeight: Double = ShellNotchState.maxContentHeight
    public var clockWidth: Double { Double(presentation.phase == "finished" ? 66 : 56) + Double(max(0, presentation.clock.count - 5)) * 8 }
    public var collapsedWidth: Double {
        nudging ? notchWidth + Self.nudgeWing * 2
            : presentation.phase == "ready" ? notchWidth
            : presentation.phase == "finished" ? notchWidth + clockWidth * 2 : notchWidth + Self.sessionWing * 2
    }
    /// The session's own collapsed width, without a notice's wings: the open notch is sized from it, so a notice arriving
    /// or leaving never resizes an open panel.
    var sessionCollapsedWidth: Double { presentation.phase == "finished" ? notchWidth + clockWidth * 2 : notchWidth + Self.sessionWing * 2 }
    public var width: Double { isOpen ? max((sessionActive ? sessionCollapsedWidth : collapsedWidth) + 60, tabsEnabled ? Self.tabsWidth : 420) : collapsedWidth }
    public var height: Double {
        isOpen ? notchHeight + (tabsEnabled ? Self.tabBarHeight + min(contentHeight, Self.maxContentHeight) + Self.margin : 114) : notchHeight
    }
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
