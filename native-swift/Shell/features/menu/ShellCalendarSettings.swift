import AppKit

extension ShellHost {
    public func showCalendarSettings() {
        guard view.modalContent() == nil else { return }
        if calendarPopover?.isShown == true { calendarPopover?.close(); return }
        let popover = NSPopover(), controller = NSViewController()
        controller.view = settingsPanel { [weak popover] in popover?.close() }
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

    /// Where Ajustes opens: the top right corner of the window.
    public var settingsAnchor: (rect: NSRect, view: NSView) {
        return (NSRect(x: view.bounds.width - 56, y: 10, width: 32, height: 32), view)
    }
}
