import AppKit

extension CalendarScreen {
    /// `note`: a line the composition adds under the connection status (what the calendar receives).
    public func settingsView(note: String? = nil, onDismiss: (() -> Void)? = nil) -> NSView {
        let view = CalendarChooser(screen: self, note: note, onDismiss: onDismiss)
        view.frame.size = NSSize(width: 320, height: 380 + view.noteHeight)
        return view
    }
    public func settingsLink(open: @escaping () -> Void) -> NSView {
        let button = CalendarButton("Calendario…", action: open)
        button.style = style; button.frame.size = NSSize(width: 160, height: 28)
        return button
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
