import AppKit

extension SessionScreen {
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            center.removeObserver(self, name: name, object: nil)
            if let window { center.addObserver(self, selector: #selector(windowLayoutChanged), name: name, object: window) }
        }
        needsLayout = true
    }
    @objc func windowLayoutChanged() { needsLayout = true }
}

extension NativeDial {
    override func layout() {
        super.layout()
        editor.frame = NSRect(x: bounds.width * 0.23, y: bounds.height * 0.40, width: bounds.width * 0.54, height: 54 * max(1, bounds.width / 300))
        editor.font = .monospacedDigitSystemFont(ofSize: 40 * max(1, bounds.width / 300), weight: .light)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }
}
