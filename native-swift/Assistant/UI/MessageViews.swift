import AppKit

/// Light Markdown for the conversation: paragraphs, `- ` / `* ` / `1. ` lists with a hanging indent, `#` headings,
/// `> ` quotes, `**bold**` and `` `code` ``. What it draws is what a copy gives back, without the marks.
enum MessageMarkdown {
    struct Style {
        var size: CGFloat, lineHeight: CGFloat, color: NSColor, paragraphGap: CGFloat
    }

    static func render(_ text: String, _ style: Style) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let lines = text.components(separatedBy: "\n")
        var previousBlank = false
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { previousBlank = true; continue }
            if result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            let start = result.length
            var body = line, prefix = "", indent: CGFloat = 0, weight: NSFont.Weight = .regular, color = style.color, quote = false
            if let match = line.range(of: #"^[-*•]\s+"#, options: .regularExpression) {
                prefix = "•\t"; body = String(line[match.upperBound...]); indent = 14
            } else if let match = line.range(of: #"^\d{1,2}[.)]\s+"#, options: .regularExpression) {
                prefix = line[..<match.upperBound].trimmingCharacters(in: .whitespaces) + "\t"
                body = String(line[match.upperBound...]); indent = 20
            } else if let match = line.range(of: #"^#{1,4}\s+"#, options: .regularExpression) {
                body = String(line[match.upperBound...]); weight = .semibold
            } else if line.hasPrefix(">") {
                body = String(line.dropFirst()).trimmingCharacters(in: .whitespaces); quote = true
                color = color.withAlphaComponent(0.72); indent = 12
            }
            result.append(inline(prefix + body, style, weight: weight, color: color))
            let paragraph = NSMutableParagraphStyle()
            paragraph.minimumLineHeight = style.lineHeight; paragraph.maximumLineHeight = style.lineHeight
            paragraph.lineBreakMode = .byWordWrapping
            paragraph.headIndent = indent
            paragraph.firstLineHeadIndent = prefix.isEmpty ? indent : 0
            if !prefix.isEmpty { paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent)]; paragraph.defaultTabInterval = indent }
            paragraph.paragraphSpacingBefore = start == 0 ? 0 : (previousBlank || weight == .semibold ? style.paragraphGap : listGap(prefix, style))
            let range = NSRange(location: start, length: result.length - start)
            result.addAttribute(.paragraphStyle, value: paragraph, range: range)
            if quote { result.addAttribute(.messageQuote, value: true, range: range) }
            previousBlank = false
        }
        return result
    }

    /// Consecutive lines without a blank between them: list items stay close, plain lines read as paragraphs.
    private static func listGap(_ prefix: String, _ style: Style) -> CGFloat { prefix.isEmpty ? style.paragraphGap : 4 }

    private static func inline(_ text: String, _ style: Style, weight: NSFont.Weight, color: NSColor) -> NSAttributedString {
        let font = AssistantStyle.font(style.size, weight)
        let natural = font.ascender - font.descender
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .baselineOffset: (style.lineHeight - natural) / 2]
        let result = NSMutableAttributedString()
        for (index, part) in text.components(separatedBy: "**").enumerated() {
            for (codeIndex, piece) in part.components(separatedBy: "`").enumerated() {
                var run = base
                if index % 2 == 1 { run[.font] = AssistantStyle.font(style.size, .semibold) }
                if codeIndex % 2 == 1 {
                    let mono = NSFont.monospacedSystemFont(ofSize: style.size - 1, weight: .regular)
                    run[.font] = mono; run[.backgroundColor] = AssistantStyle.soft
                }
                result.append(NSAttributedString(string: piece, attributes: run))
            }
        }
        return result
    }
}

extension NSAttributedString.Key {
    /// A `> ` line: drawn with a bar on its left.
    static let messageQuote = NSAttributedString.Key("deepwork.messageQuote")
}

/// A message's text: selectable like any text on the Mac (drag, double click, ⌘A, ⌘C), with «Copiar» and «Citar»
/// in its contextual menu. Never editable.
final class MessageText: NSTextView {
    /// The selection chosen with «Citar» (menu or the floating button the composer shows).
    var onQuote: (String) -> Void = { _ in }
    /// The selection changed: its rect in this view, or nil when nothing is selected.
    var onSelection: (MessageText, NSRect?) -> Void = { _, _ in }

    init(_ attributed: NSAttributedString, width: CGFloat) {
        let storage = NSTextStorage(attributedString: attributed)
        let manager = NSLayoutManager(); storage.addLayoutManager(manager)
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0; container.widthTracksTextView = false
        manager.addTextContainer(container)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 10), textContainer: container)
        isEditable = false; isSelectable = true; drawsBackground = false; isRichText = true
        textContainerInset = .zero; isVerticallyResizable = false; isHorizontallyResizable = false
        selectedTextAttributes = [.backgroundColor: AssistantStyle.link.withAlphaComponent(0.28)]
        manager.ensureLayout(for: container)
        frame.size.height = ceil(manager.usedRect(for: container).height)
        setAccessibilityLabel(attributed.string)
    }
    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) { super.init(frame: frameRect, textContainer: container) }
    required init?(coder: NSCoder) { fatalError() }
    // A wheel over the text scrolls the conversation, not this view.
    override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }

    /// Width of the longest laid-out line (bubbles hug their text).
    var usedWidth: CGFloat {
        guard let manager = layoutManager, let container = textContainer else { return frame.width }
        return ceil(manager.usedRect(for: container).width)
    }

    var selectedText: String {
        let range = selectedRange()
        guard range.length > 0 else { return "" }
        return (string as NSString).substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The selection's bounding rect, in this view.
    var selectionRect: NSRect? {
        let range = selectedRange()
        guard range.length > 0, let manager = layoutManager, let container = textContainer else { return nil }
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        return manager.boundingRect(forGlyphRange: glyphs, in: container)
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        if !stillSelecting { onSelection(self, selectionRect) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        let quote = NSMenuItem(title: "Citar", action: #selector(quoteSelection), keyEquivalent: "")
        quote.target = self; quote.isEnabled = !selectedText.isEmpty
        let copy = NSMenuItem(title: "Copiar", action: #selector(copy(_:)), keyEquivalent: "")
        copy.target = self
        let all = NSMenuItem(title: "Seleccionar todo", action: #selector(selectAll(_:)), keyEquivalent: "")
        all.target = self
        [quote, copy, .separator(), all].forEach(menu.addItem)
        return menu
    }
    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(quoteSelection) || item.action == #selector(copy(_:)) { return selectedRange().length > 0 }
        return super.validateMenuItem(item)
    }
    @objc func quoteSelection() { let text = selectedText; if !text.isEmpty { onQuote(text) } }

    override func draw(_ dirtyRect: NSRect) {
        // A bar on the left of each `> ` line.
        if let storage = textStorage, let manager = layoutManager, let container = textContainer {
            storage.enumerateAttribute(.messageQuote, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                guard value != nil else { return }
                let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                let rect = manager.boundingRect(forGlyphRange: glyphs, in: container)
                AssistantStyle.line.setFill()
                NSBezierPath(roundedRect: NSRect(x: 0, y: rect.minY + 2, width: 3, height: rect.height - 4), xRadius: 1.5, yRadius: 1.5).fill()
            }
        }
        super.draw(dirtyRect)
    }
}

/// A small text action under a message («Copiar», «Citar»): muted, a soft fill on hover, never a border.
final class MessageAction: NSButton {
    static let height: CGFloat = 22
    var handler: () -> Void
    private var hovering = false { didSet { needsDisplay = true } }
    init(_ title: String, accessibility: String, action: @escaping () -> Void = {}) {
        handler = action
        super.init(frame: .zero)
        self.title = title; isBordered = false; focusRingType = .none
        target = self; self.action = #selector(invoke)
        setAccessibilityLabel(accessibility)
        frame.size = intrinsicContentSize
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { if isEnabled { handler() } }
    private var titleFont: NSFont { AssistantStyle.font(11.5, .medium) }
    override var intrinsicContentSize: NSSize {
        NSSize(width: ceil((title as NSString).size(withAttributes: [.font: titleFont]).width) + 14, height: Self.height)
    }
    /// A new title («Copiado») keeps the button hugging it.
    func retitle(_ value: String) { title = value; frame.size.width = intrinsicContentSize.width; needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6)
        if hovering || isHighlighted { AssistantStyle.soft.setFill(); shape.fill() }
        let attributes: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: hovering ? AssistantStyle.foreground : AssistantStyle.muted]
        let size = (title as NSString).size(withAttributes: attributes)
        (title as NSString).draw(at: NSPoint(x: ((bounds.width - size.width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded()),
                                 withAttributes: attributes)
        if window?.firstResponder === self {
            AssistantStyle.link.setStroke(); shape.lineWidth = 2; shape.stroke()
        }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
}

/// Claude's reply: its selectable text and, under it, «Copiar» and «Citar» (on hover; always on the last reply).
final class ReplyView: FlippedView {
    let text: String
    let body: MessageText
    let copyButton: MessageAction
    let quoteButton: MessageAction
    private let actions = FlippedView()
    var pinned = false { didSet { updateActions() } }
    /// The whole reply when part of it is shown elsewhere (under a list): what «Copiar» and «Citar» take.
    var whole: String?
    private var hovering = false { didSet { updateActions() } }

    init(_ text: String, style: MessageMarkdown.Style, width: CGFloat, onQuote: @escaping (String) -> Void) {
        self.text = text
        body = MessageText(MessageMarkdown.render(text, style), width: width)
        copyButton = MessageAction("Copiar", accessibility: "Copiar la respuesta")
        quoteButton = MessageAction("Citar", accessibility: "Citar la respuesta")
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: body.frame.height + 4 + MessageAction.height))
        body.onQuote = onQuote
        addSubview(body)
        // The buttons' 7 px padding hangs left of the text column, so their words line up with it.
        copyButton.frame.origin = NSPoint(x: 0, y: 0)
        quoteButton.frame.origin = NSPoint(x: copyButton.frame.maxX + 2, y: 0)
        actions.frame = NSRect(x: -7, y: body.frame.maxY + 4, width: 160, height: MessageAction.height)
        [copyButton, quoteButton].forEach(actions.addSubview)
        addSubview(actions)
        copyButton.handler = { [weak self] in
            guard let self else { return }
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(whole ?? body.string, forType: .string)
            copyButton.retitle("Copiado"); placeActions()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
                guard let self else { return }
                copyButton.retitle("Copiar"); placeActions()
            }
        }
        quoteButton.handler = { [weak self] in
            guard let self else { return }
            let selection = body.selectedText
            onQuote(selection.isEmpty ? whole ?? body.string : selection)
        }
        updateActions()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Actions after «Citar» (the last reply's «Regenerar»).
    private(set) var extraActions: [MessageAction] = []

    @discardableResult
    func addAction(_ title: String, accessibility: String, _ handler: @escaping () -> Void) -> MessageAction {
        let button = MessageAction(title, accessibility: accessibility, action: handler)
        actions.addSubview(button); extraActions.append(button)
        placeActions(); updateActions()
        return button
    }

    private func placeActions() {
        var x: CGFloat = 0
        for button in [copyButton, quoteButton] + extraActions { button.frame.origin = NSPoint(x: x, y: 0); x = button.frame.maxX + 2 }
        actions.frame.size.width = max(160, x)
    }

    private func updateActions() {
        let shown = pinned || hovering
        actions.alphaValue = shown ? 1 : 0
        // Hidden actions stay out of Tab and VoiceOver.
        ([copyButton, quoteButton] + extraActions).forEach { $0.isHidden = !shown }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
}

/// A quote Ángel is about to send, over the field: a bar, the text on up to two lines and «×» to drop it.
final class QuoteStrip: FlippedView {
    static let height: CGFloat = 44
    let quote: String
    /// «En cola»: a message waiting for Claude to finish, instead of a quote.
    let label: String?
    let remove: MessageAction
    init(_ quote: String, width: CGFloat, tag: String? = nil, onRemove: @escaping () -> Void) {
        self.quote = quote; self.label = tag
        remove = MessageAction("×", accessibility: tag == nil ? "Quitar la cita" : "Quitar el mensaje en cola", action: onRemove)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: Self.height))
        remove.frame = NSRect(x: width - 30, y: (Self.height - MessageAction.height) / 2, width: 24, height: MessageAction.height)
        addSubview(remove)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel((label ?? "Cita") + ": " + quote)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        AssistantStyle.soft.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
        AssistantStyle.muted.setFill()
        NSBezierPath(roundedRect: NSRect(x: 10, y: 9, width: 3, height: bounds.height - 18), xRadius: 1.5, yRadius: 1.5).fill()
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [.font: AssistantStyle.font(12), .foregroundColor: AssistantStyle.muted, .paragraphStyle: style]
        let flat = NSMutableAttributedString()
        if let label { flat.append(NSAttributedString(string: label + " · ", attributes: attributes.merging([.font: AssistantStyle.font(12, .semibold), .foregroundColor: AssistantStyle.foreground]) { $1 })) }
        flat.append(NSAttributedString(string: quote.replacingOccurrences(of: "\n", with: " "), attributes: attributes))
        flat.draw(with: NSRect(x: 21, y: 6, width: bounds.width - 21 - 36, height: bounds.height - 12),
                                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

/// A message as sent: what Ángel quoted (`> ` lines first) and what he typed.
enum MessageQuote {
    static func compose(quotes: [String], text: String) -> String {
        let quoted = quotes.map { $0.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n") }
        return (quoted + (text.isEmpty ? [] : [text])).joined(separator: "\n\n")
    }

    /// Splits a sent message back into its quotes and its text (for the bubble).
    static func split(_ message: String) -> (quotes: [String], text: String) {
        var quotes: [String] = [], current: [String] = [], rest: [String] = []
        var inQuotes = true
        for line in message.components(separatedBy: "\n") {
            if inQuotes, line.hasPrefix(">") {
                current.append(String(line.dropFirst()).trimmingCharacters(in: .whitespaces)); continue
            }
            if inQuotes, line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !current.isEmpty { quotes.append(current.joined(separator: "\n")); current = [] }
                continue
            }
            if !current.isEmpty { quotes.append(current.joined(separator: "\n")); current = [] }
            inQuotes = false; rest.append(line)
        }
        if !current.isEmpty { quotes.append(current.joined(separator: "\n")) }
        return (quotes, rest.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Ángel's last message with «Editar» under it, shown on hover like the reply actions.
final class EditableBubble: FlippedView {
    let edit: MessageAction
    private var hovering = false { didSet { update() } }

    init(_ content: NSView, width: CGFloat, onEdit: @escaping () -> Void) {
        edit = MessageAction("Editar", accessibility: "Editar tu último mensaje", action: onEdit)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: content.frame.maxY + 4 + MessageAction.height))
        addSubview(content)
        // The button's 7 px padding hangs right of the bubble, so its word lines up with the bubble's edge.
        edit.frame.origin = NSPoint(x: width - edit.frame.width + 7, y: content.frame.maxY + 4)
        addSubview(edit)
        update()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func update() { edit.alphaValue = hovering ? 1 : 0; edit.isHidden = !hovering }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    /// Tests and VoiceOver users reach it without hovering.
    func reveal() { hovering = true }
}

/// A real phase of the turn («Leyendo tus tareas y tu calendario», then «Claude está pensando») with three dots that
/// pulse in turn; still dots under Reduce Motion.
final class ThinkingLine: FlippedView {
    static let text = "Claude está pensando"
    /// Before the model starts reasoning: the CLI is starting and reading the context.
    static let reading = "Leyendo tus tareas y tu calendario"
    let dots: [CALayer]
    private(set) var label: NSTextField!
    /// When the turn started: past 3 s the line counts the seconds («· 7 s»), as T3 Code does, so a long reasoning
    /// reads as progress. Nil for lines that are not a wait.
    var since: Date? { didSet { tick() } }
    private var phase = ThinkingLine.text, timer: Timer?

    init(width: CGFloat, text value: String = ThinkingLine.text) {
        let font = AssistantStyle.font(12)
        let label = NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: AssistantStyle.muted])
        dots = (0..<3).map { _ in CALayer() }
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 18))
        wantsLayer = true
        let text = NSTextField(labelWithAttributedString: label)
        // One line: an attributed label wraps by default, and «calendario» fell onto a hidden second line.
        text.usesSingleLineMode = true; text.cell?.wraps = false; text.lineBreakMode = .byTruncatingTail
        text.maximumNumberOfLines = 1
        addSubview(text)
        self.label = text
        for dot in dots {
            dot.cornerRadius = 1.75
            dot.backgroundColor = AssistantStyle.muted.cgColor
            layer?.addSublayer(dot)
        }
        setAccessibilityElement(true); setAccessibilityRole(.staticText)
        phase = value
        place(value)
    }

    /// The next phase in place: same view, so the pulsing dots keep their rhythm.
    func retitle(_ value: String) {
        phase = value
        tick()
    }

    /// Redraws the phase with the elapsed seconds once they pass 3.
    func tick(now: Date = Date()) {
        let seconds = since.map { Int(now.timeIntervalSince($0)) } ?? 0
        let value = seconds >= 3 ? phase + " · \(seconds) s" : phase
        guard label.stringValue != value else { return }
        label.attributedStringValue = NSAttributedString(string: value, attributes: [.font: AssistantStyle.font(12), .foregroundColor: AssistantStyle.muted])
        place(phase)
    }

    private func place(_ value: String) {
        // The cell's own single-line size: the string's width alone (or the label's intrinsic size) left out its padding, and AppKit cut
        // «Claude está pensando» to «Claude está» with the dots far to the right.
        let fitting = label.cell!.cellSize
        label.frame = NSRect(x: 0, y: ((18 - ceil(fitting.height)) / 2).rounded(), width: min(ceil(fitting.width), bounds.width - 24),
                             height: ceil(fitting.height))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (index, dot) in dots.enumerated() {
            dot.frame = NSRect(x: label.frame.maxX + 3 + CGFloat(index) * 6, y: 8, width: 3.5, height: 3.5)
        }
        CATransaction.commit()
        setAccessibilityLabel(value + "…")
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate(); timer = nil
        if window != nil, since != nil {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            RunLoop.main.add(timer, forMode: .common); self.timer = timer
        }
        guard window != nil, !Motion.reduced else { return }
        for (index, dot) in dots.enumerated() {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 0.25; pulse.toValue = 1
            pulse.duration = 0.5; pulse.autoreverses = true; pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            pulse.beginTime = CACurrentMediaTime() + Double(index) * 0.16
            dot.add(pulse, forKey: "thinking")
        }
    }
}
