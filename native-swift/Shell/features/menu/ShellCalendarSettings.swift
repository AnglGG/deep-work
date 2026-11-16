import AppKit

extension ShellHost {
    public func showCalendarSettings() {
        guard view.modalContent() == nil else { return }
        if calendarPopover?.isShown == true { calendarPopover?.close(); return }
        let popover = NSPopover(), controller = NSViewController()
        controller.view = slots.calendarSettings { [weak self, weak popover] in
            popover?.close(); self?.view.window?.makeFirstResponder(self?.view.more)
        }
        popover.contentViewController = controller
        popover.contentSize = controller.view.frame.size
        popover.behavior = .transient
        calendarPopover = popover
        // Hidden verification hosts exercise the same content without ordering a window.
        if view.presentationsAllowed {
            let anchor = settingsAnchor
            popover.show(relativeTo: anchor.rect, of: anchor.view, preferredEdge: .maxY)
        }
    }

    /// Where Ajustes opens: the content's own settings button, the «⋯» button, or its corner of the window when the single screen hides it
    /// (a popover tied to a hidden view never shows).
    public var settingsAnchor: (rect: NSRect, view: NSView) {
        if let button = settingsButton, !button.isHiddenOrHasHiddenAncestor, button.window != nil { return (button.bounds, button) }
        return view.more.isHidden ? (view.more.frame, view) : (view.more.bounds, view.more)
    }
}
