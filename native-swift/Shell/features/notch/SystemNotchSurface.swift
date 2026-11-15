import AppKit

public final class SystemNotchSurface: ShellSoundSurface, ShellNoticeSurface {
    var panel: NSPanel?
    var transition: NotchTransition?
    public let view: ShellNotchView
    private let preferences: any ShellNotchPreferences
    private let screen: () -> NSScreen?
    private let present: (NSPanel) -> Void
    private let makeWindow: () -> NSPanel
    private let reduceMotion: () -> Bool
    var spaceRecoveryNeeded: (NSPanel) -> Bool = { $0.isVisible && !$0.isOnActiveSpace }
    private var tokens: [NSObjectProtocol] = []
    var spaceObserver: NSObjectProtocol?
    var captureObservers: [NSObjectProtocol] = []
    private var updateCount = 0, presentCount = 0
    var spaceMismatchCount = 0, spaceEpoch = 0, recoveryAttempted = false
    private var lastUpdate: Date?
    private(set) var nudge = WorkNudgeMonitor()
    public init(preferences: any ShellNotchPreferences, screen: @escaping () -> NSScreen? = {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }, present: @escaping (NSPanel) -> Void = { $0.orderFrontRegardless() },
        makeWindow: @escaping () -> NSPanel = { NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false) },
        reduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
        watchesScreenCapture: Bool = true, action: @escaping (ShellAction) -> Void) {
        self.preferences = preferences; self.screen = screen; self.present = present; self.makeWindow = makeWindow; self.reduceMotion = reduceMotion
        let status = ShellPresentation(phase: "ready", clock: "0:00", objective: "", worked: "", mode: "timer", today: "")
        view = ShellNotchView(state: ShellNotchState(presentation: status), action: action)
        view.geometryChanged = { [weak self] in self?.layout() }
        for (name, tracking) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.view.state.menuTracking = tracking
            })
        }
        observeSpaceChanges()
        if watchesScreenCapture { observeScreenCapture() }
        attachNudge(nudge)
    }
    /// Replaces the nudge driver (tests inject a clock and frontmost app). Starts its coarse timer.
    func attachNudge(_ monitor: WorkNudgeMonitor) {
        nudge.stop(); nudge = monitor
        monitor.sessionActive = view.state.presentation.phase != "ready"
        monitor.changed = { [weak self] visible in
            guard let self else { return }
            self.view.state.nudge = visible; self.update(self.view.state.presentation)
        }
        view.snoozeNudge = { [weak monitor] in monitor?.snooze() }
        view.openedFromNudge = { [weak monitor] in monitor?.dismiss() }
        monitor.start()
    }
    public func update(_ presentation: ShellPresentation) {
        updateCount += 1; lastUpdate = Date()
        let phaseChange = view.state.presentation.phase != presentation.phase
        view.state.update(presentation); view.state.enabled = preferences.notchEnabled
        let sessionActive = presentation.phase != "ready"
        if nudge.sessionActive != sessionActive { nudge.sessionActive = sessionActive; nudge.evaluate() }
        view.state.reduceMotion = reduceMotion()
        if view.state.shown {
            recoverPanelIfNeeded()
            if panel == nil { makePanel() }
            layout(phaseChange: phaseChange); if let panel { presentCount += 1; present(panel) }
        } else { layout(phaseChange: phaseChange) }
    }
    public func updateSound(_ value: ShellSoundPresentation) { view.sound = value }
    public func showNotice(_ notice: ShellNotchNotice?) {
        view.state.notice = notice?.text
        view.state.noticeFold = notice?.fold ?? "Más tarde"
        view.state.noticeOverSession = notice?.overSession ?? false
        view.openNotice = { notice?.onOpen() }
        view.foldNotice = { notice?.onFold() }
        update(view.state.presentation)
    }
    public var diagnostics: NotchDiagnostics {
        NotchDiagnostics(enabled: preferences.notchEnabled, shouldShow: view.state.shown, panelExists: panel != nil,
            visible: panel?.isVisible ?? false, onActiveSpace: panel?.isOnActiveSpace ?? false,
            applicationHidden: NSRunningApplication.current.isHidden, updates: updateCount, presentAttempts: presentCount,
            phase: view.state.presentation.phase, alpha: panel.map { Double($0.alphaValue) }, lastUpdate: lastUpdate)
    }
    public func setEnabled(_ enabled: Bool) {
        preferences.notchEnabled = enabled; update(view.state.presentation)
    }
    private func makePanel() {
        let panel = makeWindow()
        panel.isReleasedWhenClosed = false; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = false; panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false; panel.hidesOnDeactivate = false; panel.contentView = view
        self.panel = panel
    }
    private func layout(phaseChange: Bool = false) {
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
        if !view.state.reduceMotion, let transition, transition.isAnimating, transition.destination == frame, transition.endAlpha == alpha { return }
        transition?.stop(); transition = nil
        guard panel.frame != frame || panel.alphaValue != alpha else { return }
        if panel.frame.isEmpty { panel.setFrame(frame, display: false); panel.alphaValue = 0 }
        if view.state.reduceMotion {
            panel.setFrame(frame, display: true); panel.alphaValue = alpha
            if alpha == 0 { panel.orderOut(nil) }
        } else {
            let animation = NotchTransition(panel: panel, destination: frame, alpha: alpha, phaseChange: phaseChange)
            transition = animation; animation.start()
        }
    }
    public func stop() { nudge.stop(); spaceEpoch += 1; transition?.stop(); transition = nil; panel?.orderOut(nil); panel = nil }
    deinit {
        stop(); tokens.forEach { NotificationCenter.default.removeObserver($0) }
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        captureObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }
}
public final class ShellDefaultsPreferences: ShellNotchPreferences {
    private let defaults: UserDefaults
    public init(defaults: UserDefaults) { self.defaults = defaults }
    public var notchEnabled: Bool {
        get { defaults.object(forKey: "notchEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "notchEnabled") }
    }
}
