import AppKit

public enum AIComposerPhase: Equatable {
    case idle
    /// Sent; waiting for the first word.
    case loading
    case streaming
    /// The AI cannot run (CLI or token missing, expired…): input disabled, with the reason.
    case unavailable(String)
    /// The last turn failed (time-out, error); it can be retried.
    case failed(String)
}

/// Where the conversation sits: the 420 px aside of Planificar / Replanificar / Bandeja, or the Cierre's centred
/// 640 px column.
public enum AIComposerLayout: Equatable { case aside, centered }

/// The AI panel in the main window (Planificar.dc.html, Cierre.dc.html, AIComposer.dc.html): a short time line,
/// Ángel's messages as dark bubbles on the right, the AI's as plain text, the proposal list where the reply put it,
/// suggestion chips, the message field with «Enviar» and the «Claude Code de tu Mac · … · ver qué se envía» footer,
/// which unfolds exactly what the next turn sends. Sending is a callback; the composition runs the isolated CLI and
/// feeds `receive(token:)`, then `finish(_:)` or `fail(_:)`.
public final class AIComposer: NSView, NSTextFieldDelegate {
    public var onSend: (AssistantFlow, AssistantContext, [AssistantMessage]) -> Void = { _, _, _ in }
    public var onCancel: () -> Void = {}
    /// «Ocultar IA» lives in the window's toolbar; the panel calls this for «Ahora no».
    public var onHide: () -> Void = {}
    /// An entry was chosen; the composition gathers that flow's context and calls `begin(flow:context:places:)`.
    public var onChooseFlow: (AssistantFlow) -> Void = { _ in }

    public let proposals = ProposalList(frame: .zero)
    public private(set) var flow: AssistantFlow?
    public private(set) var context: AssistantContext?
    public private(set) var messages: [AssistantMessage] = []
    public private(set) var phase: AIComposerPhase = .idle
    /// Text streamed so far for the reply in progress.
    public private(set) var draft = ""
    public var disclosureExpanded = false { didSet { rebuildAll() } }
    public var layoutStyle: AIComposerLayout = .aside { didSet { if layoutStyle != oldValue { rebuildAll() } } }
    /// First line of the conversation («Sábado, 20:35»; in the Cierre «20:30 · Deep Work te avisa …»).
    public var stamp: String? { didSet { rebuildAll() } }
    /// Questions offered as chips above the field (the Cierre's history questions); a chip sends its text.
    public var suggestions: [String] = [] { didSet { rebuildAll() } }
    /// The field's hint; each flow has its own default.
    public var placeholder: String? { didSet { applyPlaceholder() } }
    /// Under a list of calendar changes.
    public var calendarHint = "También puedes mover o borrar cualquier propuesta directamente en el calendario."

    private var places: ProposalPlaces?
    private var notice: String?
    /// Number of messages before the proposal list (the list follows the reply that carried it).
    private(set) var proposalAnchor: Int?
    /// The part of that reply written after the list.
    private var trailing = ""
    private var followUpDismissed = false
    let field = NSTextField(string: "")
    private(set) var buttons: [String: AssistantButton] = [:]
    let scroll = NSScrollView()
    private let document = FlippedView()
    private let inputBox = InputBox()
    private let footer = FooterLine()
    private var chips: WrapRow?
    private var disclosure: NSView?
    private var draftBlock: TextBlock?
    private var statusBlock: TextBlock?
    private var builtWidth: CGFloat = -1

    public override init(frame: NSRect) {
        super.init(frame: frame)
        field.font = AssistantStyle.font(13); field.textColor = AssistantStyle.foreground
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.delegate = self; field.target = self; field.action = #selector(submit)
        field.cell?.isScrollable = true; field.cell?.wraps = false
        field.setAccessibilityLabel("Mensaje para la IA")
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.documentView = document
        inputBox.addSubview(field)
        footer.onLink = { [weak self] in self?.disclosureExpanded.toggle() }
        [scroll, inputBox, footer].forEach(addSubview)
        setAccessibilityRole(.group); setAccessibilityLabel("Conversación con la IA")
        proposals.onDiscard = {}
        proposals.onHeightChange = { [weak self] in
            guard let self, !self.laying else { return }
            self.rebuildConversation()
        }
        applyPlaceholder()
    }
    required init?(coder: NSCoder) { fatalError() }
    public override var isFlipped: Bool { true }

    // MARK: Inputs

    /// Starts a flow with its context. Every flow but «Preguntar» opens by sending its own name as Ángel's first
    /// message (visible in «ver qué se envía»).
    public func begin(flow: AssistantFlow, context: AssistantContext, places: ProposalPlaces) {
        self.flow = flow; self.context = context; self.places = places
        messages = []; draft = ""; notice = nil; proposalAnchor = nil; trailing = ""; followUpDismissed = false
        if case .unavailable = phase {} else { phase = .idle }
        proposals.show(nil, context: context, places: places)
        applyPlaceholder()
        rebuildAll()
        if flow != .question { send(flow.title) }
    }

    /// nil when the AI is available again.
    public func setUnavailable(_ reason: AssistantUnavailable?) {
        phase = reason.map { .unavailable($0.message) } ?? .idle
        rebuildAll()
    }

    public func receive(token: String) {
        guard phase == .loading || phase == .streaming else { return }
        let first = phase == .loading
        phase = .streaming; draft += token
        if first || draftBlock == nil { rebuildAll() } else { updateDraft() }
    }

    public func finish(_ reply: AssistantReply) {
        guard phase == .loading || phase == .streaming, let context, let places else { return }
        // The message keeps the whole reply (the next turn sends it); only its display splits around the list.
        let after = !reply.after.isEmpty && reply.proposal != nil && reply.text.hasSuffix(reply.after) ? reply.after : ""
        if !reply.text.isEmpty { messages.append(AssistantMessage(role: .assistant, text: reply.text)) }
        draft = ""; phase = .idle
        // A reply without a list keeps the earlier one where it was: the conversation goes on under it.
        guard reply.proposal != nil else { rebuildAll(); return }
        proposals.show(reply.proposal, context: context, places: places)
        if !proposals.isEmpty { proposalAnchor = messages.count; trailing = after }
        rebuildAll()
        if !proposals.isEmpty { Motion.reveal(proposals) }
    }

    public func fail(_ reason: AssistantUnavailable) {
        guard phase == .loading || phase == .streaming else { return }
        draft = ""
        switch reason {
        case .cliMissing, .tokenMissing, .tokenInsecure, .tokenExpired: phase = .unavailable(reason.message)
        case .timedOut, .failed: phase = .failed(reason.message)
        }
        rebuildAll()
    }

    /// Fixtures and restored conversations: the messages as they were, the list after the message `anchor`.
    public func restore(_ messages: [AssistantMessage], anchor: Int?, after: String = "") {
        self.messages = messages; proposalAnchor = proposals.isEmpty ? nil : anchor; trailing = after
        rebuildAll()
    }

    // MARK: Actions

    public var canSend: Bool {
        guard flow != nil else { return false }
        switch phase { case .idle, .failed: return true; default: return false }
    }

    public func send(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend, !value.isEmpty, let flow, let context else { return }
        messages.append(AssistantMessage(role: .user, text: value))
        field.stringValue = ""; notice = nil; phase = .loading
        rebuildAll()
        onSend(flow, context, messages)
    }

    func retry() {
        guard case .failed = phase, let flow, let context, messages.last?.role == .user else { return }
        phase = .loading; rebuildAll()
        onSend(flow, context, messages)
    }

    public func cancel() {
        guard phase == .loading || phase == .streaming else { return }
        onCancel()
        draft = ""; phase = .idle; notice = "Cancelado. No se ha guardado nada."
        rebuildAll()
    }

    @objc func submit() { send(field.stringValue) }
    public func controlTextDidChange(_ notification: Notification) { if disclosureExpanded { rebuildAll() } }

    /// Exactly the user turn the next send carries (or the one in flight): the flow's context as data, then the chat.
    public var request: String? {
        guard let context else { return nil }
        let typed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let pending = canSend && !typed.isEmpty ? [AssistantMessage(role: .user, text: typed)] : []
        return AssistantPrompt.user(context: context, messages: messages + pending)
    }

    private func applyPlaceholder() {
        let text = placeholder ?? {
            switch flow {
            case .closeDay?: return "Escribe o pregunta por tu historial…"
            case .question?: return "Pregunta sobre tu historial"
            case nil: return "Elige qué quieres hacer"
            default: return "Pide un cambio"
            }
        }()
        field.placeholderAttributedString = NSAttributedString(string: text, attributes: [
            .font: AssistantStyle.font(13), .foregroundColor: AssistantStyle.hex(0x8C8C88)])
    }

    // MARK: Metrics

    var centered: Bool { layoutStyle == .centered }
    var textSize: CGFloat { centered ? 14 : 13 }
    var lineHeight: CGFloat { centered ? 21.7 : 19.5 }
    var gap: CGFloat { centered ? 18 : 16 }
    /// The conversation's column.
    var columnWidth: CGFloat { centered ? min(640, max(200, bounds.width - 48)) : max(120, bounds.width - 40) }
    var columnX: CGFloat { centered ? ((bounds.width - columnWidth) / 2).rounded() : 20 }
    /// The field's column.
    var composerWidth: CGFloat { centered ? columnWidth : max(120, bounds.width - 32) }
    var composerX: CGFloat { centered ? columnX : 16 }

    // MARK: Building

    func rebuildAll() {
        builtWidth = bounds.width
        buttons = [:]
        rebuildComposer(); rebuildConversation()
        needsLayout = true
    }

    private func paragraphs(_ text: String) -> [String] {
        text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The AI's words: one block per paragraph (in the Cierre grouped, gap 10).
    private func reply(_ text: String) -> [NSView] {
        let width = columnWidth
        let blocks = paragraphs(text).map { TextBlock($0, size: textSize, lineHeight: lineHeight, width: width) }
        guard centered, blocks.count > 1 else { return blocks }
        let group = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: 0))
        var y: CGFloat = 0
        for block in blocks { block.frame.origin.y = y; group.addSubview(block); y = block.frame.maxY + 10 }
        group.frame.size.height = y - 10
        return [group]
    }

    private func bubble(_ text: String) -> NSView {
        let view = Bubble(text, size: textSize, lineHeight: lineHeight, maxWidth: min(centered ? 420 : 300, columnWidth))
        view.frame.origin.x = columnWidth - view.frame.width
        return view
    }

    private func muted(_ text: String, centered: Bool = false, color: NSColor = AssistantStyle.muted) -> TextBlock {
        TextBlock(text, size: 12, lineHeight: centered ? 18.6 : 18, color: color, alignment: centered ? .center : .left, width: columnWidth)
    }

    private var statusText: (String, NSColor)? {
        switch phase {
        case .loading: return ("La IA está pensando…", AssistantStyle.muted)
        case .streaming: return ("La IA está respondiendo…", AssistantStyle.muted)
        case .unavailable(let reason), .failed(let reason): return (reason, AssistantStyle.error)
        case .idle: return flow == nil ? ("Elige qué quieres hacer con la IA.", AssistantStyle.muted) : notice.map { ($0, AssistantStyle.muted) }
        }
    }

    /// The list has been answered (saved, or the conversation went on after it).
    private var listAnswered: Bool {
        if case .saved = proposals.saving { return true }
        return proposalAnchor.map { messages.count > $0 } ?? false
    }

    private var laying = false
    private func rebuildConversation() {
        laying = true; defer { laying = false }
        document.subviews.forEach { $0.removeFromSuperview() }
        draftBlock = nil; statusBlock = nil
        var items: [NSView] = []
        if let stamp { items.append(muted(stamp, centered: centered)) }
        func addList() {
            proposals.width = columnWidth
            proposals.rebuild()
            proposals.frame = NSRect(x: 0, y: 0, width: columnWidth, height: proposals.height)
            items.append(proposals)
            if !trailing.isEmpty { items.append(muted(trailing)) }
            if [.organizeTomorrow, .replan].contains(flow), proposals.proposal?.items.contains(where: { [.createBlock, .moveBlock, .split].contains($0.kind) }) == true {
                items.append(muted(calendarHint))
            }
        }
        let showsList = !proposals.isEmpty && proposalAnchor != nil
        for (index, message) in messages.enumerated() {
            if showsList, index == proposalAnchor { addList() }
            var text = message.text
            if showsList, index + 1 == proposalAnchor, message.role == .assistant, !trailing.isEmpty, text.hasSuffix(trailing) {
                text = String(text.dropLast(trailing.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            items += message.role == .user ? [bubble(text)] : reply(text)
        }
        if showsList, proposalAnchor! >= messages.count { addList() }
        if phase == .streaming {
            let block = TextBlock(draft, size: textSize, lineHeight: lineHeight, width: columnWidth)
            draftBlock = block; items.append(block)
        }
        if let (text, color) = statusText {
            let block = muted(text, color: color); statusBlock = block; items.append(block)
        }
        if case .failed = phase {
            let retry = AssistantButton("Reintentar", kind: .secondary) { [weak self] in self?.retry() }
            buttons["retry"] = retry; retry.frame.size = retry.intrinsicContentSize; items.append(retry)
        }
        if flow == .closeDay, listAnswered, !followUpDismissed, phase == .idle, messages.last?.role == .assistant {
            let organize = AssistantButton("Organizar mañana", kind: .primary) { [weak self] in self?.onChooseFlow(.organizeTomorrow) }
            let later = AssistantButton("Ahora no", kind: .secondary) { [weak self] in self?.followUpDismissed = true; self?.rebuildAll() }
            organize.padY = 7; later.padY = 7
            buttons["organize"] = organize; buttons["later"] = later
            let row = FlippedView(frame: .zero)
            var x: CGFloat = 0
            for button in [organize, later] {
                let size = button.intrinsicContentSize
                button.frame = NSRect(x: x, y: 0, width: size.width, height: size.height); row.addSubview(button); x += size.width + 8
            }
            row.frame.size = NSSize(width: columnWidth, height: organize.intrinsicContentSize.height)
            // Part of the last reply: gap 10 under it.
            row.frame.origin.y = -(gap - 10)
            items.append(row)
        }
        var y: CGFloat = centered ? 32 : 20
        for item in items {
            y += item.frame.origin.y < 0 ? item.frame.origin.y : 0
            item.frame.origin = NSPoint(x: item.frame.origin.x > 0 ? item.frame.origin.x : 0, y: y)
            document.addSubview(item); y = item.frame.maxY + gap
        }
        document.frame = NSRect(x: 0, y: 0, width: columnWidth, height: ceil(y - gap + (centered ? 16 : 20)))
    }

    private func updateDraft() {
        guard let old = draftBlock else { return }
        let block = TextBlock(draft, size: textSize, lineHeight: lineHeight, width: columnWidth)
        block.frame.origin = old.frame.origin
        document.replaceSubview(old, with: block); draftBlock = block
        let delta = block.frame.height - old.frame.height
        if delta != 0 {
            for view in document.subviews where view.frame.minY > old.frame.minY && view !== block { view.frame.origin.y += delta }
            document.frame.size.height += delta
        }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, document.frame.height - scroll.contentSize.height)))
    }

    private func rebuildComposer() {
        chips?.removeFromSuperview(); chips = nil
        disclosure?.removeFromSuperview(); disclosure = nil
        let entries: [AssistantButton]
        if flow == nil {
            entries = AssistantFlow.entries.map { value in
                let chip = AssistantButton(value.title, kind: .chip) { [weak self] in self?.onChooseFlow(value) }
                buttons["flow:" + value.rawValue] = chip
                return chip
            }
        } else {
            entries = suggestions.enumerated().map { index, text in
                let chip = AssistantButton(text, kind: .chip) { [weak self] in self?.send(text) }
                chip.isEnabled = canSend
                buttons["suggestion:\(index)"] = chip
                return chip
            }
        }
        if !entries.isEmpty {
            let row = WrapRow(entries, width: composerWidth); row.centered = true
            row.frame.size = NSSize(width: composerWidth, height: row.height)
            addSubview(row); chips = row
        }
        // Field and action.
        inputBox.subviews.filter { $0 !== field }.forEach { $0.removeFromSuperview() }
        let running = phase == .loading || phase == .streaming
        let action = running ? AssistantButton("Cancelar", kind: .secondary) { [weak self] in self?.cancel() }
            : AssistantButton("Enviar", kind: .send, accessibility: "Enviar a la IA") { [weak self] in self?.submit() }
        if running { action.padY = 4 }
        action.isEnabled = running || canSend
        buttons[running ? "cancel" : "send"] = action
        inputBox.addSubview(action); inputBox.action = action
        field.isEnabled = canSend
        // Footer and «ver qué se envía».
        footer.expanded = disclosureExpanded
        buttons["disclosure"] = footer.link
        if disclosureExpanded { let panel = disclosurePanel(); addSubview(panel); disclosure = panel }
    }

    /// What the AI receives: always / never, this flow's data, the counts and the exact request.
    private func disclosurePanel() -> NSView {
        let width = composerWidth - 24
        var rows: [NSView] = [TextBlock(AssistantDisclosure.always, size: 11.5, lineHeight: 16.7, width: width)]
        if let flow, let context {
            rows.append(TextBlock("En «" + flow.title + "»: " + flow.sends + ".", size: 11.5, lineHeight: 16.7, width: width))
            rows.append(TextBlock(AssistantDisclosure.summary(context, messages: messages.count), size: 11.5, lineHeight: 16.7,
                                  color: AssistantStyle.muted, width: width))
        }
        if let request {
            rows.append(TextBlock("Petición completa:", size: 11.5, lineHeight: 16.7, weight: .medium, width: width))
            rows.append(requestView(request, width: width, limit: max(48, bounds.height * 0.38 - rows.reduce(0) { $0 + $1.frame.height + 6 } - 20)))
        }
        let panel = DisclosurePanel(frame: NSRect(x: 0, y: 0, width: composerWidth, height: 0))
        var y: CGFloat = 10
        for row in rows { row.frame.origin = NSPoint(x: 12, y: y); panel.addSubview(row); y = row.frame.maxY + 6 }
        panel.frame.size.height = y - 6 + 10
        panel.setAccessibilityElement(true); panel.setAccessibilityRole(.group); panel.setAccessibilityLabel("Qué recibe la IA")
        return panel
    }

    /// The exact request, selectable, in a short scrolling box.
    private func requestView(_ text: String, width: CGFloat, limit: CGFloat) -> NSView {
        let box = NSScrollView()
        box.drawsBackground = false; box.hasVerticalScroller = true; box.autohidesScrollers = true; box.borderType = .noBorder
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 10))
        view.string = text; view.font = AssistantStyle.mono; view.textColor = AssistantStyle.foreground
        view.isEditable = false; view.isSelectable = true; view.drawsBackground = false
        view.textContainerInset = .zero; view.textContainer?.lineFragmentPadding = 0
        view.isVerticallyResizable = true; view.textContainer?.widthTracksTextView = true
        view.setAccessibilityLabel("Petición completa que recibe la IA")
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        let used = ceil(view.layoutManager?.usedRect(for: view.textContainer!).height ?? 0)
        view.frame.size.height = used
        box.documentView = view
        box.frame = NSRect(x: 0, y: 0, width: width, height: min(limit, 150, max(16, used)))
        return box
    }

    // MARK: Layout

    public override func layout() {
        super.layout()
        if bounds.width != builtWidth { rebuildAll() }
        let x = composerX, width = composerWidth
        footer.width = width
        let footerHeight = footer.height
        var bottom = bounds.height - (centered ? 24 : 16)
        footer.frame = NSRect(x: x, y: bottom - footerHeight, width: width, height: footerHeight)
        bottom = footer.frame.minY - 8
        inputBox.frame = NSRect(x: x, y: bottom - InputBox.height, width: width, height: InputBox.height)
        bottom = inputBox.frame.minY
        if let chips {
            chips.frame = NSRect(x: x, y: bottom - 8 - chips.frame.height, width: width, height: chips.frame.height)
            bottom = chips.frame.minY
        }
        if let disclosure {
            disclosure.frame.origin = NSPoint(x: x, y: bottom - 8 - disclosure.frame.height)
            bottom = disclosure.frame.minY
        }
        // The conversation ends 16 px (aside: 12 px padding of the composer) above the composer.
        let top: CGFloat = 0
        scroll.frame = NSRect(x: columnX, y: top, width: columnWidth, height: max(0, bottom - (centered ? 0 : 12) - top))
        document.frame.size.width = columnWidth
    }

    public override func draw(_ dirtyRect: NSRect) {
        AssistantStyle.background.setFill(); bounds.fill()
    }
}

/// The message field's box: white, 1 px #DADAD6, radius 12, `0 1px 3px rgba(0,0,0,.05)`; padding 10 10 10 14.
final class InputBox: FlippedView {
    static let height: CGFloat = 46
    weak var action: AssistantButton?
    override init(frame: NSRect) { super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        guard let action, let field = subviews.first(where: { $0 is NSTextField }) else { return }
        let size = action.intrinsicContentSize
        action.frame = NSRect(x: bounds.width - 11 - size.width, y: ((bounds.height - size.height) / 2).rounded(), width: size.width, height: size.height)
        let font = AssistantStyle.font(13), natural = ceil(font.ascender - font.descender + font.leading) + 2
        field.frame = NSRect(x: 15 - 2, y: ((bounds.height - natural) / 2).rounded(), width: max(0, action.frame.minX - 8 - 13), height: natural)
    }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowOffset = NSSize(width: 0, height: -1); shadow.shadowBlurRadius = 3
        shadow.shadowColor = AssistantStyle.shadow; shadow.set()
        AssistantStyle.white.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        NSGraphicsContext.restoreGraphicsState()
        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 11.5, yRadius: 11.5)
        AssistantStyle.field.setStroke(); border.lineWidth = 1; border.stroke()
    }
}

/// «Claude Code de tu Mac · recibe tareas, calendario y uso de apps según lo que hables · ver qué se envía»,
/// 11 px muted and centred; the last words are a link that unfolds what the AI receives.
final class FooterLine: FlippedView {
    static let text = "Claude Code de tu Mac · recibe tareas, calendario y uso de apps según lo que hables · "
    let link = AssistantButton("ver qué se envía", kind: .link, accessibility: "Qué recibe la IA")
    var onLink: () -> Void = {}
    var expanded = false { didSet { link.setAccessibilityExpanded(expanded) } }
    var width: CGFloat = 388 { didSet { if width != oldValue { needsLayout = true; needsDisplay = true } } }
    static let lineHeight: CGFloat = 13
    override init(frame: NSRect) {
        super.init(frame: frame)
        link.handler = { [weak self] in self?.onLink() }
        addSubview(link)
        setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel(Self.text + "ver qué se envía")
    }
    required init?(coder: NSCoder) { fatalError() }
    var string: NSAttributedString {
        let style = NSMutableParagraphStyle(); style.alignment = .center
        style.minimumLineHeight = Self.lineHeight; style.maximumLineHeight = Self.lineHeight
        let font = AssistantStyle.font(11)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: AssistantStyle.muted, .paragraphStyle: style,
                                                         .baselineOffset: (Self.lineHeight - (font.ascender - font.descender)) / 2]
        let result = NSMutableAttributedString(string: Self.text, attributes: attributes)
        var linked = attributes; linked[.underlineStyle] = NSUnderlineStyle.single.rawValue
        result.append(NSAttributedString(string: "ver qué se envía", attributes: linked))
        return result
    }
    /// The text laid out at `width`, and where the link's words sit.
    private func layoutText() -> (height: CGFloat, link: NSRect) {
        let storage = NSTextStorage(attributedString: string), manager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width, height: 10_000)); container.lineFragmentPadding = 0
        manager.addTextContainer(container); storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        let height = ceil(manager.usedRect(for: container).height)
        let range = NSRange(location: (Self.text as NSString).length, length: ("ver qué se envía" as NSString).length)
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        return (height, manager.boundingRect(forGlyphRange: glyphs, in: container))
    }
    var height: CGFloat { layoutText().height }
    override func layout() {
        super.layout()
        let rect = layoutText().link
        let x = max(0, rect.minX - 2)
        link.frame = NSRect(x: x, y: rect.midY - 12, width: min(bounds.width - x, rect.maxX + 2 - x), height: 24)
    }
    override func draw(_ dirtyRect: NSRect) {
        string.draw(with: NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height + 4), options: [.usesLineFragmentOrigin])
    }
}

/// «Qué recibe la IA» unfolded: #F6F6F4, radius 10.
final class DisclosurePanel: FlippedView {
    override func draw(_ dirtyRect: NSRect) {
        AssistantStyle.soft.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }
}
