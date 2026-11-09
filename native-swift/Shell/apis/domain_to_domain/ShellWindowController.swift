import AppKit

// Constructing a host/window never presents it or changes application activation policy.
public final class ShellWindowController: NSObject, NSWindowDelegate {
    public let window: NSWindow
    public let host: ShellHost
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private let presentationAllowed: Bool
    public static let legacySize = NSSize(width: 560, height: 660), organizerSize = NSSize(width: 1440, height: 900)
    public init(host: ShellHost, size: NSSize = ShellWindowController.legacySize,
                frameAutosaveName: String? = nil, presentationAllowed: Bool = false) {
        self.host = host; self.presentationAllowed = presentationAllowed
        let single = host.singleScreen
        window = NSWindow(contentRect: NSRect(origin: .zero, size: single && size == Self.legacySize ? Self.organizerSize : size),
            styleMask: single ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
                : [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init()
        if single {
            // The organizer draws its own 52 px toolbar under a transparent title bar; an empty unified toolbar
            // centres the window buttons in that band. The theme follows the host's appearance.
            window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
            let toolbar = NSToolbar(identifier: "DeepWorkOrganizer"); toolbar.showsBaselineSeparator = false
            window.toolbar = toolbar; window.toolbarStyle = .unified
        }
        window.title = "Deep Work"; window.isReleasedWhenClosed = false
        // Backing stores in Display P3: the session dial renders its frames in that space, so composing a rolling frame
        // is a copy, and the conversion to the actual display profile happens once, on the GPU, in the window server.
        // Colours drawn in other spaces are still matched as before.
        window.colorSpace = .displayP3
        window.contentMinSize = single ? NSSize(width: 960, height: 600) : NSSize(width: 420, height: 520)
        host.view.presentationsAllowed = presentationAllowed
        window.contentView = host.view; window.delegate = self
        if let name = frameAutosaveName { window.setFrameAutosaveName(name) }
        host.onShow = { [weak self] in self?.show() }
        host.onHide = { [weak self] in self?.window.orderOut(nil) }
        host.onAppearance = { [weak self] _ in self?.window.appearance = self?.host.view.appearance }
        window.appearance = host.view.appearance
    }
    public func show() {
        guard presentationAllowed else { return }
        window.makeKeyAndOrderFront(nil); host.windowVisible = true
        // Composition decides whether an explicit user action should activate the application.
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
