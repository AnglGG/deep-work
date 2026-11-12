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

/// Where the conversation sits: the 420 px aside (ClaudePanel), or a centred 640 px column.
public enum AIComposerLayout: Equatable { case aside, centered }

/// A suggestion chip of the empty panel (ClaudeVacio): an older flow («Cerrar el día», «Organizar mañana»…) or a
/// question sent as typed. `dot` marks the one that is due now (the close time has come).
public struct AssistantStarter: Equatable {
    public enum Action: Equatable { case flow(AssistantFlow), ask(String) }
    public var title: String
    public var dot: Bool
    public var action: Action
    public init(_ title: String, dot: Bool = false, action: Action) { self.title = title; self.dot = dot; self.action = action }
}

/// A conversation put aside by «Nueva conversación» (kept while the app runs); «Conversaciones anteriores» reopens it.
public struct AIConversation: Equatable {
    public let id: Int
    public let flow: AssistantFlow
    public let messages: [AssistantMessage]
    /// Its first message, as the history menu lists it.
    public var title: String {
        let first = messages.first { $0.role == .user }?.text ?? flow.title
        return first.count > 48 ? String(first.prefix(47)) + "…" : first
    }
}

/// The Claude panel (ClaudePanel, ClaudeVacio, ClaudeConversacion, AIComposerV2): a 44 px header with the spark,
/// «Claude», «Conversaciones anteriores» and «Nueva conversación»; when nothing has been said yet, the centred
/// «Pregúntale lo que quieras» with its suggestion chips; otherwise the conversation (time stamp, Ángel's bubbles on
/// the right, «Ha mirado …» lines, Claude's text, the proposal list where the reply put it); at the bottom the message
/// field with «Enviar» and the «Claude Code en tu Mac · … · ver qué se envía» caption, which unfolds exactly what the
/// next turn sends. Sending is a callback; the composition runs the isolated CLI and feeds `receive(token:)`, then
/// `finish(_:)` or `fail(_:)`. Claude only proposes: nothing is written until Ángel applies the list.
public final class AIComposer: NSView, NSTextFieldDelegate {
    public var onSend: (AssistantFlow, AssistantContext, [AssistantMessage]) -> Void = { _, _, _ in }
    public var onCancel: () -> Void = {}
    /// The bar's Claude button and ⌘J close the panel; kept for hosts that hide it from inside.
    public var onHide: () -> Void = {}
    /// The empty panel's chips.
    public var starters: [AssistantStarter] = [] { didSet { if starters != oldValue { rebuildAll() } } }
    /// A chip's question while no free conversation is ready: the composition opens one and sends it.
    public var onAsk: (String) -> Void = { _ in }
    /// «Nueva conversación».
    public var onNewConversation: () -> Void = {}
    /// A conversation chosen in «Conversaciones anteriores»: the composition reopens its flow and calls `resume(_:)`.
    public var onReopen: (AIConversation) -> Void = { _ in }
    /// Conversations put aside, newest first.
    public private(set) var archive: [AIConversation] = []
    private var archived = 0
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
    let inputBox = InputBox()
    private let footer = FooterLine()
    private var chips: WrapRow?
    private var disclosure: NSView?
    private var draftBlock: NSView?
    /// What Ángel quoted for his next message, shown over the field.
    public private(set) var quotes: [String] = []
    private var quoteStrips: [QuoteStrip] = []
    /// Messages written while Claude answers: they leave in order, one per finished reply.
    public private(set) var queued: [String] = []
    /// «Citar» over the text selected in the conversation.
    private(set) var selectionQuote: AssistantButton?
    private weak var selectionOwner: MessageText?
    private var draftLooked: String?
    /// The streamed reply has reached its list of changes, which shows as the list once it ends, never as raw JSON.
    private(set) var draftPreparing = false
    let header = PanelHeader()
    private(set) var emptyState: EmptyState?
    private var statusBlock: TextBlock?
    private var builtWidth: CGFloat = -1

    public override init(frame: NSRect) {
        super.init(frame: frame)
        field.font = AssistantStyle.font(13); field.textColor = AssistantStyle.foreground
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.delegate = self; field.target = self; field.action = #selector(submit)
        // Several lines: it wraps and grows (up to InputBox.maxLines); Return sends, Shift+Return breaks the line.
        field.usesSingleLineMode = false; field.cell?.isScrollable = false; field.cell?.wraps = true
        field.lineBreakMode = .byWordWrapping; field.maximumNumberOfLines = 0
        // Only Return sends: leaving the field (a click on «Citar») must not send a quote on its own.
        field.cell?.sendsActionOnEndEditing = false
        field.setAccessibilityLabel("Mensaje para Claude")
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.documentView = document
        // Scrolling up to read stops the reply from pulling the view down; back at the end, it follows again.
        NotificationCenter.default.addObserver(self, selector: #selector(userScrolled), name: NSScrollView.didLiveScrollNotification, object: scroll)
        inputBox.addSubview(field)
        footer.onLink = { [weak self] in self?.disclosureExpanded.toggle() }
        header.history.handler = { [weak self] in self?.showHistory() }
        header.compose.handler = { [weak self] in self?.onNewConversation() }
        [header, scroll, inputBox, footer].forEach(addSubview)
        setAccessibilityRole(.group); setAccessibilityLabel("Claude")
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

    /// Starts a flow with its context; a conversation already under way is put aside in «Conversaciones anteriores».
    /// Every flow but the free chat and «Preguntar» opens by sending its own name as Ángel's first message (visible
    /// in «ver qué se envía»).
    /// The same conversation against a newer context (each send reads the calendar again): the reply in progress is
    /// parsed against it. The list on screen keeps the context it was shown with.
    public func refresh(context: AssistantContext, places: ProposalPlaces) {
        guard context.flow == flow else { return }
        self.context = context; self.places = places
    }

    public func begin(flow: AssistantFlow, context: AssistantContext, places: ProposalPlaces) {
        if let current = self.flow, messages.contains(where: { $0.role == .user }) {
            archived += 1
            archive.insert(AIConversation(id: archived, flow: current, messages: messages), at: 0)
        }
        self.flow = flow; self.context = context; self.places = places
        messages = []; draft = ""; notice = nil; proposalAnchor = nil; trailing = ""; followUpDismissed = false; quotes = []; queued = []
        if case .unavailable = phase {} else { phase = .idle }
        proposals.show(nil, context: context, places: places)
        applyPlaceholder()
        rebuildAll()
        if flow != .question && flow != .chat { send(flow.title) }
    }

    /// Puts an archived conversation back (after `begin` with its flow and fresh context): the chat goes on from it.
    public func resume(_ conversation: AIConversation) {
        archive.removeAll { $0.id == conversation.id }
        messages = conversation.messages; proposalAnchor = nil; trailing = ""
        applyPlaceholder(); rebuildAll()
    }

    /// «Conversaciones anteriores»: one item per archived conversation, newest first.
    public func historyMenu() -> NSMenu {
        let menu = NSMenu(title: "Conversaciones anteriores")
        if archive.isEmpty {
            let item = NSMenuItem(title: "Aún no hay conversaciones anteriores", action: nil, keyEquivalent: "")
            item.isEnabled = false; menu.addItem(item)
        }
        for (index, conversation) in archive.enumerated() {
            let item = NSMenuItem(title: conversation.title, action: #selector(reopen(_:)), keyEquivalent: "")
            item.target = self; item.tag = index; menu.addItem(item)
        }
        return menu
    }
    @objc func reopen(_ item: NSMenuItem) {
        guard archive.indices.contains(item.tag) else { return }
        onReopen(archive[item.tag])
    }
    private func showHistory() {
        let button = header.history
        historyMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    /// nil when the AI is available again.
    public func setUnavailable(_ reason: AssistantUnavailable?) {
        phase = reason.map { .unavailable($0.message) } ?? .idle
        rebuildAll()
    }

    /// The model began reasoning (seconds before its first word): the status moves from reading to thinking.
    public func reasoning() {
        guard phase == .loading, !reasoningStarted else { return }
        reasoningStarted = true
        thinking?.retitle(ThinkingLine.text)
    }

    public func receive(token: String) {
        guard phase == .loading || phase == .streaming else { return }
        let first = phase == .loading
        phase = .streaming; draft += token
        if first || draftBlock == nil || Self.looked(draft).looked != draftLooked
            || Self.spoken(Self.looked(draft).body).preparing != draftPreparing { rebuildAll() } else { updateDraft() }
    }

    public func finish(_ reply: AssistantReply) {
        guard phase == .loading || phase == .streaming, let context, let places else { return }
        // The message keeps the whole reply (the next turn sends it); only its display splits around the list.
        let after = !reply.after.isEmpty && reply.proposal != nil && reply.text.hasSuffix(reply.after) ? reply.after : ""
        if !reply.text.isEmpty { messages.append(AssistantMessage(role: .assistant, text: reply.text)) }
        draft = ""; phase = .idle; followPending = following
        applyPlaceholder()
        defer { drainQueue() }
        // A reply without a list keeps the earlier one where it was: the conversation goes on under it.
        guard reply.proposal != nil else { rebuildAll(); return }
        proposals.show(reply.proposal, context: context, places: places)
        if !proposals.isEmpty { proposalAnchor = messages.count; trailing = after }
        rebuildAll()
        if !proposals.isEmpty { Motion.reveal(proposals) }
    }

    /// ⌘S applies the ticked changes of the list on screen, as its button does.
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.type == .keyDown, flags == .command, event.charactersIgnoringModifiers?.lowercased() == "s",
           window != nil, !isHiddenOrHasHiddenAncestor, !proposals.isEmpty, proposals.canSave {
            proposals.save(); return true
        }
        return super.performKeyEquivalent(with: event)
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

    var running: Bool { phase == .loading || phase == .streaming }

    public func send(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard flow != nil, !value.isEmpty || !quotes.isEmpty else { return }
        let message = MessageQuote.compose(quotes: quotes, text: value)
        if running || (holding && !queued.isEmpty) {
            // Claude is still answering (or a failed turn holds the queue): the message waits over the field and
            // leaves in order when the reply ends.
            queued.append(message); quotes = []; field.stringValue = ""
            rebuildComposer(); needsLayout = true
            return
        }
        guard canSend else { return }
        quotes = []
        commit(message)
    }

    /// `typed`: the message comes from the field, which empties; a queued one leaves what is being written.
    private func commit(_ message: String, typed: Bool = true) {
        guard canSend, let flow, let context else { return }
        messages.append(AssistantMessage(role: .user, text: message))
        if typed { field.stringValue = "" }
        notice = nil; phase = .loading; reasoningStarted = false; turnStarted = Date(); following = true
        applyPlaceholder(); rebuildAll()
        onSend(flow, context, messages)
    }

    /// The next queued message, once Claude is free (a failed turn holds the queue until «Reintentar»).
    private func drainQueue() {
        guard phase == .idle, !queued.isEmpty else { return }
        commit(queued.removeFirst(), typed: false)
    }

    private var holding: Bool { if case .failed = phase { true } else { false } }

    func removeQueued(at index: Int) {
        guard queued.indices.contains(index) else { return }
        queued.remove(at: index)
        // An empty queue may bring back «Editar» on the last message.
        if queued.isEmpty { rebuildAll() } else { rebuildComposer(); needsLayout = true }
    }

    func retry() {
        guard case .failed = phase, let flow, let context, messages.last?.role == .user else { return }
        phase = .loading; reasoningStarted = false; turnStarted = Date(); following = true; rebuildAll()
        onSend(flow, context, messages)
    }

    private var lastUserIndex: Int? { messages.lastIndex { $0.role == .user } }

    /// «Regenerar» / «Editar»: Claude is free, nothing waits in the queue and no list from that turn is being saved.
    var canRedo: Bool {
        guard flow != nil, context != nil, queued.isEmpty, let index = lastUserIndex else { return false }
        switch phase { case .idle, .failed: break; default: return false }
        if let anchor = proposalAnchor, anchor > index, !proposals.isEmpty {
            if case .editing = proposals.saving {} else { return false }
        }
        return true
    }

    /// Drops what came after Ángel's last message (its reply and that reply's unsaved list).
    private func dropTurn(from index: Int) {
        let last = lastUserIndex ?? 0
        messages.removeSubrange(index..<messages.count)
        if let anchor = proposalAnchor, anchor > last {
            proposalAnchor = nil; trailing = ""
            if let context, let places { proposals.show(nil, context: context, places: places) }
        }
        draft = ""; notice = nil
    }

    /// «Regenerar»: the last reply goes and the same message is sent again.
    func regenerate() {
        guard canRedo, let index = lastUserIndex, messages.last?.role == .assistant, let flow, let context else { return }
        dropTurn(from: index + 1)
        phase = .loading; reasoningStarted = false; turnStarted = Date(); following = true
        applyPlaceholder(); rebuildAll()
        onSend(flow, context, messages)
    }

    /// «Editar»: Ángel's last message goes back to the field (its quotes over it) and everything after it goes.
    func editLast() {
        guard canRedo, let index = lastUserIndex else { return }
        let (quoted, typed) = MessageQuote.split(messages[index].text)
        dropTurn(from: index)
        phase = .idle
        quotes = quoted; field.stringValue = typed
        applyPlaceholder(); rebuildAll()
        if field.isEnabled { window?.makeFirstResponder(field); field.currentEditor()?.moveToEndOfDocument(nil) }
    }

    public func cancel() {
        guard phase == .loading || phase == .streaming else { return }
        onCancel()
        draft = ""; phase = .idle; notice = "Cancelado. No se ha guardado nada."
        applyPlaceholder(); rebuildAll()
        // Cancelar stops this reply only: what was queued goes on.
        drainQueue()
    }

    @objc func submit() { send(field.stringValue) }

    /// «Citar»: the text goes over the field and leaves with the next message, as `> ` lines before it.
    public func quote(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !quotes.contains(value) else { return }
        quotes.append(value)
        clearSelection()
        rebuildComposer(); needsLayout = true
        if field.isEnabled { window?.makeFirstResponder(field) }
    }

    func removeQuote(at index: Int) {
        guard quotes.indices.contains(index) else { return }
        quotes.remove(at: index)
        rebuildComposer(); needsLayout = true
    }

    /// One selection at a time in the conversation, with «Citar» floating over it.
    private func selectionChanged(_ view: MessageText, _ rect: NSRect?) {
        guard let rect else {
            if view === selectionOwner { selectionQuote?.removeFromSuperview(); selectionQuote = nil; selectionOwner = nil }
            return
        }
        if let owner = selectionOwner, owner !== view { owner.setSelectedRange(NSRange(location: 0, length: 0)) }
        selectionOwner = view
        let button = selectionQuote ?? AssistantButton("Citar", kind: .primary, accessibility: "Citar la selección") { [weak self] in
            guard let self, let text = self.selectionOwner?.selectedText, !text.isEmpty else { return }
            self.quote(text)
        }
        button.padY = 4
        let size = button.intrinsicContentSize
        let area = view.convert(rect, to: document)
        var y = area.minY - size.height - 6
        if y < document.visibleRect.minY { y = area.maxY + 6 }
        let x = min(max(0, area.midX - size.width / 2), document.bounds.width - size.width)
        button.frame = NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
        if button.superview !== document { document.addSubview(button) }
        selectionQuote = button; buttons["quoteSelection"] = button
    }

    private func clearSelection() {
        selectionOwner?.setSelectedRange(NSRange(location: 0, length: 0))
        selectionQuote?.removeFromSuperview(); selectionQuote = nil; selectionOwner = nil
    }

    /// Every message text gets the conversation's «Citar» and its one-selection rule.
    private func wire(_ text: MessageText) {
        text.onQuote = { [weak self] in self?.quote($0) }
        text.onSelection = { [weak self] view, rect in self?.selectionChanged(view, rect) }
    }

    private var replyStyle: MessageMarkdown.Style {
        .init(size: textSize, lineHeight: lineHeight, color: AssistantStyle.foreground, paragraphGap: 10)
    }
    public func controlTextDidChange(_ notification: Notification) {
        if disclosureExpanded { rebuildAll() } else { needsLayout = true }
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard control === field, Self.breaksLine(selector, shift: NSApp.currentEvent?.modifierFlags.contains(.shift) == true) else { return false }
        textView.insertNewlineIgnoringFieldEditor(nil)
        return true
    }

    /// Shift+Return (and ⌥/⌃ Return) add a line in the field; a plain Return sends.
    static func breaksLine(_ selector: Selector, shift: Bool) -> Bool {
        selector == #selector(NSResponder.insertLineBreak(_:)) || selector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))
            || (selector == #selector(NSResponder.insertNewline(_:)) && shift)
    }

    /// Exactly the user turn the next send carries (or the one in flight): the flow's context as data, then the chat.
    public var request: String? {
        guard let context else { return nil }
        let typed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let pending = canSend && !(typed.isEmpty && quotes.isEmpty)
            ? [AssistantMessage(role: .user, text: MessageQuote.compose(quotes: quotes, text: typed))] : []
        return AssistantPrompt.user(context: context, messages: messages + pending)
    }

    private func applyPlaceholder() {
        let text = running ? "Se enviará al terminar" : placeholder ?? {
            switch flow {
            case .question?: return "Pregunta sobre tu historial"
            case nil, .chat?: return messages.isEmpty ? "Pregúntale lo que quieras" : "Pide un cambio o pregunta otra cosa"
            default: return "Pide un cambio o pregunta otra cosa"
            }
        }()
        field.placeholderAttributedString = NSAttributedString(string: text, attributes: [
            .font: AssistantStyle.font(13), .foregroundColor: AssistantStyle.placeholder])
    }

    // MARK: Metrics

    var centered: Bool { layoutStyle == .centered }
    var textSize: CGFloat { centered ? 14 : 13 }
    var lineHeight: CGFloat { centered ? 21.7 : 19.5 }
    var gap: CGFloat { centered ? 18 : 12 }
    /// The conversation's column.
    var columnWidth: CGFloat { centered ? min(640, max(200, bounds.width - 48)) : max(120, bounds.width - 40) }
    var columnX: CGFloat { centered ? ((bounds.width - columnWidth) / 2).rounded() : 20 }
    /// The field's column.
    var composerWidth: CGFloat { centered ? columnWidth : max(120, bounds.width - 32) }
    var composerX: CGFloat { centered ? columnX : 16 }

    /// Nothing said yet in the free chat: the centred «Pregúntale lo que quieras» with its chips.
    var showsEmpty: Bool {
        guard flow == nil || flow == .chat, messages.isEmpty else { return false }
        return phase != .loading && phase != .streaming
    }

    /// A reply's first line `Mirado: …` (what Claude looked at) and the rest.
    static func looked(_ text: String) -> (looked: String?, body: String) {
        let lines = text.components(separatedBy: "\n")
        guard let first = lines.first?.trimmingCharacters(in: .whitespaces), first.hasPrefix("Mirado:") else { return (nil, text) }
        let what = first.dropFirst("Mirado:".count).trimmingCharacters(in: .whitespaces)
        let rest = lines.dropFirst().joined(separator: "\n")
        return (what.isEmpty ? nil : "Ha mirado " + what, rest)
    }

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

    /// Claude's words: the «Ha mirado …» line, then the reply as one selectable text with «Copiar» and «Citar».
    private func reply(_ text: String, whole: String? = nil, last: Bool) -> [NSView] {
        let width = columnWidth
        let (looked, body) = Self.looked(text)
        let lead: [NSView] = looked.map { [ToolLine($0, width: width)] } ?? []
        let value = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return lead }
        let view = ReplyView(value, style: replyStyle, width: width) { [weak self] in self?.quote($0) }
        wire(view.body); view.pinned = last
        if last, canRedo, messages.last?.role == .assistant {
            let redo = view.addAction("Regenerar", accessibility: "Pedir otra respuesta a Claude") { [weak self] in self?.regenerate() }
            regenerateAction = redo
        }
        // Shown split around a list, the reply still copies and quotes whole.
        if let whole { view.whole = MessageMarkdown.render(Self.looked(whole).body.trimmingCharacters(in: .whitespacesAndNewlines), replyStyle).string }
        return lead + [view]
    }

    /// Ángel's message: what he quoted, muted with a bar, over his bubble on the right.
    private func bubble(_ text: String) -> NSView {
        let (quoted, typed) = MessageQuote.split(text)
        let maxWidth = min(centered ? 420 : 300, columnWidth)
        let view = Bubble(typed.isEmpty ? text : typed, size: textSize, lineHeight: lineHeight, maxWidth: maxWidth)
        wire(view.body)
        guard !quoted.isEmpty, !typed.isEmpty else { view.frame.origin.x = columnWidth - view.frame.width; return view }
        let group = FlippedView(frame: NSRect(x: 0, y: 0, width: columnWidth, height: 0))
        var y: CGFloat = 0
        let style = MessageMarkdown.Style(size: 12, lineHeight: 18, color: AssistantStyle.muted, paragraphGap: 4)
        for quote in quoted {
            let lines = quote.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
            let attributed = MessageMarkdown.render(lines, style)
            let width = min(maxWidth, MessageText(attributed, width: maxWidth).usedWidth + 1)
            let block = MessageText(attributed, width: width)
            wire(block)
            block.frame.origin = NSPoint(x: columnWidth - width, y: y); group.addSubview(block); y = block.frame.maxY + 4
        }
        view.frame.origin = NSPoint(x: columnWidth - view.frame.width, y: y + 2)
        group.addSubview(view)
        group.frame.size.height = view.frame.maxY
        return group
    }

    /// AI words shown muted (what follows a list): selectable too.
    private func mutedReply(_ text: String) -> MessageText {
        let view = MessageText(MessageMarkdown.render(text, .init(size: 12, lineHeight: 18, color: AssistantStyle.muted, paragraphGap: 6)), width: columnWidth)
        wire(view); return view
    }

    private func muted(_ text: String, centered: Bool = false, color: NSColor = AssistantStyle.muted) -> TextBlock {
        TextBlock(text, size: 12, lineHeight: centered ? 18.6 : 18, color: color, alignment: centered ? .center : .left, width: columnWidth)
    }

    private var statusText: (String, NSColor)? {
        switch phase {
        case .loading: return nil  // ThinkingLine
        case .streaming: return nil
        case .unavailable(let reason), .failed(let reason): return (reason, AssistantStyle.error)
        case .idle: return notice.map { ($0, AssistantStyle.muted) }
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
        draftBlock = nil; statusBlock = nil; draftLooked = nil; draftPreparing = false; regenerateAction = nil; editBubble = nil; thinking = nil
        selectionQuote = nil; selectionOwner = nil
        emptyState?.removeFromSuperview(); emptyState = nil
        if showsEmpty {
            let empty = EmptyState(starters: starters, status: statusText.flatMap { $0.1 == AssistantStyle.error ? $0.0 : nil }) { [weak self] starter in
                self?.choose(starter)
            }
            for (index, chip) in empty.chips.enumerated() { buttons["starter:\(index)"] = chip }
            addSubview(empty); emptyState = empty
            document.frame = NSRect(x: 0, y: 0, width: columnWidth, height: 0)
            return
        }
        var items: [NSView] = []
        if let stamp { items.append(muted(stamp, centered: centered)) }
        func addList() {
            proposals.width = columnWidth
            proposals.rebuild()
            proposals.frame = NSRect(x: 0, y: 0, width: columnWidth, height: proposals.height)
            items.append(proposals)
            if !trailing.isEmpty { items.append(mutedReply(trailing)) }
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
            let last = phase == .idle && index == messages.count - 1
            if message.role == .user {
                let view = bubble(text)
                guard index == lastUserIndex, canRedo else { items.append(view); continue }
                let editable = EditableBubble(view, width: columnWidth) { [weak self] in self?.editLast() }
                editBubble = editable; items.append(editable)
            } else {
                items += reply(text, whole: text == message.text ? nil : message.text, last: last)
            }
        }
        if showsList, proposalAnchor! >= messages.count { addList() }
        if phase == .streaming {
            let (looked, body) = Self.looked(draft)
            draftLooked = looked
            if let looked { items.append(ToolLine(looked, width: columnWidth)) }
            let block = draftView(body)
            draftBlock = block; items.append(block)
            draftPreparing = Self.spoken(body).preparing
            if draftPreparing { items.append(ThinkingLine(width: columnWidth, text: "Preparando la lista de cambios")) }
        }
        if phase == .loading {
            let line = ThinkingLine(width: columnWidth, text: reasoningStarted ? ThinkingLine.text : ThinkingLine.reading)
            line.since = turnStarted
            thinking = line; items.append(line)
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
        var y: CGFloat = centered ? 32 : 16
        for item in items {
            y += item.frame.origin.y < 0 ? item.frame.origin.y : 0
            item.frame.origin = NSPoint(x: item.frame.origin.x > 0 ? item.frame.origin.x : 0, y: y)
            document.addSubview(item); y = item.frame.maxY + gap
        }
        document.frame = NSRect(x: 0, y: 0, width: columnWidth, height: ceil(y - gap + 16))
        // A rebuilt turn in progress (thinking, first words) is brought into view on the next layout.
        if running, following { followPending = true }
    }

    /// A chip: an older flow opens with its own context; a question is sent in the free chat.
    func choose(_ starter: AssistantStarter) {
        switch starter.action {
        case .flow(let value): onChooseFlow(value)
        case .ask(let text): if flow == .chat, canSend { send(text) } else { onAsk(text) }
        }
    }

    /// The reply as it streams: the same text and lists it will keep, still without actions.
    /// The words of a streaming reply before its list (a ```json fence or a bare `{` line), and whether the list began.
    static func spoken(_ body: String) -> (text: String, preparing: Bool) {
        let lines = body.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { let line = $0.trimmingCharacters(in: .whitespaces); return line.hasPrefix("```") || line.hasPrefix("{") })
        else { return (body, false) }
        return (lines[..<start].joined(separator: "\n"), true)
    }

    private func draftView(_ body: String) -> MessageText {
        let body = Self.spoken(body).text
        // Replaced on every token: it becomes selectable once the reply is complete.
        let view = MessageText(MessageMarkdown.render(body.trimmingCharacters(in: .whitespacesAndNewlines), replyStyle), width: columnWidth)
        view.isSelectable = false; return view
    }

    private func updateDraft() {
        guard let old = draftBlock else { return }
        let block = draftView(Self.looked(draft).body)
        block.frame.origin = old.frame.origin
        document.replaceSubview(old, with: block); draftBlock = block
        let delta = block.frame.height - old.frame.height
        if delta != 0 {
            for view in document.subviews where view.frame.minY > old.frame.minY && view !== block { view.frame.origin.y += delta }
            document.frame.size.height += delta
        }
        if following { scrollToEnd() }
    }

    /// While Claude writes, the view follows the end unless Ángel scrolled up to read.
    private(set) var following = true
    private var followPending = false
    private(set) var regenerateAction: MessageAction?
    private(set) var editBubble: EditableBubble?
    private(set) var thinking: ThinkingLine?
    /// Whether this turn's model has started reasoning (the status says «pensando» instead of «leyendo»).
    private var reasoningStarted = false
    /// When the current turn was sent: the status counts its seconds.
    private var turnStarted: Date?

    @objc private func userScrolled() {
        let clip = scroll.contentView
        following = clip.bounds.maxY >= document.frame.height - 48
    }

    private func scrollToEnd() {
        let clip = scroll.contentView
        let end = NSPoint(x: 0, y: max(0, document.frame.height - clip.bounds.height))
        guard end != clip.bounds.origin else { return }
        if Motion.reduced || window == nil {
            clip.scroll(to: end); scroll.reflectScrolledClipView(clip); return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18; context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            clip.animator().setBoundsOrigin(end)
        }
        scroll.reflectScrolledClipView(clip)
    }

    private func rebuildComposer() {
        chips?.removeFromSuperview(); chips = nil
        quoteStrips.forEach { $0.removeFromSuperview() }
        let waiting = queued.enumerated().map { index, message in
            QuoteStrip(message, width: composerWidth, tag: queued.count > 1 ? "En cola \(index + 1)" : "En cola") { [weak self] in self?.removeQueued(at: index) }
        }
        quoteStrips = waiting + quotes.enumerated().map { index, quote in
            QuoteStrip(quote, width: composerWidth) { [weak self] in self?.removeQuote(at: index) }
        }
        quoteStrips.forEach(addSubview)
        disclosure?.removeFromSuperview(); disclosure = nil
        // The Cierre's history questions sit over the field once its conversation is under way.
        let entries: [AssistantButton] = flow == nil ? [] : suggestions.enumerated().map { index, text in
            let chip = AssistantButton(text, kind: .chip) { [weak self] in self?.send(text) }
            chip.isEnabled = canSend
            buttons["suggestion:\(index)"] = chip
            return chip
        }
        if !entries.isEmpty {
            let row = WrapRow(entries, width: composerWidth); row.centered = true
            row.frame.size = NSSize(width: composerWidth, height: row.height)
            addSubview(row); chips = row
        }
        // Field and action.
        inputBox.subviews.filter { $0 !== field }.forEach { $0.removeFromSuperview() }
        let running = phase == .loading || phase == .streaming
        // While Claude answers, «Enviar» queues and «Cancelar» stops this reply.
        let action = AssistantButton("Enviar", kind: .send, accessibility: running ? "Enviar cuando Claude termine" : "Enviar a Claude") { [weak self] in self?.submit() }
        action.isEnabled = running || canSend
        buttons["send"] = action
        inputBox.addSubview(action); inputBox.action = action
        if running {
            let stop = AssistantButton("Cancelar", kind: .secondary) { [weak self] in self?.cancel() }
            stop.padY = 4
            buttons["cancel"] = stop
            inputBox.addSubview(stop)
        }
        inputBox.extra = buttons["cancel"].flatMap { running ? $0 : nil }
        field.isEnabled = canSend || (running && flow != nil)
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
        panel.setAccessibilityElement(true); panel.setAccessibilityRole(.group); panel.setAccessibilityLabel("Qué recibe Claude")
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
        view.setAccessibilityLabel("Petición completa que recibe Claude")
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
        header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: centered ? 0 : PanelHeader.height)
        header.isHidden = centered
        footer.width = width
        let footerHeight = footer.height
        var bottom = bounds.height - (centered ? 24 : 16)
        footer.frame = NSRect(x: x, y: bottom - footerHeight, width: width, height: footerHeight)
        bottom = footer.frame.minY - 8
        let boxHeight = inputBox.height(width: width)
        inputBox.frame = NSRect(x: x, y: bottom - boxHeight, width: width, height: boxHeight)
        bottom = inputBox.frame.minY
        for strip in quoteStrips.reversed() {
            strip.frame = NSRect(x: x, y: bottom - 6 - QuoteStrip.height, width: width, height: QuoteStrip.height)
            bottom = strip.frame.minY
        }
        if let chips {
            chips.frame = NSRect(x: x, y: bottom - 8 - chips.frame.height, width: width, height: chips.frame.height)
            bottom = chips.frame.minY
        }
        if let disclosure {
            disclosure.frame.origin = NSPoint(x: x, y: bottom - 8 - disclosure.frame.height)
            bottom = disclosure.frame.minY
        }
        // The conversation ends at the composer's 12 px top padding.
        let top = header.frame.maxY
        scroll.frame = NSRect(x: columnX, y: top, width: columnWidth, height: max(0, bottom - (centered ? 0 : 12) - top))
        document.frame.size.width = columnWidth
        scroll.isHidden = emptyState != nil
        if followPending { followPending = false; if following, emptyState == nil { scrollToEnd() } }
        if let emptyState {
            // ClaudePanel: centred in the space left, padding 24 28 40.
            let area = NSRect(x: 0, y: top + 24, width: bounds.width, height: max(0, bottom - 12 - top - 24 - 40))
            emptyState.layout(width: bounds.width - 56)
            let size = emptyState.frame.size
            emptyState.frame.origin = NSPoint(x: ((bounds.width - size.width) / 2).rounded(),
                                              y: max(area.minY, (area.midY - size.height / 2).rounded()))
        }
    }

    // A flat colour is the layer's own: no bitmap the size of the panel is kept for it.
    public override var wantsUpdateLayer: Bool { true }
    public override func updateLayer() { layer?.backgroundColor = Theme.cgColor(AssistantStyle.background, for: effectiveAppearance) }
    public override func draw(_ dirtyRect: NSRect) {
        AssistantStyle.background.setFill(); bounds.fill()
    }
}

/// The message field's box (AIComposerV2): `--control`, 1 px `--line-strong`, radius 12, `0 1px 3px rgba(0,0,0,.05)`;
/// padding 10 10 10 14.
final class InputBox: FlippedView, PointerCursor {
    static let height: CGFloat = 46
    /// A new action (Enviar ↔ Cancelar) is placed on the next layout pass.
    weak var action: AssistantButton? { didSet { needsLayout = true } }
    /// «Cancelar» left of «Enviar» while Claude answers.
    weak var extra: AssistantButton? { didSet { needsLayout = true } }
    override init(frame: NSRect) { super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }
    /// Lines the field shows before it scrolls inside.
    static let maxLines = 6
    private var field: NSTextField? { subviews.first { $0 is NSTextField } as? NSTextField }
    private static var lineHeight: CGFloat { let font = AssistantStyle.font(13); return ceil(font.ascender - font.descender + font.leading) }
    private static var natural: CGFloat { lineHeight + 2 }

    /// Left edge of the buttons, «Cancelar» included.
    private func buttonsEdge(width: CGFloat) -> CGFloat {
        var edge = width - 11 - (action?.intrinsicContentSize.width ?? 0)
        if let extra { edge -= 6 + extra.intrinsicContentSize.width }
        return edge
    }

    /// The text's height at this width: one line as before, growing with what is written up to `maxLines`.
    private func textHeight(width: CGFloat) -> CGFloat {
        guard let field, !field.stringValue.isEmpty, let cell = field.cell?.copy() as? NSCell else { return Self.natural }
        cell.stringValue = field.stringValue
        let fieldWidth = max(0, buttonsEdge(width: width) - 8 - 13)
        let measured = ceil(cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: fieldWidth, height: .greatestFiniteMagnitude)).height)
        return min(max(Self.natural, measured), Self.lineHeight * CGFloat(Self.maxLines) + 2)
    }

    func height(width: CGFloat) -> CGFloat { Self.height + textHeight(width: width) - Self.natural }

    /// The whole box left of the buttons is where one writes: the I-beam there, and a click there puts the caret in.
    func pointerCursor(at point: NSPoint) -> NSCursor? { field?.isEnabled == true && point.x < buttonsEdge(width: bounds.width) - 4 ? .iBeam : nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { Pointer.update(event) }
    override func mouseExited(with event: NSEvent) { Pointer.update(event) }
    override func mouseDown(with event: NSEvent) {
        guard let field, field.isEnabled, pointerCursor(at: convert(event.locationInWindow, from: nil)) != nil else { return super.mouseDown(with: event) }
        window?.makeFirstResponder(field); field.currentEditor()?.moveToEndOfDocument(nil)
    }

    override func layout() {
        super.layout()
        guard let action, let field else { return }
        // One line: everything centred as before. More: the text grows down from the top padding and the buttons stay at
        // the bottom, where they were.
        let base = bounds.height - Self.height
        let size = action.intrinsicContentSize
        action.frame = NSRect(x: bounds.width - 11 - size.width, y: base + ((Self.height - size.height) / 2).rounded(), width: size.width, height: size.height)
        if let extra {
            let other = extra.intrinsicContentSize
            extra.frame = NSRect(x: action.frame.minX - 6 - other.width, y: base + ((Self.height - other.height) / 2).rounded(), width: other.width, height: other.height)
        }
        field.frame = NSRect(x: 15 - 2, y: ((Self.height - Self.natural) / 2).rounded(), width: max(0, buttonsEdge(width: bounds.width) - 8 - 13),
                             height: textHeight(width: bounds.width))
    }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowOffset = NSSize(width: 0, height: -1); shadow.shadowBlurRadius = 3
        shadow.shadowColor = AssistantStyle.shadow; shadow.set()
        AssistantStyle.white.setFill(); NSBezierPath(continuousRect: bounds, radius: 12).fill()
        NSGraphicsContext.restoreGraphicsState()
        let border = NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 11.5)
        AssistantStyle.field.setStroke(); border.lineWidth = 1; border.stroke()
    }
}

/// «Claude Code en tu Mac · tareas, calendario y actividad · ver qué se envía», 11 px `--text-2`, centred; the last
/// words are a link that unfolds what Claude receives.
final class FooterLine: FlippedView {
    static let text = "Claude Code en tu Mac · tareas, calendario y actividad · "
    let link = AssistantButton("ver qué se envía", kind: .link, accessibility: "Qué recibe Claude")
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

/// «Qué recibe Claude» unfolded: `--hover`, radius 10.
final class DisclosurePanel: FlippedView {
    override func draw(_ dirtyRect: NSRect) {
        AssistantStyle.soft.setFill(); NSBezierPath(continuousRect: bounds, radius: 10).fill()
    }
}

/// The panel's header (ClaudePanel): 44 px, spark 16 and «Claude» 13/650 from x 16, the two icon buttons at the right
/// (padding 10, gap 8), 1 px `--hair` under it.
final class PanelHeader: FlippedView {
    static let height: CGFloat = 72
    let history = PanelIconButton(.history, label: "Conversaciones anteriores")
    let compose = PanelIconButton(.squarePen, label: "Nueva conversación")
    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(history); addSubview(compose)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        compose.frame = NSRect(x: bounds.width - 20 - 28, y: 27, width: 28, height: 28)
        history.frame = NSRect(x: compose.frame.minX - 8 - 28, y: 27, width: 28, height: 28)
    }
    override func draw(_ dirtyRect: NSRect) {
        // The card's title, as large as the tasks' and the calendar's.
        ClaudeSpark.draw(in: NSRect(x: 24, y: 29, width: 24, height: 24))
        let font = AssistantStyle.font(26, .bold)
        let natural = font.ascender - font.descender + font.leading
        ("Claude" as NSString).draw(at: NSPoint(x: 56, y: (41 - natural / 2).rounded()),
                                    withAttributes: [.font: font, .foregroundColor: AssistantStyle.foreground])
    }
}

/// A 28 × 28 icon button of the header: radius 7, 16 px lucide icon in `--text-2`, `--hover` while pressed.
final class PanelIconButton: NSButton {
    let icon: ThemeIcon
    var handler: () -> Void = {}
    private(set) var feedback: ControlFeedback!
    init(_ icon: ThemeIcon, label: String) {
        self.icon = icon
        super.init(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
        feedback = ControlFeedback(self)
        title = ""; isBordered = false; focusRingType = .none; toolTip = label
        target = self; action = #selector(invoke)
        setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { handler() }
    override func mouseDown(with event: NSEvent) { feedback.press(true); super.mouseDown(with: event); feedback.press(false) }
    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 28, height: 28) }
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(continuousRect: bounds, radius: 7)
        feedback.fill(shape)
        icon.draw(in: NSRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2, width: 16, height: 16), color: feedback.blend(AssistantStyle.muted, AssistantStyle.foreground))
        if window?.firstResponder === self {
            AssistantStyle.link.setStroke(); let ring = NSBezierPath(continuousRect: bounds.insetBy(dx: 1, dy: 1), radius: 6)
            ring.lineWidth = 2; ring.stroke()
        }
    }
}

/// «Ha mirado tu actividad de la semana»: 11 px `--text-2` after a 12 px search icon, gap 6 (one line box of 16.5).
final class ToolLine: FlippedView {
    let text: String
    init(_ text: String, width: CGFloat) {
        self.text = text
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 16.5))
        setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel(text)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        ThemeIcon.search.draw(in: NSRect(x: 0, y: 2.25, width: 12, height: 12), color: AssistantStyle.muted)
        let font = AssistantStyle.font(11), natural = font.ascender - font.descender + font.leading
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(with: NSRect(x: 18, y: (bounds.height - natural) / 2, width: bounds.width - 18, height: natural + 1),
                                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: [.font: font, .foregroundColor: AssistantStyle.muted, .paragraphStyle: style])
    }
}

/// ClaudeVacio: spark 32, «Pregúntale lo que quieras» 17/650, the explanation 13 px `--text-2` (max 320, line 1.5)
/// and the chips (max 340, gap 6, margin-top 6), stacked with gap 14 and centred.
final class EmptyState: FlippedView {
    static let explanation = "Ve tus tareas, tu calendario y lo que has hecho. Antes de cambiar algo te enseña la lista para que la apruebes."
    let chips: [AssistantButton]
    private let titleBlock: TextBlock
    private var textBlock: TextBlock
    private var statusBlock: TextBlock?
    private let status: String?
    private var row: WrapRow?
    init(starters: [AssistantStarter], status: String?, choose: @escaping (AssistantStarter) -> Void) {
        chips = starters.map { starter in
            let chip = AssistantButton(starter.title, kind: .chip) { choose(starter) }
            chip.dot = starter.dot
            return chip
        }
        self.status = status
        titleBlock = TextBlock("Pregúntale lo que quieras", size: 17, lineHeight: 21, weight: NSFont.Weight(rawValue: 0.35), alignment: .center, width: 320)
        textBlock = TextBlock(Self.explanation, size: 13, lineHeight: 19.5, color: AssistantStyle.muted, alignment: .center, width: 320)
        super.init(frame: .zero)
        addSubview(titleBlock); addSubview(textBlock)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    func layout(width: CGFloat) {
        let textWidth = min(320, width), chipWidth = min(340, width)
        textBlock.removeFromSuperview()
        textBlock = TextBlock(Self.explanation, size: 13, lineHeight: 19.5, color: AssistantStyle.muted, alignment: .center, width: textWidth)
        addSubview(textBlock)
        let full = max(textWidth, chipWidth)
        var y: CGFloat = 32 + 14
        titleBlock.frame = NSRect(x: ((full - 320) / 2).rounded(), y: y, width: 320, height: titleBlock.frame.height)
        y = titleBlock.frame.maxY + 14
        textBlock.frame.origin = NSPoint(x: ((full - textWidth) / 2).rounded(), y: y)
        y = textBlock.frame.maxY
        statusBlock?.removeFromSuperview(); statusBlock = nil
        if let status {
            let block = TextBlock(status, size: 12, lineHeight: 18, color: AssistantStyle.error, alignment: .center, width: textWidth)
            block.frame.origin = NSPoint(x: ((full - textWidth) / 2).rounded(), y: y + 14)
            addSubview(block); statusBlock = block; y = block.frame.maxY
        }
        row?.removeFromSuperview(); row = nil
        if !chips.isEmpty {
            let wrap = WrapRow(chips, width: chipWidth); wrap.centered = true
            wrap.frame = NSRect(x: ((full - chipWidth) / 2).rounded(), y: y + 14 + 6, width: chipWidth, height: wrap.height)
            addSubview(wrap); row = wrap; y = wrap.frame.maxY
        }
        frame.size = NSSize(width: full, height: ceil(y))
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        ClaudeSpark.draw(in: NSRect(x: ((bounds.width - 32) / 2).rounded(), y: 0, width: 32, height: 32))
    }
}
