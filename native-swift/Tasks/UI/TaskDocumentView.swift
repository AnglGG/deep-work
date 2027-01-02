import AppKit

/// The scrolled list: the section titles and the empty message, as the system's labels, and the rows. It draws nothing itself: a
/// picture as tall as the list would be kept for a few words.
final class TaskDocumentView: NSView {
    var style = TaskStyle()
    /// A section's title: where it is, and on the board in the big letter and the colour of its column.
    struct Title {
        var text: String, x: CGFloat, y: CGFloat, width: CGFloat, color: NSColor?, size: CGFloat = 13
        /// «Más tarde» folds: its words are its button's.
        var folds = false
        /// What an empty place of the board says.
        var hint = false
        var rect: NSRect { NSRect(x: x, y: y, width: width, height: size > 20 ? 28 : 18) }
    }
    var sections: [Title] = []
    /// The places of the board, to drop a task on. `plan`: what is of the calendar, where it goes inside.
    struct Zone: Equatable { var bucket: TaskBucket, plan: String?, rect: NSRect }
    var zones: [Zone] = []
    /// The one with a task over it.
    var over: Zone? { didSet { if over != oldValue { showOver() } } }
    private let glow = NSView()
    private func showOver() {
        guard let zone = over else { glow.removeFromSuperview(); return }
        glow.wantsLayer = true; glow.layer?.cornerRadius = 16; glow.layer?.cornerCurve = .continuous
        glow.layer?.backgroundColor = Theme.cgColor(style.drop(zone.bucket), for: effectiveAppearance); glow.frame = zone.rect
        if glow.superview == nil { addSubview(glow, positioned: .below, relativeTo: nil) }
    }
    var empty: String?, emptyDetail: String?
    /// A title that says something, with its line under it: «No te queda nada».
    var said: (title: String, detail: String, y: CGFloat)?
    private var labels: [NSTextField] = []
    /// The labels where `sections` and the empty message say.
    func layoutTitles() {
        let texts = sections.map { ($0.text, $0.rect, NSFont.systemFont(ofSize: $0.size, weight: $0.size > 20 ? .bold : $0.hint ? .regular : .semibold), NSTextAlignment.left) }
            + (said.map { [($0.title, titleRect($0.y, 22), NSFont.systemFont(ofSize: 17, weight: .semibold), .left), ($0.detail, titleRect($0.y + 24), NSFont.systemFont(ofSize: 13), .left)] } ?? [])
            + [empty, empty == nil ? nil : emptyDetail].compactMap { $0 }.enumerated().map { ($1, emptyRect($0), NSFont.systemFont(ofSize: 13), .center) }
        while labels.count > texts.count { labels.removeLast().removeFromSuperview() }
        while labels.count < texts.count {
            let label = NSTextField(labelWithString: ""); label.lineBreakMode = .byTruncatingTail; label.setAccessibilityElement(false)
            labels.append(label); addSubview(label, positioned: .below, relativeTo: nil)
        }
        for (index, (label, (text, rect, font, alignment))) in zip(labels, texts).enumerated() {
            if label.stringValue != text { label.stringValue = text }
            if label.font != font { label.font = font }
            label.textColor = index < sections.count ? sections[index].color ?? style.muted : text == said?.title ? style.foreground : style.muted; label.alignment = alignment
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
    /// Down each column of the board, one after another.
    private func order(_ rect: NSRect) -> CGFloat { rect.minY + (zones.isEmpty ? 0 : (rect.minX / max(1, bounds.width / 3)).rounded(.down) * 1_000_000) }
    /// Section titles and the empty message are read in place, between the rows.
    override func accessibilityChildren() -> [Any]? {
        func text(_ label: String, _ rect: NSRect, _ role: NSAccessibility.Role = .staticText) -> (CGFloat, Any) {
            let element = NSAccessibilityElement(); element.setAccessibilityRole(role); element.setAccessibilityLabel(label)
            element.setAccessibilityParent(self); element.setAccessibilityFrameInParentSpace(rect)
            return (order(rect), element)
        }
        var children = sections.filter { !$0.folds }.map { text($0.text, $0.rect, $0.hint ? .staticText : .init(rawValue: "AXHeading")) }
        if let said { children += [text(said.title, titleRect(said.y, 22), .init(rawValue: "AXHeading")), text(said.detail, titleRect(said.y + 24))] }
        if let empty { children.append(text(empty, emptyRect(0))); if let emptyDetail { children.append(text(emptyDetail, emptyRect(1))) } }
        children += subviews.filter { view in !view.isHidden && view !== glow && !labels.contains { $0 === view } }.map { (order($0.frame), $0 as Any) }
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
