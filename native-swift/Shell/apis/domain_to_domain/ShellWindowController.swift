import AppKit

// Constructing a host/window never presents it or changes application activation policy.
public final class ShellWindowController: NSObject, NSWindowDelegate {
    public let window: NSWindow
    public let host: ShellHost
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private let presentationAllowed: Bool
    public init(host: ShellHost, size: NSSize = NSSize(width: 1440, height: 900),
                frameAutosaveName: String? = nil, presentationAllowed: Bool = false) {
        self.host = host; self.presentationAllowed = presentationAllowed
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        // The organizer draws its own 52 px toolbar under a transparent title bar; an empty unified toolbar
        // centres the window buttons in that band.
        window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
        let toolbar = NSToolbar(identifier: "DeepWorkOrganizer"); toolbar.showsBaselineSeparator = false
        window.toolbar = toolbar; window.toolbarStyle = .unified
        window.title = "Deep Work"; window.isReleasedWhenClosed = false
        // Every token is sRGB: 32-bit BGRA backing stores instead of the 64-bit RGhA of a P3 screen (half the RAM).
        window.colorSpace = .sRGB
        window.contentMinSize = NSSize(width: 960, height: 600)
        host.view.presentationsAllowed = presentationAllowed
        window.contentView = host.view; window.delegate = self
        if let name = frameAutosaveName { window.setFrameAutosaveName(name) }
        host.onShow = { [weak self] in self?.show() }
        host.onHide = { [weak self] in
            guard let window = self?.window else { return }
            window.orderOut(nil)
            // Opened again, it starts as the first time; a text being written keeps its place.
            if let first = window.initialFirstResponder, !(window.firstResponder is NSText) { window.makeFirstResponder(first) }
        }
        window.appearance = host.view.appearance
    }
    public func show() {
        guard presentationAllowed else { return }
        chooseFirstFocus()
        window.makeKeyAndOrderFront(nil); host.windowVisible = true
        // Composition decides whether an explicit user action should activate the application.
    }
    /// Left to AppKit, the window opens with the focus on its first view from the top: the date, with its ring. With a
    /// choice made, AppKit no longer links the ⇥ order as the window opens, so it is linked here.
    func chooseFirstFocus() {
        guard window.initialFirstResponder == nil, let first = host.view.firstFocus() else { return }
        window.recalculateKeyViewLoop(); window.initialFirstResponder = first
    }
    public func observeLifecycle() {
        guard observers.isEmpty else { return }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.willSleepNotification) { [weak host] in _ = host?.suspend() }
        observe(.default, NSApplication.didBecomeActiveNotification) { [weak host] in host?.foreground() }
        observe(.default, NSApplication.didResignActiveNotification) { [weak host] in host?.applicationActive = false }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { [weak host] in host?.refresh() }
        observe(.default, NSWindow.didChangeOcclusionStateNotification) { [weak self] in
            guard let self else { return }
            self.host.windowVisible = self.window.isVisible && self.window.occlusionState.contains(.visible)
        }
    }
    private func observe(_ center: NotificationCenter, _ name: Notification.Name, action: @escaping () -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in action() }))
    }
    public func windowShouldClose(_ sender: NSWindow) -> Bool { _ = host.close(); return false }
    public func windowDidMiniaturize(_ notification: Notification) { host.windowVisible = false }
    public func windowDidDeminiaturize(_ notification: Notification) { host.windowVisible = window.isVisible; host.refresh() }
    public func shouldTerminate() -> NSApplication.TerminateReply { host.prepareTermination() ? .terminateNow : .terminateCancel }
    public func reopen() { host.reopen() }
    deinit { for (center, token) in observers { center.removeObserver(token) } }
}
