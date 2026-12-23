import AppKit

extension ShellHostView {
    /// The organizer fills the window; a notice floats at the bottom left, over the list, on the system's glass.
    public override func layout() {
        super.layout()
        content.frame = bounds
        notice.isHidden = notice.stringValue.isEmpty
        toast.isHidden = notice.isHidden
        guard !notice.isHidden else { undoButton.isHidden = true; noticeTop = 0; return }
        notice.font = .systemFont(ofSize: NSFont.systemFontSize(for: .large), weight: .medium); notice.lineBreakMode = .byTruncatingTail
        let action = undoButton.isHidden ? 0 : ceil(undoButton.intrinsicContentSize.width), height: CGFloat = 44
        // What the cell needs to draw the text whole: its intrinsic size leaves out the cell's own margins, and it was always cut.
        let text = min(ceil(notice.fittingSize.width), bounds.width - 240), line = ceil(notice.intrinsicContentSize.height)
        let width = 20 + text + (undoButton.isHidden ? 20 : 14 + action + 8)
        toast.frame = NSRect(x: 36, y: bounds.height - 84 - height, width: width, height: height)
        notice.frame = NSRect(x: 20, y: (height - line) / 2, width: text, height: line)
        undoButton.frame = NSRect(x: width - 8 - action, y: (height - 28) / 2, width: action, height: 28)
        noticeTop = bounds.height - toast.frame.minY
    }
    // One screen covers the whole host: its backdrop is the layer's colour, not a bitmap the size of the window.
    public override var wantsUpdateLayer: Bool { true }
    public override func updateLayer() { layer?.backgroundColor = NSColor.black.cgColor }
    public override func draw(_ dirtyRect: NSRect) { NSColor.black.setFill(); bounds.fill() }
    public override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); needsDisplay = true }
}

/// The notice's ground: the system's glass, with its text and its one action inside.
final class ShellToast: NSGlassEffectView {
    init(_ parts: [NSView]) {
        super.init(frame: .zero)
        cornerRadius = 22
        let content = NSView(); parts.forEach(content.addSubview); contentView = content
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
}
