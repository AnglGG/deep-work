import AppKit

extension ShellHostView {
    public override func layout() {
        super.layout()
        let compact = bounds.height <= 580
        let header: CGFloat = compact ? 36 : 52, footer: CGFloat = compact ? 80 : 88
        self.header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: header)
        self.header.needsDisplay = true
        let widths: [CGFloat] = compact ? [51, 61, 70] : [57, 65, 78]
        let navWidth: CGFloat = compact ? 190 : 208
        let left = bounds.width - 72 - navWidth, top: CGFloat = compact ? 2 : 10
        for (index, button) in buttons.enumerated() {
            button.frame = NSRect(x: left + 2 + widths.prefix(index).reduce(0, +) + CGFloat(index * 2),
                y: top + 2, width: widths[index], height: 28)
        }
        more.frame = NSRect(x: bounds.width - 56, y: top, width: 32, height: 32)
        slots.session.view.frame = bounds // SessionScreen reserves exactly these chrome bands.
        let miniHeight: CGFloat = mini.isHidden ? 0 : 46
        mini.frame = NSRect(x: 32, y: header + 2, width: bounds.width - 64, height: 38)
        for content in [slots.history] {
            content.view.frame = NSRect(x: 24, y: header + miniHeight,
                width: bounds.width - 48, height: max(0, bounds.height - header - footer - miniHeight))
        }
        slots.calendar.view.frame = bounds
        soundOverlay.frame = bounds
        music.frame = NSRect(x: bounds.midX - 56, y: bounds.height - (compact ? 67 : 73), width: 112, height: 34)
        notice.isHidden = notice.stringValue.isEmpty
        music.isHidden = !notice.isHidden || (selected == .session && sessionOverlayPresented)
        notice.frame = NSRect(x: 24, y: music.frame.minY + 8, width: bounds.width - 48 - (undoButton.isHidden ? 0 : 80), height: 18)
        undoButton.frame = NSRect(x: bounds.width - 100, y: music.frame.minY + 5, width: 76, height: 24)
        for button in buttons + [more, music, mini, undoButton] { button.dark = dark; button.needsDisplay = true }
        notice.textColor = ShellStyle.gray(dark ? 0.667 : 0.38)
        slots.session.view.layoutSubtreeIfNeeded()
    }
    public override func draw(_ dirtyRect: NSRect) {
        ShellStyle.gray(dark ? 0.067 : 0.98).setFill(); bounds.fill()
    }
    public override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); needsDisplay = true }
}
