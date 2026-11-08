import AppKit

extension ShellHostView {
    public override func layout() {
        super.layout()
        let compact = bounds.height <= 580
        let completion = slots.session.needsPulse()
        let header: CGFloat = compact ? 36 : 52, footer: CGFloat = completion ? (compact ? 80 : 88) : (compact ? 48 : 56)
        self.header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: header)
        self.header.needsDisplay = true
        let widths: [CGFloat] = compact ? [51, 61, 70] : [57, 65, 78]
        let navWidth: CGFloat = compact ? 190 : 208
        let left = bounds.width - 72 - navWidth, top: CGFloat = compact ? 2 : 10
        for (index, button) in buttons.enumerated() {
            button.frame = NSRect(x: left + 2 + widths.prefix(index).reduce(0, +) + CGFloat(index * 2),
                y: top + 2, width: widths[index], height: 28)
        }
        selection.move(to: buttons[selected.rawValue].frame, animated: false); selection.dark = dark
        more.frame = NSRect(x: bounds.width - 56, y: top, width: 32, height: 32)
        slots.session.view.frame = bounds // SessionScreen reserves exactly these chrome bands.
        let miniHeight: CGFloat = mini.isHidden ? 0 : 46
        mini.frame = NSRect(x: 32, y: header + 2, width: bounds.width - 64, height: 38)
        for content in [slots.history] {
            content.view.frame = NSRect(x: 0, y: header + miniHeight,
                width: bounds.width, height: max(0, bounds.height - header - footer - miniHeight))
        }
        slots.calendar.view.frame = bounds
        soundOverlay.frame = bounds
        music.frame = NSRect(x: bounds.midX - 56, y: bounds.height - (completion ? (compact ? 67 : 73) : (compact ? 35 : 41)), width: 112, height: 34)
        notice.isHidden = notice.stringValue.isEmpty
        music.isHidden = !notice.isHidden || (selected == .session && sessionOverlayPresented)
        let undoWidth = max(76, ceil((undoButton.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width) + 24)
        notice.frame = NSRect(x: 24, y: music.frame.minY + 8, width: bounds.width - 48 - (undoButton.isHidden ? 0 : undoWidth + 4), height: 18)
        undoButton.frame = NSRect(x: bounds.width - 24 - undoWidth, y: music.frame.minY + 5, width: undoWidth, height: 24)
        for button in buttons + [more, music, mini, undoButton] { button.dark = dark; button.needsDisplay = true }
        notice.textColor = ShellStyle.gray(dark ? 0.667 : 0.38)
        slots.session.view.layoutSubtreeIfNeeded()
    }
    public override func draw(_ dirtyRect: NSRect) {
        ShellBackdrop.draw(bounds, dark: dark)
    }
    public override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); needsDisplay = true }
}
