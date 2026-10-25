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
            popover.show(relativeTo: view.more.bounds, of: view.more, preferredEdge: .maxY)
        }
    }
}
