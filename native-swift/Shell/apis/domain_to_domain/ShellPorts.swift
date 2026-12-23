import AppKit

public enum ShellAction: Equatable {
    case show, toggle, pause, finish, undo
    case revealData, about, quit
}
// Views retain their domain owner. Callbacks run synchronously on the host's main executor.
public struct ShellContent {
    public let view: NSView
    public let refresh: () -> Void
    /// The pulse's «time passed» render (every second on screen, every 15 s otherwise): content that only shows
    /// minutes skips the seconds here; `refresh` stays a full render for real changes.
    public let tick: () -> Void
    public init(view: NSView, refresh: @escaping () -> Void = {}, tick: (() -> Void)? = nil) {
        self.view = view; self.refresh = refresh; self.tick = tick ?? refresh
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
}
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
