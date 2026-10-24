import AppKit

public final class SystemNotchSurface: ShellSoundSurface {
    private var panel: NSPanel?
    private var transition: NotchTransition?
    public let view: ShellNotchView
    private let preferences: any ShellNotchPreferences
    private let screen: () -> NSScreen?
    private var tokens: [NSObjectProtocol] = []
    public init(preferences: any ShellNotchPreferences, screen: @escaping () -> NSScreen? = {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }, action: @escaping (ShellAction) -> Void) {
        self.preferences = preferences; self.screen = screen
        let status = ShellPresentation(phase: "ready", clock: "0:00", objective: "", worked: "", mode: "timer", today: "")
        view = ShellNotchView(state: ShellNotchState(presentation: status), action: action)
        view.geometryChanged = { [weak self] in self?.layout() }
        for (name, tracking) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.view.state.menuTracking = tracking
            })
        }
    }
    public func update(_ presentation: ShellPresentation) {
        view.state.update(presentation); view.state.enabled = preferences.notchEnabled
        view.state.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if view.state.shown {
            if panel == nil { makePanel() }
            layout(); panel?.orderFrontRegardless()
        } else { layout() }
    }
    public func updateSound(_ value: ShellSoundPresentation) { view.sound = value }
    public func setEnabled(_ enabled: Bool) {
        preferences.notchEnabled = enabled; update(view.state.presentation)
    }
    private func makePanel() {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = false; panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false; panel.hidesOnDeactivate = false; panel.contentView = view
        self.panel = panel
    }
    private func layout() {
        guard let panel, let screen = screen() else { return }
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            view.state.notchWidth = screen.frame.width - left.width - right.width
            view.state.notchHeight = screen.safeAreaInsets.top
        } else {
            view.state.notchWidth = 0; view.state.notchHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
        }
        let size = NSSize(width: view.state.shown ? view.state.width : max(60, view.state.notchWidth), height: view.state.shown ? view.state.height : view.state.notchHeight)
        let frame = NSRect(x: screen.frame.midX - size.width / 2 + view.state.collapsedOffset,
            y: screen.frame.maxY - size.height, width: size.width, height: size.height)
        let alpha: CGFloat = view.state.shown ? 1 : 0
        guard panel.frame != frame || panel.alphaValue != alpha else { return }
        transition?.stop()
        if panel.frame.isEmpty { panel.setFrame(frame, display: false); panel.alphaValue = 0 }
        if view.state.reduceMotion {
            panel.setFrame(frame, display: true); panel.alphaValue = alpha
            if alpha == 0 { panel.orderOut(nil) }
        } else {
            let animation = NotchTransition(panel: panel, destination: frame, alpha: alpha)
            transition = animation; animation.start()
        }
    }
    public func stop() { transition?.stop(); transition = nil; panel?.orderOut(nil); panel = nil }
    deinit { stop(); tokens.forEach { NotificationCenter.default.removeObserver($0) } }
}
public final class ShellDefaultsPreferences: ShellNotchPreferences {
    private let defaults: UserDefaults
    public init(defaults: UserDefaults) { self.defaults = defaults }
    public var notchEnabled: Bool {
        get { defaults.object(forKey: "notchEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "notchEnabled") }
    }
}
