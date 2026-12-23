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
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true; level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = false; becomesKeyOnlyIfNeeded = false; isReleasedWhenClosed = false
        isOpaque = false; backgroundColor = .clear; hasShadow = true
        setAccessibilityLabel("Apuntar o buscar")
        appearance = NSAppearance(named: .darkAqua)
        content.floats = false; content.autoresizingMask = [.width, .height]
        glass.cornerRadius = EditorTokens.cardRadius; glass.contentView = content; contentView = glass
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
        makeKeyAndOrderFront(nil)
        // Opens like the editors' card: grows from 0.96 with the «suave» spring (only a fade with Reduce Motion).
        Motion.openEditor(glass, anchor: CGPoint(x: 0.5, y: 1))
        content.focusField()
    }

    public func hide() {
        guard isVisible else { return }
        orderOut(nil); content.reset(); onHide()
    }

    override public func resignKey() { super.resignKey(); hide() }

    func resize(to height: CGFloat) {
        let top = frame.maxY
        setFrame(NSRect(x: frame.minX, y: top - height, width: frame.width, height: height), display: isVisible)
    }
}
