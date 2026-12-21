import AppKit

/// «Mantener despierto» in the open notch: a cup right after the tabs (`ShellNotchEvents.keepAwakeMenu`), outlined when
/// the Mac sleeps as usual and filled while a mode is on (`ShellNotchFeed.keepAwake`). Its press opens the menu the host
/// builds (the modes with a check mark and, under a limit, why), so the notch owns no power state and no timer.
extension ShellNotchView {
    static let keepAwakeLabel = "Mantener despierto"
    var keepAwakeShown: Bool { state.isOpen && state.tabsEnabled && events.keepAwakeMenu != nil }
    /// The slot after the last tab, 6 pt apart so it does not read as a third tab.
    var keepAwakeFrame: NSRect { tabFrame(state.tabs.count).offsetBy(dx: 6, dy: 0) }

    func layoutKeepAwake(open: Bool) {
        guard keepAwakeShown else { keepAwakeButton?.isHidden = true; return }
        let button = keepAwakeButton ?? makeKeepAwakeButton()
        let on = feed.keepAwake
        let symbol = on ? "cup.and.saucer.fill" : "cup.and.saucer"
        if button.image?.accessibilityDescription != symbol {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: symbol)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .medium))
        }
        button.contentTintColor = NSColor.white.withAlphaComponent(on ? 1 : 0.62)
        button.setAccessibilityValue(on ? "activado" : "desactivado")
        button.toolTip = on ? Self.keepAwakeLabel + ": activado" : Self.keepAwakeLabel
        button.frame = keepAwakeFrame; button.isHidden = false
    }

    private func makeKeepAwakeButton() -> NSButton {
        let button = NotchTabButton(image: NSImage(), target: nil, action: nil)
        button.isBordered = false; button.imagePosition = .imageOnly
        button.setAccessibilityLabel(Self.keepAwakeLabel); button.setAccessibilityRole(.popUpButton)
        let handler = NotchHandler { [weak self, weak button] in
            guard let self, let button, let menu = self.events.keepAwakeMenu?() else { return }
            menu.appearance = NSAppearance(named: .darkAqua)
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 6), in: button)
        }
        handlers.append(handler); button.target = handler; button.action = #selector(NotchHandler.clicked)
        keepAwakeButton = button; addSubview(button)
        return button
    }
}
