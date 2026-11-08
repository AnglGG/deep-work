import AppKit

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Wrapping text whose width is fixed when it is built, so a stack can size it in one pass. `fill` pins it to that
/// width (stacked paragraphs); otherwise it hugs its text (titles, counts, bubbles).
func label(_ text: String, width: CGFloat, size: CGFloat = 12, weight: NSFont.Weight = .regular,
           color: NSColor = AssistantStyle.foreground, font: NSFont? = nil, fill: Bool = true) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: text)
    field.font = font ?? AssistantStyle.font(size, weight)
    field.textColor = color
    field.isSelectable = true
    field.preferredMaxLayoutWidth = max(1, width)
    field.setContentCompressionResistancePriority(.required, for: .vertical)
    field.setContentHuggingPriority(.defaultLow, for: .horizontal)
    field.setAccessibilityLabel(text)
    if fill {
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: max(1, width)).isActive = true
    }
    return field
}

func stack(_ views: [NSView], vertical: Bool = true, spacing: CGFloat = 6, alignment: NSLayoutConstraint.Attribute? = nil)
    -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = vertical ? .vertical : .horizontal
    stack.spacing = spacing
    stack.alignment = alignment ?? (vertical ? .leading : .firstBaseline)
    stack.detachesHiddenViews = true
    return stack
}

/// Monochrome pill button (filled for the main action), at least 28 px high.
final class AssistantButton: NSButton {
    enum Kind { case primary, secondary, plain, chip }
    var kind: Kind
    var selected = false { didSet { needsDisplay = true } }
    var handler: () -> Void

    init(_ title: String, kind: Kind = .secondary, accessibility: String? = nil, action: @escaping () -> Void = {}) {
        self.kind = kind; handler = action
        super.init(frame: .zero)
        self.title = title; isBordered = false; focusRingType = .none
        target = self; self.action = #selector(invoke)
        setAccessibilityLabel(accessibility ?? title)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(greaterThanOrEqualToConstant: AssistantStyle.control).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc func invoke() { if isEnabled { handler() } }
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    override var intrinsicContentSize: NSSize {
        let width = (title as NSString).size(withAttributes: [.font: AssistantStyle.font(12, .medium)]).width
        return NSSize(width: ceil(width) + (kind == .plain ? 12 : 24), height: AssistantStyle.control)
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2,
                                 yRadius: bounds.height / 2)
        var text = isEnabled ? AssistantStyle.foreground : AssistantStyle.muted
        switch kind {
        case .primary:
            (isEnabled ? AssistantStyle.foreground : AssistantStyle.soft).setFill(); shape.fill()
            text = isEnabled ? AssistantStyle.background : AssistantStyle.muted
        case .secondary: AssistantStyle.soft.setFill(); shape.fill()
        case .chip:
            // The active flow carries the single accent border; the others stay flat.
            (selected ? AssistantStyle.foreground : AssistantStyle.line).setStroke()
            shape.lineWidth = selected ? 1.5 : 1; shape.stroke()
        case .plain: break
        }
        if isHighlighted && isEnabled { AssistantStyle.foreground.withAlphaComponent(0.1).setFill(); shape.fill() }
        let attributes: [NSAttributedString.Key: Any] = [.font: AssistantStyle.font(12, .medium), .foregroundColor: text]
        let size = (title as NSString).size(withAttributes: attributes)
        (title as NSString).draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
                                 withAttributes: attributes)
        if window?.firstResponder === self {
            AssistantStyle.foreground.setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: bounds.height / 2 - 2,
                                    yRadius: bounds.height / 2 - 2)
            ring.lineWidth = 2; ring.stroke()
        }
    }
}

/// A 28 × 28 checkbox (VoiceOver role checkbox) drawn in the monochrome style.
final class AssistantCheck: NSButton {
    var handler: (Bool) -> Void = { _ in }
    init(_ accessibility: String, checked: Bool) {
        super.init(frame: NSRect(x: 0, y: 0, width: AssistantStyle.control, height: AssistantStyle.control))
        setButtonType(.switch); title = ""; isBordered = false; focusRingType = .none
        state = checked ? .on : .off
        target = self; action = #selector(toggled)
        setAccessibilityLabel(accessibility)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: AssistantStyle.control).isActive = true
        heightAnchor.constraint(equalToConstant: AssistantStyle.control).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func toggled() { handler(state == .on) }
    override var acceptsFirstResponder: Bool { isEnabled }
    override var intrinsicContentSize: NSSize { NSSize(width: AssistantStyle.control, height: AssistantStyle.control) }
    override func draw(_ dirtyRect: NSRect) {
        let box = NSRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2, width: 16, height: 16)
        let path = NSBezierPath(roundedRect: box.insetBy(dx: 0.75, dy: 0.75), xRadius: 4, yRadius: 4)
        let tone = isEnabled ? AssistantStyle.foreground : AssistantStyle.muted
        if state == .on {
            tone.setFill(); path.fill()
            let mark = NSBezierPath()
            mark.move(to: NSPoint(x: box.minX + 4, y: box.midY))
            mark.line(to: NSPoint(x: box.minX + 7, y: isFlipped ? box.maxY - 4.5 : box.minY + 4.5))
            mark.line(to: NSPoint(x: box.maxX - 3.5, y: isFlipped ? box.minY + 4.5 : box.maxY - 4.5))
            mark.lineWidth = 1.8; mark.lineCapStyle = .round; mark.lineJoinStyle = .round
            AssistantStyle.background.setStroke(); mark.stroke()
        } else {
            tone.setStroke(); path.lineWidth = 1.5; path.stroke()
        }
        if window?.firstResponder === self {
            AssistantStyle.foreground.setStroke()
            let ring = NSBezierPath(roundedRect: box.insetBy(dx: -3, dy: -3), xRadius: 6, yRadius: 6)
            ring.lineWidth = 1.5; ring.stroke()
        }
    }
}

/// Origin colour dot; the origin is always also named in text next to it.
final class Dot: NSView {
    let color: NSColor
    init(_ color: NSColor) {
        self.color = color
        super.init(frame: NSRect(x: 0, y: 0, width: 8, height: 8))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 8).isActive = true
        heightAnchor.constraint(equalToConstant: 8).isActive = true
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: 8, height: 8) }
    override var firstBaselineOffsetFromTop: CGFloat { 7 }
    override func draw(_ dirtyRect: NSRect) { color.setFill(); NSBezierPath(ovalIn: bounds).fill() }
}

/// Container with an optional background and an optional dashed outline (AI proposal = dashed border).
final class Card: NSView {
    var dashed: Bool, fill: NSColor?
    let content: NSView
    init(_ content: NSView, dashed: Bool = false, fill: NSColor? = nil, inset: CGFloat = 10) {
        self.dashed = dashed; self.fill = fill; self.content = content
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            content.topAnchor.constraint(equalTo: topAnchor, constant: inset - 2),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -inset + 2),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        if let fill { fill.setFill(); path.fill() }
        if dashed {
            path.lineWidth = 1; path.setLineDash([4, 3], count: 2, phase: 0)
            AssistantStyle.proposal.setStroke(); path.stroke()
        }
    }
}

/// Lays buttons out in rows that wrap at the available width.
final class WrapRow: NSView {
    let items: [NSView]
    let width: CGFloat
    var spacing: CGFloat = 6
    init(_ items: [NSView], width: CGFloat) {
        self.items = items; self.width = width
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        items.forEach { $0.translatesAutoresizingMaskIntoConstraints = true; addSubview($0) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    func frames(width: CGFloat) -> [NSRect] {
        var x: CGFloat = 0, y: CGFloat = 0, result: [NSRect] = []
        for item in items {
            let size = item.intrinsicContentSize
            if x > 0 && x + size.width > width { x = 0; y += size.height + spacing }
            result.append(NSRect(x: x, y: y, width: min(size.width, width), height: size.height))
            x += size.width + spacing
        }
        return result
    }
    override var intrinsicContentSize: NSSize {
        NSSize(width: width, height: frames(width: width).map(\.maxY).max() ?? 0)
    }
    override func layout() {
        super.layout()
        for (item, frame) in zip(items, frames(width: width)) { item.frame = frame }
    }
}
