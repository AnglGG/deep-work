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

/// The AI panel in the main window: flow entries, conversation with streamed text, input, cancel, «Ocultar IA», the
/// proposal list and the «Qué recibe la IA» footer showing exactly what the next turn sends. Sending is a callback;
/// the composition runs the isolated CLI and feeds `receive(token:)`, then `finish(_:)` or `fail(_:)`.
public final class AIComposer: NSView, NSTextFieldDelegate {
    public var onSend: (AssistantFlow, AssistantContext, [AssistantMessage]) -> Void = { _, _, _ in }
    public var onCancel: () -> Void = {}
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
    public var disclosureExpanded = false { didSet { rebuildFooter(); needsLayout = true } }

    private var places: ProposalPlaces?
    private var notice: String?
    let field = NSTextField(string: "")
    private(set) var buttons: [String: AssistantButton] = [:]
    private let header = FlippedView(), footer = FlippedView(), inputRow = FlippedView()
    private var entries = WrapRow([], width: 0)
    private let status = label("", width: 100, fill: false)
    let scroll = NSScrollView()
    private let document = FlippedView()
    private let conversation = stack([], spacing: 12)
    private var draftLabel: NSTextField?
    private var footerContent = NSView()
    private var builtWidth: CGFloat = 0

    public override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        field.placeholderString = "Escribe a la IA"
        field.font = AssistantStyle.font(13); field.textColor = AssistantStyle.foreground
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.delegate = self; field.target = self; field.action = #selector(submit)
        field.cell?.isScrollable = true; field.cell?.wraps = false
        field.setAccessibilityLabel("Mensaje para la IA")
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.documentView = document
        document.addSubview(conversation)
        conversation.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            conversation.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            conversation.topAnchor.constraint(equalTo: document.topAnchor),
        ])
        [header, status, scroll, inputRow, footer].forEach(addSubview)
        setAccessibilityRole(.group); setAccessibilityLabel("Panel de la IA")
        proposals.onDiscard = {}
    }
    required init?(coder: NSCoder) { fatalError() }
    public override var isFlipped: Bool { true }

    // MARK: Inputs

    /// Starts a flow with its context. Every flow but «Preguntar» opens by sending its own name as Ángel's first
    /// message (visible in the chat and in «Qué recibe la IA»).
    public func begin(flow: AssistantFlow, context: AssistantContext, places: ProposalPlaces) {
        self.flow = flow; self.context = context; self.places = places
        messages = []; draft = ""; notice = nil
        if case .unavailable = phase {} else { phase = .idle }
        proposals.show(nil, context: context, places: places)
        field.placeholderString = flow == .question ? "Pregunta sobre tu historial" : "Escribe a la IA"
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
        if first || draftLabel == nil { rebuildConversation(); rebuildStatus() } else { updateDraft() }
    }

    public func finish(_ reply: AssistantReply) {
        guard phase == .loading || phase == .streaming, let context, let places else { return }
        if !reply.text.isEmpty { messages.append(AssistantMessage(role: .assistant, text: reply.text)) }
        draft = ""; phase = .idle
        proposals.show(reply.proposal, context: context, places: places)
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
    public func controlTextDidChange(_ notification: Notification) { if disclosureExpanded { rebuildFooter(); needsLayout = true } }

    /// Exactly the user turn the next send carries (or the one in flight): the flow's context as data, then the chat.
    public var request: String? {
        guard let context else { return nil }
        let typed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let pending = canSend && !typed.isEmpty ? [AssistantMessage(role: .user, text: typed)] : []
        return AssistantPrompt.user(context: context, messages: messages + pending)
    }

    // MARK: Building

    var padding: CGFloat { bounds.width < 340 ? 12 : 16 }
    var inner: CGFloat { max(120, bounds.width - padding * 2) }

    func rebuildAll() {
        builtWidth = bounds.width
        rebuildHeader(); rebuildStatus(); rebuildConversation(); rebuildInput(); rebuildFooter()
        needsLayout = true
    }

    private func rebuildHeader() {
        header.subviews.forEach { $0.removeFromSuperview() }
        let title = label(flow?.title ?? "IA", width: inner - 110, size: 15, weight: .semibold, fill: false)
        let hide = AssistantButton("Ocultar IA", kind: .plain) { [weak self] in self?.onHide() }
        buttons["hide"] = hide
        let chips = AssistantFlow.entries.map { value -> AssistantButton in
            let chip = AssistantButton(value.title, kind: .chip) { [weak self] in self?.onChooseFlow(value) }
            chip.selected = value == flow
            chip.setAccessibilityLabel(value.title + (value == flow ? ", activo" : ""))
            buttons["flow:" + value.rawValue] = chip
            return chip
        }
        entries = WrapRow(chips, width: inner)
        [title, hide, entries].forEach { $0.translatesAutoresizingMaskIntoConstraints = true; header.addSubview($0) }
        title.frame = NSRect(x: 0, y: 4, width: inner - 110, height: 20)
        let hideWidth = hide.intrinsicContentSize.width
        hide.frame = NSRect(x: inner - hideWidth, y: 0, width: hideWidth, height: AssistantStyle.control)
        entries.frame = NSRect(x: 0, y: 36, width: inner, height: entries.intrinsicContentSize.height)
        header.frame.size = NSSize(width: inner, height: entries.frame.maxY)
    }

    private func rebuildStatus() {
        var text = "", color = AssistantStyle.muted
        switch phase {
        case .loading: text = "La IA está pensando…"
        case .streaming: text = "La IA está respondiendo…"
        case .unavailable(let reason), .failed(let reason): text = reason; color = AssistantStyle.error
        case .idle: text = flow == nil ? "Elige qué quieres hacer con la IA." : notice ?? ""
        }
        status.stringValue = text; status.textColor = color; status.setAccessibilityLabel(text)
        status.font = AssistantStyle.font(12, color == AssistantStyle.error ? .medium : .regular)
        status.preferredMaxLayoutWidth = inner
        status.isHidden = text.isEmpty
    }

    private func bubble(_ message: AssistantMessage, width: CGFloat) -> NSView {
        if message.role == .user {
            let text = label(message.text, width: min(width - 60, 260) - 20, size: 13, fill: false)
            let card = Card(text, fill: AssistantStyle.soft, inset: 10)
            let row = stack([NSView(), card], vertical: false, spacing: 0, alignment: .top)
            row.setHuggingPriority(.defaultLow, for: .horizontal)
            row.widthAnchor.constraint(equalToConstant: width).isActive = true
            return row
        }
        if flow == .closeDay {
            let parts = closingParts(message.text)
            var views: [NSView] = [label(parts.summary, width: width, size: 13)]
            if let question = parts.question { views.append(label(question, width: width, size: 13, weight: .semibold)) }
            return stack(views, spacing: 8)
        }
        return label(message.text, width: width, size: 13)
    }

    private func rebuildConversation() {
        conversation.arrangedSubviews.forEach { $0.removeFromSuperview() }
        draftLabel = nil
        let width = inner
        for message in messages { conversation.addArrangedSubview(bubble(message, width: width)) }
        if phase == .streaming {
            let draft = label(draft, width: width, size: 13)
            draftLabel = draft
            conversation.addArrangedSubview(draft)
        }
        if !proposals.isEmpty, phase != .loading, phase != .streaming {
            proposals.width = width
            conversation.addArrangedSubview(proposals)
            proposals.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        sizeDocument()
    }

    private func updateDraft() {
        draftLabel?.stringValue = draft
        draftLabel?.setAccessibilityLabel(draft)
        sizeDocument()
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, document.frame.height - scroll.contentSize.height)))
    }

    private func sizeDocument() {
        conversation.layoutSubtreeIfNeeded()
        document.frame = NSRect(x: 0, y: 0, width: inner, height: ceil(conversation.fittingSize.height))
    }

    private func rebuildInput() {
        inputRow.subviews.forEach { $0.removeFromSuperview() }
        let running = phase == .loading || phase == .streaming
        let action = running ? AssistantButton("Cancelar", kind: .secondary) { [weak self] in self?.cancel() }
            : AssistantButton("Enviar", kind: .primary, accessibility: "Enviar a la IA") { [weak self] in self?.submit() }
        action.isEnabled = running || canSend
        buttons[running ? "cancel" : "send"] = action
        var trailing = [action]
        if case .failed = phase {
            let retry = AssistantButton("Reintentar", kind: .secondary) { [weak self] in self?.retry() }
            buttons["retry"] = retry; trailing.insert(retry, at: 0)
        }
        field.isEnabled = canSend
        let fieldBox = Card(NSView(), fill: AssistantStyle.soft, inset: 0)
        var x = inner
        for button in trailing.reversed() {
            let width = button.intrinsicContentSize.width
            x -= width
            button.translatesAutoresizingMaskIntoConstraints = true
            button.frame = NSRect(x: x, y: 0, width: width, height: AssistantStyle.control + 4)
            x -= 8
            inputRow.addSubview(button)
        }
        fieldBox.translatesAutoresizingMaskIntoConstraints = true
        fieldBox.frame = NSRect(x: 0, y: 0, width: x, height: AssistantStyle.control + 4)
        inputRow.addSubview(fieldBox)
        field.frame = NSRect(x: 10, y: 7, width: x - 20, height: 18)
        inputRow.addSubview(field)
        inputRow.frame.size = NSSize(width: inner, height: AssistantStyle.control + 4)
    }

    private func rebuildFooter() {
        footer.subviews.forEach { $0.removeFromSuperview() }
        let toggle = AssistantButton((disclosureExpanded ? "▾ " : "▸ ") + "Qué recibe la IA", kind: .plain) { [weak self] in
            guard let self else { return }
            disclosureExpanded.toggle()
        }
        toggle.setAccessibilityLabel("Qué recibe la IA")
        toggle.setAccessibilityExpanded(disclosureExpanded)
        buttons["disclosure"] = toggle
        toggle.translatesAutoresizingMaskIntoConstraints = true
        toggle.frame = NSRect(x: -6, y: 0, width: toggle.intrinsicContentSize.width, height: AssistantStyle.control)
        footer.addSubview(toggle)
        var height = AssistantStyle.control
        if disclosureExpanded {
            let width = inner - 20
            var rows: [NSView] = [label(AssistantDisclosure.always, width: width, size: 11.5)]
            if let flow, let context {
                rows.append(label("En «" + flow.title + "»: " + flow.sends + ".", width: width, size: 11.5))
                rows.append(label(AssistantDisclosure.summary(context, messages: messages.count), width: width, size: 11.5,
                                  color: AssistantStyle.muted))
            }
            if let request {
                rows.append(label("Petición completa:", width: width, size: 11.5, weight: .medium))
                // The conversation keeps most of the panel: the request box scrolls inside what is left.
                let fixed = stack(rows, spacing: 6).fittingSize.height + 6 + 20 + AssistantStyle.control
                rows.append(requestView(request, width: width, limit: max(48, bounds.height * 0.38 - fixed)))
            }
            let panel = Card(stack(rows, spacing: 6), fill: AssistantStyle.soft, inset: 10)
            panel.translatesAutoresizingMaskIntoConstraints = true
            panel.widthAnchor.constraint(equalToConstant: inner).isActive = true
            let size = panel.fittingSize
            panel.frame = NSRect(x: 0, y: height + 2, width: inner, height: size.height)
            footer.addSubview(panel)
            footerContent = panel
            height += size.height + 2
        }
        footer.frame.size = NSSize(width: inner, height: height)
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
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: width).isActive = true
        box.heightAnchor.constraint(equalToConstant: min(limit, 150, max(16, used))).isActive = true
        return box
    }

    // MARK: Layout

    public override func layout() {
        super.layout()
        if bounds.width != builtWidth { rebuildAll() }
        let pad = padding
        var y = pad
        header.frame.origin = NSPoint(x: pad, y: y); y = header.frame.maxY + 10
        if !status.isHidden {
            let height = ceil(status.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: inner, height: 1000)).height ?? 16)
            status.frame = NSRect(x: pad, y: y, width: inner, height: height); y = status.frame.maxY + 10
        }
        footer.frame.origin = NSPoint(x: pad, y: bounds.height - pad - footer.frame.height)
        inputRow.frame.origin = NSPoint(x: pad, y: footer.frame.minY - 8 - inputRow.frame.height)
        scroll.frame = NSRect(x: pad, y: y, width: inner, height: max(0, inputRow.frame.minY - 10 - y))
        document.frame.size.width = inner
    }

    public override func draw(_ dirtyRect: NSRect) {
        AssistantStyle.background.setFill(); bounds.fill()
        AssistantStyle.line.setFill()
        NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()
    }
}
