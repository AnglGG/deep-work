import AppKit

/// Floating, non-activating panel for ⌘K and ⌥Space: it takes the keyboard over any app (also in full
/// screen) without bringing Deep Work forward, and hides when it loses the keyboard.
public final class CapturePanel: NSPanel {
    public let content: CapturePanelView
    /// The system's glass, as Spotlight's.
    let glass = NSGlassEffectView()
    /// Called after the panel hides (esc, a confirmed row or a click elsewhere).
    public var onHide: () -> Void = {}

    public init(content: CapturePanelView) {
        self.content = content
        super.init(contentRect: NSRect(x: 0, y: 0, width: content.frame.width, height: content.preferredHeight),
                   styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: true)
        // The system's window with its bar put away: the corners, the rim and the shadow are one shape. A borderless one drew them
        // square behind the glass.
        titleVisibility = .hidden; titlebarAppearsTransparent = true; isMovable = false
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(kind)?.isHidden = true }
        isFloatingPanel = true; level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = false; becomesKeyOnlyIfNeeded = false; isReleasedWhenClosed = false
        isOpaque = false; backgroundColor = .clear; hasShadow = true
        setAccessibilityLabel("Apuntar o buscar")
        appearance = NSAppearance(named: .darkAqua)
        content.floats = false; content.autoresizingMask = [.width, .height]
        glass.cornerRadius = 0; glass.contentView = content; contentView = glass
        content.onDismiss = { [weak self] in self?.hide() }
        content.onHeightChange = { [weak self] height in self?.resize(to: height) }
    }

    override public var canBecomeKey: Bool { true }
    override public var canBecomeMain: Bool { false }

    /// Shows the panel in the upper third of `screen` and gives the field the keyboard.
    public func present(on screen: NSScreen?) {
        if let area = (screen ?? NSScreen.main)?.visibleFrame {
            setFrameTopLeftPoint(NSPoint(x: area.midX - frame.width / 2, y: area.maxY - area.height / 4))
        }
        // The whole window comes in, shadow included, as the system's panels do; it leaves at once, for the next time.
        animationBehavior = entrance
        makeKeyAndOrderFront(nil)
        content.focusField(); content.goOn()
    }

    /// With «Reducir movimiento» it is simply there.
    var entrance: NSWindow.AnimationBehavior { Motion.reduced ? .none : .alertPanel }

    public func hide() {
        guard isVisible else { return }
        animationBehavior = .none; orderOut(nil); content.leave(); onHide()
    }

    override public func resignKey() { super.resignKey(); hide() }

    func resize(to height: CGFloat) {
        let top = frame.maxY
        setFrame(NSRect(x: frame.minX, y: top - height, width: frame.width, height: height), display: isVisible)
    }
}
