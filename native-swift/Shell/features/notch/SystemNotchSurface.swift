import AppKit

public final class SystemNotchSurface: ShellStatusSurface, ShellNoticeSurface {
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
    /// The window that held the keyboard before `focusControls`, given it back on Esc; nil when another app had it.
    weak var keyboardReturn: NSWindow?
    /// The notch holds the keyboard on purpose (`focusControls`) until it folds or the panel resigns key.
    private(set) var keyboardOpened = false
    private var keyToken: NSObjectProtocol?
    /// Seams for the hidden checks: the app's key window, making the panel key, and handing the keyboard back.
    var currentKeyWindow: () -> NSWindow? = { NSApp.keyWindow }
    var makeKey: (NSPanel) -> Void = { $0.makeKey() }
    var restoreKey: (NSPanel, NSWindow?) -> Void = SystemNotchSurface.restoreKey
    public init(preferences: any ShellNotchPreferences, screen: @escaping () -> NSScreen? = {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }, present: @escaping (NSPanel) -> Void = { $0.orderFrontRegardless() },
        makeWindow: @escaping () -> NSPanel = { NotchPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false) },
        reduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
        watchesScreenCapture: Bool = true, action: @escaping (ShellAction) -> Void) {
        self.preferences = preferences; self.screen = screen; self.present = present; self.makeWindow = makeWindow; self.reduceMotion = reduceMotion
        let status = ShellPresentation(phase: "ready", clock: "0:00", objective: "", worked: "", mode: "timer")
        view = ShellNotchView(state: ShellNotchState(presentation: status), action: action)
        view.fades = true
        view.geometryChanged = { [weak self] in self?.layout(); self?.releaseKeyboardIfFolded() }
        view.keyboardFolded = { [weak self] in self?.releaseKeyboardIfFolded() }
        for (name, tracking) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.view.state.menuTracking = tracking
                // An exit while the menu tracked was ignored: fold now if the pointer is outside.
                if !tracking, let window = self.view.window, !NSMouseInRect(NSEvent.mouseLocation, window.frame, false) {
                    self.view.state.hover(false); self.layout()
                }
            })
        }
        observeSpaceChanges()
        if watchesScreenCapture { observeScreenCapture() }
    }
    public func update(_ presentation: ShellPresentation) {
        updateCount += 1; lastUpdate = Date()
        let phaseChange = view.state.presentation.phase != presentation.phase
        view.state.update(presentation); view.state.enabled = preferences.notchEnabled
        view.state.reduceMotion = reduceMotion()
        measure()
        if view.state.present {
            recoverPanelIfNeeded()
            if panel == nil { makePanel() }
            layout(phaseChange: phaseChange); if let panel { presentCount += 1; present(panel) }
        } else { layout(phaseChange: phaseChange) }
    }
    /// Tabs (Bloque, Música, Tareas, Ritmo) and the resting panel over a physical notch. Off by default.
    public var tabsEnabled: Bool {
        get { view.state.tabsEnabled }
        set { guard newValue != view.state.tabsEnabled else { return }; view.state.tabsEnabled = newValue; update(view.state.presentation) }
    }
    /// What the tabs show. Cheap when nothing changed: the view compares before drawing.
    public func updateFeed(_ feed: ShellNotchFeed) { view.feed = feed }
    /// The answer to one press of a task's circle (`events.complete`), success or refusal: see `ShellNotchView.settle`.
    /// `queued: true`: accepted locally, reaching the origin later («pendiente de sincronizar» on the row).
    public func settleTask(_ id: String, done: Bool, refusal: String? = nil, queued: Bool = false) {
        view.settle(taskID: id, done: done, refusal: refusal, queued: queued)
    }
    /// The notch's «Terminar bloque» («Terminar» without tabs, and VoiceOver's press on it). Nil (the default): it sends
    /// `.finish` to `action`, so `ShellHost.perform(.finish)` runs `commands.finish()` and shows the window. Set by
    /// composition: the notch calls it instead and does nothing else (no `.finish`, no window shown or raised), so the
    /// composition can finish the block its own way (its review, its «Deshacer») and answer in the notch with
    /// `showNotice(_:)`. Main thread.
    public var finishOverride: (() -> Void)? {
        get { view.finishOverride }
        set { view.finishOverride = newValue }
    }
    public var events: ShellNotchEvents {
        get { view.events }
        set { view.events = newValue; view.needsLayout = true }
    }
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
    /// The physical notch, measured before any panel exists: the resting panel needs it to decide whether to appear.
    private func measure(_ target: NSScreen? = nil) {
        guard let screen = target ?? screen() else { return }
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            let width = screen.frame.width - left.width - right.width, height = screen.safeAreaInsets.top
            if view.state.notchWidth != width { view.state.notchWidth = width }
            if view.state.notchHeight != height { view.state.notchHeight = height }
        } else {
            let height = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
            if view.state.notchWidth != 0 { view.state.notchWidth = 0 }
            if view.state.notchHeight != height { view.state.notchHeight = height }
        }
    }
    private func makePanel() {
        let panel = makeWindow()
        // Only the «Nueva tarea» field asks for key; clicks elsewhere never take focus from the frontmost app.
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = false; panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false; panel.hidesOnDeactivate = false; panel.contentView = view
        self.panel = panel
        if let keyToken { NotificationCenter.default.removeObserver(keyToken) }
        // A click in another window ends the keyboard entry; the notch folds unless the pointer is over it.
        keyToken = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            guard let self, self.keyboardOpened else { return }
            self.keyboardOpened = false; self.keyboardReturn = nil
            if let window = self.view.window, !NSMouseInRect(NSEvent.mouseLocation, window.frame, false) { self.view.state.hover(false); self.layout() }
        }
    }
    /// Keyboard entry into the notch («Controles del bloque», ⌘⇧B): opens it (Bloque during a session, else Tareas over a
    /// resting notch), makes its nonactivating panel key without activating the app, and selects «Pausar» (or the first
    /// task's circle). Tab walks the controls, Space presses, Esc folds the notch and gives the keyboard back to the window
    /// that had it. False when there is nothing to open (no session and no resting notch, notch off, screen recording).
    @discardableResult public func focusControls() -> Bool {
        guard view.state.present, view.state.sessionActive || view.state.resting else { return false }
        if panel == nil { makePanel() }
        guard let panel else { return false }
        if !keyboardOpened {
            let previous = currentKeyWindow()
            keyboardReturn = previous === panel ? nil : previous
        }
        if view.state.sessionActive { view.state.tab = .block }
        view.state.expanded = true
        layout(); presentCount += 1; present(panel)
        keyboardOpened = true
        makeKey(panel)
        view.needsLayout = true; view.layoutSubtreeIfNeeded()
        if let entry = view.keyboardEntry { panel.makeFirstResponder(entry) }
        return true
    }
    /// Once the notch folds after `focusControls`, the keyboard goes back where it was.
    private func releaseKeyboardIfFolded() {
        guard keyboardOpened, !view.state.isOpen, let panel else { return }
        keyboardOpened = false
        panel.makeFirstResponder(nil)
        restoreKey(panel, keyboardReturn); keyboardReturn = nil
    }
    /// The previous window of this app takes the key back; with none (another app had the keyboard), ordering the panel
    /// out and in again lets the window server hand it back to the frontmost app.
    static func restoreKey(_ panel: NSPanel, _ previous: NSWindow?) {
        if let previous, previous.isVisible, previous.canBecomeKey { previous.makeKey(); return }
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil); panel.orderFrontRegardless()
    }
    private func layout(phaseChange: Bool = false) {
        guard let panel, let screen = screen() else { return }
        measure(screen)
        let present = view.state.present
        let size = NSSize(width: present ? view.state.width : max(60, view.state.notchWidth), height: present ? view.state.height : view.state.notchHeight)
        let frame = NotchTransition.whole(NSRect(x: screen.frame.midX - size.width / 2 + view.state.collapsedOffset,
            y: screen.frame.maxY - size.height, width: size.width, height: size.height))
        let alpha: CGFloat = present ? 1 : 0
        if !view.state.reduceMotion, let transition, transition.isAnimating, !transition.overdue, transition.destination == frame, transition.endAlpha == alpha { return }
        if let transition, !transition.isAnimating || transition.overdue, transition.destination == frame, transition.endAlpha == alpha {
            // The spring already ended on this destination (under load, perhaps without its last frame), or it is stuck half way
            // (the display went off): land exactly, never replay it.
            transition.stop(); self.transition = nil; view.endFade()
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            panel.alphaValue = alpha
            if alpha == 0 { panel.orderOut(nil) }
            return
        }
        // A spring that only corrects the size goes on with the fade where the last one left it; a new opening or fold starts at 0.
        let gone = view.fade.map(\.elapsed) ?? 0
        transition?.stop(); transition = nil
        guard panel.frame != frame || panel.alphaValue != alpha else { view.endFade(); return }
        if panel.frame.isEmpty { panel.setFrame(frame, display: false); panel.alphaValue = 0 }
        if view.state.reduceMotion {
            view.endFade(); panel.setFrame(frame, display: true); panel.alphaValue = alpha
            if alpha == 0 { panel.orderOut(nil) }
        } else {
            let animation = NotchTransition(panel: panel, destination: frame, alpha: alpha, phaseChange: phaseChange)
            animation.before = gone; animation.stepped = { [weak view] in view?.stepFade($0) }
            view.stepFade(gone); transition = animation; animation.start()
            // Looked at once when it should be over: a paused block has no pulse that would.
            DispatchQueue.main.asyncAfter(deadline: .now() + animation.duration + NotchTransition.grace + 0.1) { [weak self, weak animation] in
                if let self, let animation, self.transition === animation { self.layout() }
            }
        }
    }
    public func stop() { spaceEpoch += 1; transition?.stop(); transition = nil; panel?.orderOut(nil); panel = nil }
    deinit {
        stop(); tokens.forEach { NotificationCenter.default.removeObserver($0) }
        if let keyToken { NotificationCenter.default.removeObserver(keyToken) }
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        captureObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }
}
/// The notch's panel: it may become key, but only for the text field (`becomesKeyOnlyIfNeeded`), never activating the app.
public final class NotchPanel: NSPanel {
    public override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
    }
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }
}
public final class ShellDefaultsPreferences: ShellNotchPreferences {
    private let defaults: UserDefaults
    public init(defaults: UserDefaults) { self.defaults = defaults }
    public var notchEnabled: Bool {
        get { defaults.object(forKey: "notchEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "notchEnabled") }
    }
}
