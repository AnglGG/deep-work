import AppKit

/// What is written and not saved yet. A click somewhere else, or the app closed, does not take it away: only saving it or esc.
public struct CaptureDraft: Codable, Equatable {
    public var text: String, priority: Int?, url: String?, linkTitle: String?
}

/// How the field listens: `start` ends when he has finished, with what went wrong, if anything.
public struct CaptureListening {
    public var start: @MainActor (@escaping @MainActor (String) -> Void) async -> String?, stop: @MainActor () -> Void
    public init(start: @escaping @MainActor (@escaping @MainActor (String) -> Void) async -> String?, stop: @escaping @MainActor () -> Void) { self.start = start; self.stop = stop }
}

/// The ⌘K / ⌥Space panel: one field. What is understood in it (a day, an hour, a birthday, «#project») lights up as it is
/// typed, and the line under it says where it will go before saving. The project is also picked from its chip (⇥ moves
/// through them) and stays for the next one; the priority (⌘1–4) is per task. «/» (or ⌘F) searches
/// the open tasks, the blocks and the events.
public final class CapturePanelView: NSView, NSTextFieldDelegate {
    public var context: CaptureContext {
        didSet {
            found = nil
            // A pick whose list is no longer offered (its tasks are gone) falls back to «Sin proyecto».
            if let chosen = chosenProject, !context.projects.contains(where: { $0.name == chosen.name && context.targets(of: $0).contains(chosen) }) {
                chosenProject = nil
            } else { refresh() }
        }
    }
    public var rows: [CaptureRow] { didSet { index = CaptureIndex(rows); refresh() } }
    /// The blocks and events to search, asked for once per opening and only when something is searched.
    public var onBlocks: () -> [CaptureRow] = { [] }

    public var onCreateTask: (CaptureTask) -> Void = { _ in }
    public var onCreateBlock: (CaptureBlock) -> Void = { _ in }
    public var onCreateBirthday: (CaptureBirthday) -> Void = { _ in }
    public var onOpenResult: (CaptureRow) -> Void = { _ in }
    /// Whether what is written says several things, or is for something of the calendar: it goes whole to `onSay`, and is put in its places apart.
    public var reads: (String) -> Bool = { _ in false }
    public var onSay: (String) -> Void = { _ in }
    /// nil: no microphone.
    public var onListen: CaptureListening? { didSet { micButton.isHidden = onListen == nil; refresh() } }
    private(set) var listening = false
    public var onDismiss: () -> Void = {}
    /// At each change; nil: there is nothing written.
    public var onDraft: (CaptureDraft?) -> Void = { _ in }
    /// Why that cannot be saved right now; what is written stays.
    public var unready: (CaptureIntent) -> String? = { _ in nil }
    /// Project logos by project name (read by the coordinator; never bundled).
    public var projectImages: [String: NSImage] = [:] { didSet { refresh() } }
    /// Where a new task goes when the text names no «#project»: kept until changed, also across openings; nil is
    /// «Sin proyecto», the default list.
    public var chosenProject: CaptureProject? { didSet { refresh() } }
    /// 1…3, nil for none; cleared after each task.
    public var chosenPriority: Int? { didSet { refresh() } }
    /// What was in front when the panel opened: it goes with the task or the block unless it is taken off (✕ or ⌘L).
    public var link: CaptureLink? { didSet { if link != oldValue { refresh() } } }
    public var onHeightChange: (CGFloat) -> Void = { _ in }
    public private(set) var preferredHeight: CGFloat = 0

    public var text: String {
        get { field.stringValue }
        set { field.stringValue = newValue; refresh() }
    }

    let field = CaptureField()
    let outcomeView = CaptureOutcomeView()
    let projectChip = EditorChip(noProject, label: "Proyecto")
    let priorityChip = EditorChip("Prioridad", mark: .flag(priority: 4), label: "Prioridad")
    lazy var saveButton = SystemButton("Guardar") { [weak self] in self?.save() }.prominent()
    lazy var micButton = CaptureMic { [weak self] in self?.listen() }
    lazy var linkChip = CaptureLinkChip { [weak self] in self?.removeLink() }
    let footer = CaptureLabel("", font: CaptureStyle.detailFont)
    private(set) var lines: [CaptureLine] = []
    private(set) var selection: Int?
    private(set) var rowViews: [CaptureRowView] = []
    private(set) var parse: CaptureParse
    private var divider: CGFloat?
    private var index: CaptureIndex
    private var found: CaptureIndex?
    var style: CaptureStyle { CaptureStyle() }

    static let inset: CGFloat = 26, fieldTop: CGFloat = 24, fieldHeight: CGFloat = 36, footerHeight: CGFloat = 16
    static let listPadding: CGFloat = 6
    static let noProject = "Sin proyecto"

    public init(width: CGFloat = 600, context: CaptureContext, rows: [CaptureRow] = []) {
        self.context = context; self.rows = rows; index = CaptureIndex(rows)
        parse = CaptureParser.parse("", context: context)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 200))
        field.delegate = self
        field.setAccessibilityLabel("Qué hay que hacer, o / para buscar")
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Apuntar")
        for view in [field, outcomeView, projectChip, priorityChip, linkChip, saveButton, micButton, footer] as [NSView] { addSubview(view) }
        micButton.isHidden = true
        projectChip.items = { [weak self] in self?.projectItems() ?? [] }
        priorityChip.items = { [weak self] in self?.priorityItems() ?? [] }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    override public var isFlipped: Bool { true }

    public func focusField() { window?.makeFirstResponder(field) }

    /// What he says is written in the field as if he typed it, after what there was; over, it waits there for ↵, as what is typed. Pressed again, it is over.
    public func listen() {
        guard let onListen else { return }
        guard !listening else { onListen.stop(); return }
        let before = text.hasPrefix("/") ? "" : text.trimmingCharacters(in: .whitespaces)
        listening = true; micButton.on = true; footer.text = "Te escucho…"; focusField()
        Task { [weak self] in
            let why = await onListen.start { heard in
                guard let self, self.listening else { return }
                self.text = before.isEmpty ? heard : before + " " + heard; self.goOn()
            }
            guard let self else { return }
            listening = false; micButton.on = false; refresh()
            if let why { footer.text = why; NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: why]) }
        }
    }
    /// Clears the title, the priority and the link; the project stays.
    public func reset() { old = false; field.stringValue = ""; found = nil; link = nil; chosenPriority = nil }

    private var told: CaptureDraft?
    /// Set apart while something is searched for.
    private var aside: CaptureDraft?
    public var draft: CaptureDraft? {
        get {
            let text = field.stringValue
            guard !text.hasPrefix("/"), !text.trimmingCharacters(in: .whitespaces).isEmpty else { return aside }
            return CaptureDraft(text: text, priority: chosenPriority, url: link?.url, linkTitle: link?.title)
        }
        set {
            field.stringValue = newValue?.text ?? ""; link = newValue.flatMap { new in new.url.map { CaptureLink(url: $0, title: new.linkTitle ?? "") } }
            old = newValue != nil; chosenPriority = newValue?.priority
        }
    }
    /// Without the keyboard any more: what is written waits for the next time; a search does not.
    func leave() {
        if let back = aside { aside = nil; found = nil; draft = back } else if draft == nil { reset() } else { old = true }
    }
    /// The cursor after what is written, so the next key goes on with it instead of replacing it.
    func goOn() { field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0) }
    /// To search from nothing, with what was written set apart.
    public func searchApart() { if let now = draft { aside = now; field.stringValue = ""; link = nil; chosenPriority = nil } }

    /// ⌘F: «/» before what is written, with the cursor after it.
    public func search() {
        // Looked for before it is written down: it is set apart as it was, and it is there again when the «/» goes.
        if !text.hasPrefix("/") { if let now = draft { aside = now }; text = "/" + text }
        field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
    }
    private func blocks() -> CaptureIndex {
        let index = found ?? CaptureIndex(onBlocks())
        found = index
        return index
    }
    private func removeLink() {
        link = nil
        if field.currentEditor() == nil { focusField() }
    }

    // MARK: Keyboard

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
            // With no list under it, a long title's own lines.
            if lines.isEmpty, titleLines > 1 { return false }
            move(selector == #selector(NSResponder.moveDown(_:)) ? 1 : -1); return true
        case #selector(NSResponder.insertNewline(_:)): confirm(); return true
        case #selector(NSResponder.insertTab(_:)):
            if let selection, case .pickProject = lines[selection].action { confirm(); return true }
            if showsControls { cycleProject(1); return true }
            return false
        case #selector(NSResponder.insertBacktab(_:)):
            if showsControls { cycleProject(-1); return true }
            return false
        case #selector(NSResponder.cancelOperation(_:)): reset(); onDismiss(); return true
        default: return false
        }
    }

    /// ⌘1–⌘3 set the priority, ⌘4 clears it; ⌘L takes the link off; ⌘F searches.
    override public func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if showsLink, flags == .command, event.charactersIgnoringModifiers?.lowercased() == "l" { removeLink(); return true }
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "f" { search(); return true }
        guard showsControls, flags == .command, let key = event.charactersIgnoringModifiers, let value = Int(key), (1...4).contains(value) else {
            return super.performKeyEquivalent(with: event)
        }
        chosenPriority = value == 4 ? nil : value
        return true
    }

    public func controlTextDidChange(_ notification: Notification) {
        if let back = aside, !text.hasPrefix("/") { aside = nil; if text.isEmpty { draft = back; goOn(); return } }
        // Emptied by hand, what follows is something else: it does not take the page nor the priority of the old one.
        if old, text.isEmpty { reset() }
        refresh()
    }
    /// What is written is of another time.
    private var old = false

    func move(_ step: Int) {
        let selectable = lines.indices.filter { lines[$0].selectable }
        guard let current = selection, let position = selectable.firstIndex(of: current) else { return }
        select(selectable[max(0, min(selectable.count - 1, position + step))])
    }

    /// ⏎: the selected row (a «#» suggestion, a result) or what the text says.
    func confirm() { if let selection { perform(lines[selection]) } else { save() } }

    func save() {
        if listening { onListen?.stop() }
        // Read whole: what it takes to understand it is not waited for here. A page or a project of its own is for one thing only.
        if canSave, link == nil, chosenProject == nil, parse.project == nil, chosenPriority == nil, reads(text) {
            let whole = text.trimmingCharacters(in: .whitespacesAndNewlines); reset(); onDismiss(); onSay(whole); return
        }
        if let why = unready(parse.intent) { footer.text = why; NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: why]); return }
        switch parse.intent {
        case var .createTask(task): task.priority = chosenPriority; task.link = link; onCreateTask(task)
        case var .createBlock(block): block.link = link; onCreateBlock(block)
        case let .createBirthday(birthday): onCreateBirthday(birthday)
        case .none, .search: return
        }
        reset(); onDismiss()
    }

    func perform(_ line: CaptureLine) {
        switch line.action {
        case let .pickProject(project): complete(project)
        // First: opening it takes the keyboard, and what was set apart must not be emptied with the search.
        case let .open(row): leave(); onOpenResult(row); onDismiss()
        case .nothing: break
        }
    }

    // MARK: Project and priority

    /// Whether the chips show: not while picking a «#» nor searching.
    var showsControls: Bool { if case .search = parse.intent { false } else { lines.isEmpty && !field.stringValue.hasPrefix("/") } }
    private var canSave: Bool { switch parse.intent { case .none, .search: false; default: true } }
    /// Only tasks have a project and a priority.
    private var isTask: Bool { switch parse.intent { case .createBlock, .createBirthday: false; default: true } }

    /// A birthday has nowhere to keep it.
    private var showsLink: Bool { if case .createBirthday = parse.intent { false } else { showsControls && link != nil } }

    /// A project picked from the menu or with ⇥; a typed «#tag» gives way to it.
    func choose(_ project: CaptureProject?) {
        if parse.project != nil, let hash = Self.tagRange(field.stringValue) {
            field.stringValue = String(field.stringValue[..<hash.lowerBound]).trimmingCharacters(in: .whitespaces)
                + String(field.stringValue[hash.upperBound...])
        }
        chosenProject = project
        if field.currentEditor() == nil { focusField() }
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
    }

    /// ⇥ / ⇧⇥: the next or previous project, «Sin proyecto» included.
    func cycleProject(_ step: Int) {
        let all: [CaptureProject?] = [nil] + context.projects
        let current = all.firstIndex { $0?.name == effectiveProject?.name } ?? 0
        choose(all[(current + step + all.count) % all.count])
    }

    /// The «#…» in the text wins over the chip.
    var effectiveProject: CaptureProject? { parse.project ?? chosenProject }

    /// Where a project's tasks are saved, in one word («Todoist», «Notion»).
    func destinationName(_ project: CaptureProject?) -> String {
        let label = project?.destination.label ?? context.defaultDestination.label
        return label.components(separatedBy: " · ").first ?? label
    }

    /// A project's mark: its logo picture, else its initial on a grey square; none for «Sin proyecto».
    func mark(_ project: CaptureProject?) -> EditorChip.Mark {
        guard let project else { return .none }
        if let image = projectImages[project.name] { return .picture(image) }
        return .logo(EditorTokens.muted, String(project.name.prefix(1)).uppercased())
    }

    /// The project chip's menu: «Sin proyecto» and the projects, each with its logo and, in grey, where it is saved.
    func projectItems() -> [EditorChip.Item] {
        let current = effectiveProject?.name
        return ([nil] + context.projects).map { project in
            EditorChip.Item(project?.name ?? Self.noProject, detail: destinationName(project), on: project?.name == current,
                            mark: mark(project)) { [weak self] in self?.choose(project) }
        }
    }

    /// The priority chip's menu: priority 1–3 and «Sin prioridad», with ⌘1–⌘4.
    func priorityItems() -> [EditorChip.Item] {
        (1...4).map { value in
            EditorChip.Item(value == 4 ? "Sin prioridad" : "Prioridad \(value)", key: "\(value)", on: (chosenPriority ?? 4) == value,
                            mark: .flag(priority: value)) { [weak self] in
                self?.chosenPriority = value == 4 ? nil : value
                if self?.field.currentEditor() == nil { self?.focusField() }
            }
        }
    }

    /// The recognised «#tag» in `text` (with the space before it).
    static func tagRange(_ text: String) -> Range<String.Index>? {
        text.range(of: "\\s*#[\\p{L}\\p{N}_-]+", options: .regularExpression)
    }

    /// Replaces the «#…» being typed with the project's tag and a space, so the next word is the task again.
    func complete(_ project: CaptureProject) {
        let text = field.stringValue
        guard let hash = text.range(of: "#", options: .backwards) else { return }
        field.stringValue = String(text[..<hash.lowerBound]) + "#" + project.tag + " "
        refresh()
        if let editor = field.currentEditor() { editor.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0) }
    }

    private func select(_ index: Int?) {
        selection = index
        for (offset, view) in rowViews.enumerated() { view.selected = offset == index }
    }

    // MARK: Content and layout

    func refresh() {
        parse = CaptureParser.parse(field.stringValue, context: context, project: chosenProject)
        lines = CapturePresentation.lines(text: field.stringValue, parse: parse, index: index, blocks: blocks, context: context)
        outcomeView.outcome = CapturePresentation.outcome(parse, context: context)
        if canSave, link == nil, chosenProject == nil, parse.project == nil, chosenPriority == nil, reads(text) { outcomeView.outcome = CaptureOutcome(place: "Cada cosa a su sitio", detail: "Lo separo al guardarlo", tint: .day) }
        while rowViews.count < lines.count {
            let position = rowViews.count
            let row = CaptureRowView(line: lines[position]) { [weak self] in
                guard let self, position < self.lines.count else { return }
                self.select(position); self.perform(self.lines[position])
            }
            rowViews.append(row); addSubview(row)
        }
        for (offset, row) in rowViews.enumerated() {
            row.isHidden = offset >= lines.count
            if offset < lines.count { row.line = lines[offset] }
        }
        select(lines.firstIndex(where: \.selectable))
        let project = effectiveProject
        projectChip.title = project?.name ?? Self.noProject
        projectChip.mark = mark(project)
        projectChip.setAccessibilityLabel("Proyecto, se guarda en \(destinationName(project))")
        priorityChip.title = chosenPriority.map { "P\($0)" } ?? "Prioridad"
        priorityChip.mark = .flag(priority: chosenPriority ?? 4)
        projectChip.isEnabled = isTask; priorityChip.isEnabled = isTask
        saveButton.isEnabled = canSave
        linkChip.link = link
        footer.text = listening ? "Te escucho…" : showsControls ? (showsLink ? "⌘L quita el enlace" : "⌘F busca") : lines.isEmpty ? "Busca en tus tareas, bloques y citas" : "↑↓ elegir · ↵ confirmar · esc cerrar"
        layoutContent()
        light()
        let now = draft
        if now != told { told = now; onDraft(now) }
    }

    /// Lights up what was understood, in place: only colours change, never the text, its selection or its undo.
    private func light() {
        let style = self.style, tint = style.tint(outcomeView.outcome.tint == .none ? .day : outcomeView.outcome.tint)
        let base: [NSAttributedString.Key: Any] = [.font: CaptureStyle.fieldFont, .foregroundColor: style.foreground]
        func paint(_ text: NSMutableAttributedString) {
            let all = NSRange(location: 0, length: text.length)
            text.addAttributes(base, range: all)
            for range in parse.understood where NSMaxRange(range) <= text.length { text.addAttribute(.foregroundColor, value: tint, range: range) }
        }
        guard let editor = field.currentEditor() as? NSTextView, let storage = editor.textStorage else {
            let text = NSMutableAttributedString(string: field.stringValue); paint(text); field.attributedStringValue = text
            return
        }
        // An accent half typed («´») belongs to the input method until it is finished.
        guard !editor.hasMarkedText() else { return }
        storage.beginEditing(); paint(storage); storage.endEditing()
        editor.typingAttributes = base
    }

    override public func layout() { super.layout(); layoutContent() }

    override public func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refresh() }

    private func applyStyle() {
        let style = self.style
        field.textColor = style.foreground
        field.placeholderAttributedString = NSAttributedString(string: "¿Qué hay que hacer?",
                                                               attributes: [.font: CaptureStyle.fieldFont, .foregroundColor: style.faint])
        for row in rowViews { row.style = style }
        footer.style = style; outcomeView.style = style; needsDisplay = true
    }

    /// The lines the title takes: a long one goes on below, so its first words stay in sight. From five on, it scrolls.
    var titleLines: Int {
        let text = field.stringValue as NSString, room = NSSize(width: bounds.width - 2 * Self.inset - 8 - micRoom, height: .greatestFiniteMagnitude)
        let height = text.boundingRect(with: room, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: CaptureStyle.fieldFont]).height
        return max(1, min(4, Int((height / Self.fieldLine).rounded())))
    }
    private var micRoom: CGFloat { micButton.isHidden ? 0 : CaptureMic.side + 10 }
    private static let fieldLine = NSLayoutManager().defaultLineHeight(for: CaptureStyle.fieldFont)

    private func layoutContent() {
        applyStyle()
        let width = bounds.width, inset = Self.inset, tall = Self.fieldHeight + ceil(CGFloat(titleLines - 1) * Self.fieldLine)
        field.frame = NSRect(x: inset + 2, y: Self.fieldTop, width: width - 2 * inset - 4 - micRoom, height: tall)
        micButton.frame = NSRect(x: width - inset - CaptureMic.side, y: Self.fieldTop + (Self.fieldHeight - CaptureMic.side) / 2, width: CaptureMic.side, height: CaptureMic.side)
        var y = Self.fieldTop + tall
        let controls = showsControls
        for view in [outcomeView, projectChip, priorityChip, saveButton] as [NSView] { view.isHidden = !controls }
        linkChip.isHidden = !showsLink
        if controls {
            outcomeView.frame = NSRect(x: inset + 4, y: y + 8, width: width - 2 * inset - 8, height: 20)
            y += 8 + 20 + 20
            let height = EditorTokens.chipHeight, save = saveButton.intrinsicContentSize.width
            saveButton.frame = NSRect(x: width - inset - save, y: y, width: save, height: EditorTokens.buttonHeight)
            // A long project gives way before the link disappears: what goes with the task is always in sight.
            let room = saveButton.frame.minX - inset - EditorTokens.gap - (showsLink ? CaptureLinkChip.least + EditorTokens.chipGap : 0)
            let priority = min(priorityChip.intrinsicContentSize.width, room / 2)
            let project = min(projectChip.intrinsicContentSize.width, room - priority - EditorTokens.chipGap)
            projectChip.frame = NSRect(x: inset, y: y, width: project, height: height)
            priorityChip.frame = NSRect(x: projectChip.frame.maxX + EditorTokens.chipGap, y: y, width: priority, height: height)
            // In the room left on the same line: it arrives a moment later and moves nothing.
            let x = priorityChip.frame.maxX + EditorTokens.chipGap
            linkChip.frame = NSRect(x: x, y: y, width: max(CaptureLinkChip.least, min(linkChip.intrinsicContentSize.width, saveButton.frame.minX - EditorTokens.gap - x)), height: height)
            y += height
        }
        divider = nil
        if !lines.isEmpty {
            y += 10; divider = y; y += 1 + Self.listPadding
            for row in rowViews.prefix(lines.count) { row.frame = NSRect(x: 0, y: y, width: width, height: CaptureRowView.height); y += CaptureRowView.height }
        }
        footer.frame = NSRect(x: inset + 4, y: y + 12, width: width - 2 * inset - 8, height: Self.footerHeight)
        y += 12 + Self.footerHeight + 16
        if y != preferredHeight { preferredHeight = y; onHeightChange(y) }
        needsDisplay = true
    }

    /// Not on the panel's glass: it draws its own card (the checks' renders).
    var floats = true { didSet { needsDisplay = true } }
    override public func draw(_ dirtyRect: NSRect) {
        let style = self.style
        if floats { EditorTokens.drawCard(bounds) }
        if let divider { style.line.setFill(); NSRect(x: 0, y: divider, width: bounds.width, height: 1).fill() }
    }
}

/// Borderless field whose editor the panel drives with the keyboard. It wraps, but it is still one title: what is pasted
/// with several lines comes in as one.
final class CaptureField: NSTextField {
    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false; isBezeled = false; drawsBackground = false; focusRingType = .none
        font = CaptureStyle.fieldFont; usesSingleLineMode = false; lineBreakMode = .byWordWrapping
        cell?.isScrollable = false; cell?.wraps = true
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc(textView:shouldChangeTextInRange:replacementString:) func textView(_ editor: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        guard let text, text.rangeOfCharacter(from: .newlines) != nil else { return true }
        // Each break is one space, so a line pasted before a word does not join it; ⌥↵ alone writes nothing.
        if !text.allSatisfy(\.isWhitespace) {
            editor.insertText(text.replacingOccurrences(of: "\\h*+\\R\\s*", with: " ", options: .regularExpression), replacementRange: range)
        }
        return false
    }
}
