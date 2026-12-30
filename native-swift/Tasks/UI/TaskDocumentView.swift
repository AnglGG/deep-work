import AppKit

/// The scrolled list: the section titles and the empty message, as the system's labels, and the rows. It draws nothing itself: a
/// picture as tall as the list would be kept for a few words.
final class TaskDocumentView: NSView {
    var style = TaskStyle()
    /// Each title and its top.
    var sections: [(String, CGFloat)] = []
    var empty: String?, emptyDetail: String?
    /// A title that says something, with its line under it: «No te queda nada».
    var said: (title: String, detail: String, y: CGFloat)?
    private var labels: [NSTextField] = []
    /// The labels where `sections` and the empty message say.
    func layoutTitles() {
        let texts = sections.map { ($0.0, titleRect($0.1), NSFont.systemFont(ofSize: 13, weight: .semibold), NSTextAlignment.left) }
            + (said.map { [($0.title, titleRect($0.y, 22), NSFont.systemFont(ofSize: 17, weight: .semibold), .left), ($0.detail, titleRect($0.y + 24), NSFont.systemFont(ofSize: 13), .left)] } ?? [])
            + [empty, empty == nil ? nil : emptyDetail].compactMap { $0 }.enumerated().map { ($1, emptyRect($0), NSFont.systemFont(ofSize: 13), .center) }
        while labels.count > texts.count { labels.removeLast().removeFromSuperview() }
        while labels.count < texts.count {
            let label = NSTextField(labelWithString: ""); label.lineBreakMode = .byTruncatingTail; label.setAccessibilityElement(false)
            labels.append(label); addSubview(label, positioned: .below, relativeTo: nil)
        }
        for (label, (text, rect, font, alignment)) in zip(labels, texts) {
            if label.stringValue != text { label.stringValue = text }
            if label.font != font { label.font = font }
            label.textColor = text == said?.title ? style.foreground : style.muted; label.alignment = alignment
            // A label's text starts 2 pt inside it.
            label.frame = rect.insetBy(dx: -2, dy: 0)
        }
    }
    override var isFlipped: Bool { true }
    private func titleRect(_ y: CGFloat, _ height: CGFloat = 18) -> NSRect {
        NSRect(x: TaskColumnView.inset + TaskRowView.leading, y: y, width: bounds.width - 2 * TaskColumnView.inset - TaskRowView.leading, height: height)
    }
    private func emptyRect(_ line: Int) -> NSRect { NSRect(x: 16, y: 24 + CGFloat(line) * 22, width: bounds.width - 32, height: 18) }
    override func isAccessibilityElement() -> Bool { false }
    /// Section titles and the empty message are read in place, between the rows.
    override func accessibilityChildren() -> [Any]? {
        func text(_ label: String, _ rect: NSRect, _ role: NSAccessibility.Role = .staticText) -> (CGFloat, Any) {
            let element = NSAccessibilityElement(); element.setAccessibilityRole(role); element.setAccessibilityLabel(label)
            element.setAccessibilityParent(self); element.setAccessibilityFrameInParentSpace(rect)
            return (rect.minY, element)
        }
        var children = sections.filter { !$0.0.hasSuffix(" ▸") && !$0.0.hasSuffix(" ▾") }.map { text($0.0, titleRect($0.1), .init(rawValue: "AXHeading")) }  // «Más adelante» is its button.
        if let said { children += [text(said.title, titleRect(said.y, 22), .init(rawValue: "AXHeading")), text(said.detail, titleRect(said.y + 24))] }
        if let empty { children.append(text(empty, emptyRect(0))); if let emptyDetail { children.append(text(emptyDetail, emptyRect(1))) } }
        children += subviews.filter { view in !view.isHidden && !labels.contains { $0 === view } }.map { ($0.frame.minY, $0 as Any) }
        return children.sorted { $0.0 < $1.0 }.map(\.1)
    }
}

/// A short fade from the column's surface at one end of the scrolled list, in proportion to how much is hidden there
/// (nothing at rest). It takes no clicks and no pointer tracking.
final class TaskScrollEdge: NSView {
    static let height: CGFloat = 24
    private let bottom: Bool
    var color: NSColor = .clear { didSet { if color != oldValue { needsDisplay = true } } }
    var strength: CGFloat = 0 { didSet { if strength != oldValue { isHidden = strength == 0; needsDisplay = true } } }
    override var isFlipped: Bool { true }
    init(bottom: Bool) { self.bottom = bottom; super.init(frame: .zero); isHidden = true }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSGradient(colors: [color.withAlphaComponent(strength), color.withAlphaComponent(0)])?.draw(in: bounds, angle: bottom ? -90 : 90)
    }
}

/// The column's heading: the date in two voices, or the question of a free slot. Only as big as its words.
final class TaskHeading: NSView {
    var paint: () -> Void = {}
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func draw(_ dirtyRect: NSRect) { paint() }
}
