import AppKit

extension CalendarScreen {
    public func settingsView() -> NSView {
        let view = CalendarChooser(screen: self)
        view.frame.size = NSSize(width: 276, height: 250)
        return view
    }
    public func setDark(_ value: Bool) {
        style.dark = value
        func invalidate(_ view: NSView) {
            view.needsDisplay = true
            for child in view.subviews { invalidate(child) }
        }
        invalidate(self)
        render()
    }
}
