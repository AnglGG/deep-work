import AppKit

public enum ShellDestination: Int, CaseIterable { case session, history, calendar }
public enum ShellAppearance: String, CaseIterable { case system, light, dark }
public enum ShellAction: Equatable {
    case show, toggle, pause, finish, distraction, sound, previous, next, agenda, undo
    /// «Descanso»: pauses the running session for `ShellHost.restMinutes` with a countdown in the notch.
    case rest
    case source(String), track(String), youtubeSource(String), musicLibrary, volume(Int), exportHistory, credits, revealData, about, quit
}
// Views retain their domain owner. Callbacks run synchronously on the host's main executor.
public struct ShellContent {
    public let view: NSView
    public let refresh: () -> Void
    /// The pulse's «time passed» render (every second on screen, every 15 s otherwise). Content that only shows
    /// minutes skips the seconds here; `refresh` stays a full render for real changes. Defaults to `refresh`.
    public let tick: () -> Void
    public let appearance: (Bool) -> Void
    public let focusPrimary: () -> Void
    public let pulse: () -> Void
    public let needsPulse: () -> Bool
    public let command: (ShellAction) -> Bool
    public init(view: NSView, refresh: @escaping () -> Void = {},
                appearance: @escaping (Bool) -> Void = { _ in }, focusPrimary: @escaping () -> Void = {}, command: @escaping (ShellAction) -> Bool = { _ in false }, pulse: @escaping () -> Void = {},
                needsPulse: @escaping () -> Bool = { false }, tick: (() -> Void)? = nil) {
        self.view = view; self.refresh = refresh; self.tick = tick ?? refresh; self.appearance = appearance; self.focusPrimary = focusPrimary; self.command = command
        self.pulse = pulse; self.needsPulse = needsPulse
    }
}
public struct ShellSlots {
    public let session: ShellContent
    public let history: ShellContent
    public let calendar: ShellContent
    public let sound: ShellContent
    public var calendarSettings: (@escaping () -> Void) -> NSView = { _ in NSView() }
    public init(session: ShellContent, history: ShellContent, calendar: ShellContent, sound: ShellContent) {
        self.session = session; self.history = history; self.calendar = calendar; self.sound = sound
    }
}
public protocol ShellStatusSurface: AnyObject {
    func update(_ presentation: ShellPresentation)
    func stop()
}
/// A short question the host shows in the notch wings while no session is open; it never takes focus.
/// `overSession` notices (a distraction during a deep session) also replace a running or paused session's wings.
public struct ShellNotchNotice {
    public var text: String
    /// Label of the right-wing button (folds the notice).
    public var fold: String
    public var onOpen: () -> Void
    public var onFold: () -> Void
    public var overSession: Bool
    public init(text: String, fold: String, overSession: Bool = false, onOpen: @escaping () -> Void, onFold: @escaping () -> Void) {
        self.text = text; self.fold = fold; self.overSession = overSession; self.onOpen = onOpen; self.onFold = onFold
    }
}
public protocol ShellNoticeSurface: AnyObject {
    func showNotice(_ notice: ShellNotchNotice?)
    /// T3 threads finished and not opened yet (0: none).
    func showUnopened(_ count: Int)
}
public extension ShellNoticeSurface { func showUnopened(_ count: Int) {} }
public protocol ShellPulseSource: AnyObject {
    func start(_ pulse: @escaping () -> Void)
    func stop()
}
public struct ShellAdapterFactories {
    public var pulse: () -> any ShellPulseSource
    public var surfaces: (@escaping (ShellAction) -> Void) -> [any ShellStatusSurface]
    public init(pulse: @escaping () -> any ShellPulseSource,
                surfaces: @escaping (@escaping (ShellAction) -> Void) -> [any ShellStatusSurface] = { _ in [] }) {
        self.pulse = pulse; self.surfaces = surfaces
    }
}
