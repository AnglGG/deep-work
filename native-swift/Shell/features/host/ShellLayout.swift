import AppKit

extension ShellHostView {
    public override func layout() {
        super.layout()
        if singleScreen { layoutSingleScreen(); return }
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
    /// The organizer fills the window; a notice is a dark toast centred 16 px above the bottom edge (Estados).
    func layoutSingleScreen() {
        slots.calendar.view.frame = bounds
        for content in [slots.session, slots.history] { content.view.isHidden = true }
        slots.calendar.view.isHidden = false
        soundOverlay.isHidden = true
        notice.isHidden = notice.stringValue.isEmpty
        toast.isHidden = notice.isHidden
        guard !notice.isHidden else { undoButton.isHidden = true; return }
        let font = NSFont.systemFont(ofSize: 12)
        notice.font = font; notice.textColor = .white; notice.alignment = .left; notice.lineBreakMode = .byTruncatingTail
        let textWidth = min(ceil((notice.stringValue as NSString).size(withAttributes: [.font: font]).width) + 4, bounds.width - 120)
        let actionWidth = undoButton.isHidden ? 0 : ceil((undoButton.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width) + 4
        let width = 28 + textWidth + (undoButton.isHidden ? 0 : 12 + actionWidth), height: CGFloat = 36
        toast.frame = NSRect(x: ((bounds.width - width) / 2).rounded(), y: bounds.height - 16 - height, width: width, height: height)
        notice.frame = NSRect(x: toast.frame.minX + 14, y: toast.frame.minY + 10, width: textWidth, height: 16)
        undoButton.frame = NSRect(x: notice.frame.maxX + 12, y: toast.frame.minY + 6, width: actionWidth, height: 24)
        undoButton.needsDisplay = true
    }
    // One screen covers the whole host: its backdrop is the layer's colour, not a bitmap the size of the window.
    public override var wantsUpdateLayer: Bool { singleScreen }
    public override func updateLayer() { layer?.backgroundColor = NSColor.white.cgColor }
    public override func draw(_ dirtyRect: NSRect) {
        if singleScreen { NSColor.white.setFill(); bounds.fill(); return }
        ShellBackdrop.draw(bounds, dark: dark)
    }
    public override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); needsDisplay = true }
}

/// Estados toast: #18181A, radius 10, shadow 0 8 24 rgba(0,0,0,.18).
final class ShellToast: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0x18 / 255, green: 0x18 / 255, blue: 0x1A / 255, alpha: 1).cgColor
        layer?.cornerRadius = 10
        layer?.shadowColor = NSColor.black.cgColor; layer?.shadowOpacity = 0.18
        layer?.shadowRadius = 12; layer?.shadowOffset = CGSize(width: 0, height: -8)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
}
