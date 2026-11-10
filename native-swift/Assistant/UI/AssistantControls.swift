import AppKit

class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Wrapped text drawn in CSS line boxes (`AssistantStyle.paragraph`). Its height follows from the width it is laid
/// out at; VoiceOver reads it as static text.
final class TextBlock: NSView {
    let text: String
    let attributed: NSAttributedString
    init(_ text: String, size: CGFloat, lineHeight: CGFloat, color: NSColor = AssistantStyle.foreground,
         weight: NSFont.Weight = .regular, alignment: NSTextAlignment = .left, width: CGFloat) {
        self.text = AssistantStyle.plain(text)
        attributed = AssistantStyle.paragraph(text, size: size, lineHeight: lineHeight, color: color, weight: weight, alignment: alignment)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 0))
        frame.size.height = height(width: width)
        setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel(self.text)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    func height(width: CGFloat) -> CGFloat {
        ceil(attributed.boundingRect(with: NSSize(width: max(1, width), height: 100_000), options: [.usesLineFragmentOrigin]).height)
    }
    /// Width of the longest line (bubbles hug their text).
    func usedWidth(_ limit: CGFloat) -> CGFloat {
        ceil(attributed.boundingRect(with: NSSize(width: max(1, limit), height: 100_000), options: [.usesLineFragmentOrigin]).width)
    }
    override func draw(_ dirtyRect: NSRect) {
        attributed.draw(with: NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height + 4), options: [.usesLineFragmentOrigin])
    }
}

/// Ángel's message: ink bubble on the right, radius 14 14 4 14, padding 8 × 13. Its text is selectable.
final class Bubble: NSView {
    let text: String
    let body: MessageText
    init(_ text: String, size: CGFloat, lineHeight: CGFloat, maxWidth: CGFloat, onQuote: @escaping (String) -> Void = { _ in }) {
        self.text = text
        let attributed = MessageMarkdown.render(text, .init(size: size, lineHeight: lineHeight, color: AssistantStyle.onPrimary, paragraphGap: 6))
        let limit = maxWidth - 26
        let inner = min(limit, MessageText(attributed, width: limit).usedWidth + 1)
        body = MessageText(attributed, width: inner)
        body.selectedTextAttributes = [.backgroundColor: AssistantStyle.onPrimary.withAlphaComponent(0.3)]
        body.onQuote = onQuote
        super.init(frame: NSRect(x: 0, y: 0, width: inner + 26, height: body.frame.height + 16))
        body.frame.origin = NSPoint(x: 13, y: 8)
        addSubview(body)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Tú: " + text)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        AssistantStyle.primary.setFill()
        Bubble.shape(bounds, radii: (14, 14, 4, 14)).fill()
    }
    /// Rounded rect with per-corner radii (top-left, top-right, bottom-right, bottom-left) in a flipped view.
    static func shape(_ rect: NSRect, radii: (CGFloat, CGFloat, CGFloat, CGFloat)) -> NSBezierPath {
        let path = NSBezierPath()
        let (tl, tr, br, bl) = radii
        path.move(to: NSPoint(x: rect.minX + tl, y: rect.minY))
        path.line(to: NSPoint(x: rect.maxX - tr, y: rect.minY))
        path.appendArc(withCenter: NSPoint(x: rect.maxX - tr, y: rect.minY + tr), radius: tr, startAngle: 270, endAngle: 0)
        path.line(to: NSPoint(x: rect.maxX, y: rect.maxY - br))
        path.appendArc(withCenter: NSPoint(x: rect.maxX - br, y: rect.maxY - br), radius: br, startAngle: 0, endAngle: 90)
        path.line(to: NSPoint(x: rect.minX + bl, y: rect.maxY))
        path.appendArc(withCenter: NSPoint(x: rect.minX + bl, y: rect.maxY - bl), radius: bl, startAngle: 90, endAngle: 180)
        path.line(to: NSPoint(x: rect.minX, y: rect.minY + tl))
        path.appendArc(withCenter: NSPoint(x: rect.minX + tl, y: rect.minY + tl), radius: tl, startAngle: 180, endAngle: 270)
        path.close()
        return path
    }
}

/// The panel's buttons as the mockups draw them. Sizes follow the CSS: text line box plus padding (plus the border).
final class AssistantButton: NSButton {
    enum Kind {
        /// «Guardar 3 marcadas», «Organizar mañana»: ink, 13 semibold, radius 8.
        case primary
        /// «Descartar», «Ahora no»: white with a #E6E6E2 border, 13 regular, radius 8.
        case secondary
        /// «Enviar»: ink, 12 semibold, padding 5 × 10.
        case send
        /// Suggestion / flow entry: white, #E6E6E2 border, 12 #3D3D3A, radius 14, at least 26 high.
        case chip
        /// «ver qué se envía», «Deshacer»: underlined text.
        case link
    }
    var kind: Kind
    var selected = false { didSet { needsDisplay = true } }
    /// A chip's 6 px `--claude` dot before the title (gap 6): the flow that is due now.
    var dot = false { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    /// Vertical padding (the Cierre's «Organizar mañana» uses 7).
    var padY: CGFloat
    var handler: () -> Void
    private(set) var feedback: ControlFeedback!

    init(_ title: String, kind: Kind = .secondary, accessibility: String? = nil, action: @escaping () -> Void = {}) {
        self.kind = kind; handler = action
        switch kind {
        case .primary, .secondary: padY = 8
        case .send: padY = 5
        case .chip: padY = 4
        case .link: padY = 0
        }
        super.init(frame: .zero)
        self.title = title; isBordered = false; focusRingType = .none
        target = self; self.action = #selector(invoke)
        setAccessibilityLabel(accessibility ?? title)
        feedback = ControlFeedback(self, cursor: kind == .link ? .pointingHand : nil, scales: kind != .link)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseDown(with event: NSEvent) { feedback.press(true); super.mouseDown(with: event); feedback.press(false) }

    var titleFont: NSFont {
        switch kind {
        case .primary: return AssistantStyle.font(13, .semibold)
        case .secondary: return AssistantStyle.font(13)
        case .send: return AssistantStyle.font(12, .semibold)
        case .chip: return AssistantStyle.font(12)
        case .link: return AssistantStyle.font(11)
        }
    }
    var padX: CGFloat {
        switch kind { case .primary, .secondary: return 14; case .send: return 10; case .chip: return 11; case .link: return 0 }
    }
    var border: CGFloat { kind == .secondary || kind == .chip ? 1 : 0 }
    var textColor: NSColor {
        switch kind {
        case .primary, .send: return isEnabled ? AssistantStyle.onPrimary : AssistantStyle.muted
        case .secondary: return isEnabled ? AssistantStyle.foreground : AssistantStyle.muted
        case .chip: return isEnabled ? AssistantStyle.chip : AssistantStyle.muted
        case .link: return AssistantStyle.muted
        }
    }
    @objc func invoke() { if isEnabled { handler() } }
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    override var intrinsicContentSize: NSSize {
        let font = titleFont
        let line = ceil(font.ascender - font.descender + font.leading)
        let width = ceil((title as NSString).size(withAttributes: [.font: font]).width)
        let height = max(kind == .chip ? 26 : 0, line + 2 * padY + 2 * border)
        return NSSize(width: width + (dot ? 12 : 0) + 2 * padX + 2 * border, height: kind == .link ? max(24, line) : height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius: CGFloat = kind == .chip ? 14 : 8
        // A link sits over words its container draws (the footer): only the focus ring is its own.
        if kind == .link {
            if window?.firstResponder === self {
                AssistantStyle.link.setStroke()
                let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 4), xRadius: 4, yRadius: 4); ring.lineWidth = 2; ring.stroke()
            }
            return
        }
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: border / 2, dy: border / 2), xRadius: radius - border / 2, yRadius: radius - border / 2)
        switch kind {
        case .primary, .send:
            (isEnabled ? AssistantStyle.primary : AssistantStyle.line).setFill(); shape.fill(); feedback.fill(shape, .primary)
        case .secondary, .chip:
            AssistantStyle.white.setFill(); shape.fill(); feedback.fill(shape)
            (selected ? AssistantStyle.foreground : feedback.blend(AssistantStyle.line, Theme.lineStrong)).setStroke(); shape.lineWidth = selected ? 1.5 : 1; shape.stroke()
        case .link: break
        }
        var attributes: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: textColor]
        if kind == .link { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        let size = (title as NSString).size(withAttributes: attributes)
        let natural = titleFont.ascender - titleFont.descender + titleFont.leading
        let textX = ((bounds.width - size.width + (dot ? 12 : 0)) / 2).rounded()
        if dot {
            Theme.claude.setFill()
            NSBezierPath(ovalIn: NSRect(x: textX - 12, y: (bounds.height - 6) / 2, width: 6, height: 6)).fill()
        }
        (title as NSString).draw(at: NSPoint(x: textX, y: (bounds.height - natural) / 2), withAttributes: attributes)
        if window?.firstResponder === self {
            AssistantStyle.link.setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: -1, dy: -1), xRadius: radius + 1, yRadius: radius + 1)
            ring.lineWidth = 2; ring.stroke()
        }
    }
}

/// A 16 px checkbox (VoiceOver role checkbox) in a 24 × 24 hit area: ink when ticked (`accent-color: #18181A`).
final class AssistantCheck: NSButton {
    static let size: CGFloat = 24
    var handler: (Bool) -> Void = { _ in }
    private(set) var feedback: ControlFeedback!
    init(_ accessibility: String, checked: Bool) {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.size, height: Self.size))
        feedback = ControlFeedback(self)
        setButtonType(.switch); title = ""; isBordered = false; focusRingType = .none
        state = checked ? .on : .off
        target = self; action = #selector(toggled)
        setAccessibilityLabel(accessibility)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func toggled() { handler(state == .on) }
    override func mouseDown(with event: NSEvent) { feedback.press(true); super.mouseDown(with: event); feedback.press(false) }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { isEnabled }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.size, height: Self.size) }
    override func draw(_ dirtyRect: NSRect) {
        let box = NSRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2, width: 16, height: 16)
        let tone = isEnabled ? AssistantStyle.primary : AssistantStyle.muted
        if state == .on {
            let filled = NSBezierPath(roundedRect: box, xRadius: 3.5, yRadius: 3.5)
            tone.setFill(); filled.fill(); feedback.fill(filled, .primary)
            let mark = NSBezierPath()
            mark.move(to: NSPoint(x: box.minX + 4, y: box.midY + 0.5))
            mark.line(to: NSPoint(x: box.minX + 6.8, y: box.maxY - 4.3))
            mark.line(to: NSPoint(x: box.maxX - 3.8, y: box.minY + 4.5))
            mark.lineWidth = 1.8; mark.lineCapStyle = .round; mark.lineJoinStyle = .round
            AssistantStyle.onPrimary.setStroke(); mark.stroke()
        } else {
            let path = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
            AssistantStyle.white.setFill(); path.fill(); feedback.fill(path)
            feedback.blend(AssistantStyle.checkOutline, AssistantStyle.muted).setStroke(); path.lineWidth = 1; path.stroke()
        }
        if window?.firstResponder === self {
            AssistantStyle.link.setStroke()
            let ring = NSBezierPath(roundedRect: box.insetBy(dx: -3, dy: -3), xRadius: 6, yRadius: 6)
            ring.lineWidth = 2; ring.stroke()
        }
    }
}

/// Lays buttons out in rows that wrap at the available width (gap 6), optionally centred per row.
final class WrapRow: FlippedView {
    let items: [NSView]
    let width: CGFloat
    var spacing: CGFloat = 6
    var centered = false
    init(_ items: [NSView], width: CGFloat) {
        self.items = items; self.width = width
        super.init(frame: .zero)
        items.forEach { addSubview($0) }
    }
    required init?(coder: NSCoder) { fatalError() }
    func frames(width: CGFloat) -> [NSRect] {
        var rows: [[NSRect]] = [[]], x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for item in items {
            let size = item.intrinsicContentSize
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0; rows.append([]) }
            rows[rows.count - 1].append(NSRect(x: x, y: y, width: min(size.width, width), height: size.height))
            x += size.width + spacing; rowHeight = max(rowHeight, size.height)
        }
        guard centered else { return rows.flatMap { $0 } }
        return rows.flatMap { row -> [NSRect] in
            let used = (row.last?.maxX ?? 0), shift = ((width - used) / 2).rounded()
            return row.map { $0.offsetBy(dx: shift, dy: 0) }
        }
    }
    var height: CGFloat { frames(width: width).map(\.maxY).max() ?? 0 }
    override func layout() {
        super.layout()
        for (item, frame) in zip(items, frames(width: width)) { item.frame = frame }
    }
}
