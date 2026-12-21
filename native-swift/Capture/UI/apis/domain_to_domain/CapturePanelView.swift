import AppKit

/// The ⌘K / ⌥Space panel, as the editors' card: the title, a project chip (with its logo) and a priority chip, and
/// «Guardar ↵». Only the title is typed; the project is picked from its menu (⇥ moves through them) and stays for
/// the next task; the priority (⌘1–4) is per task. «/» searches, «bloque …» and «… cada día 8:00» still make a
/// block or a routine, shown as rows. Colours follow the effective appearance.
public final class CapturePanelView: NSView, NSTextFieldDelegate {
    public var context: CaptureContext {
        didSet {
            // A pick whose list is no longer offered (its tasks are gone) falls back to «Sin proyecto».
            if let chosen = chosenProject, !context.projects.contains(where: { $0.name == chosen.name && context.targets(of: $0).contains(chosen) }) {
                chosenProject = nil
            } else { refresh() }
        }
    }
    public var rows: [CaptureRow] { didSet { index = CaptureIndex(rows); refresh() } }

    public var onCreateTask: (CaptureTask) -> Void = { _ in }
    public var onCreateRoutine: (RoutineDraft) -> Void = { _ in }
    public var onCreateBlock: (CaptureBlock) -> Void = { _ in }
    public var onOpenResult: (CaptureRow) -> Void = { _ in }
    public var onDismiss: () -> Void = {}
    /// Project logos by project name (read by the coordinator; never bundled).
    public var projectImages: [String: NSImage] = [:] { didSet { refresh() } }
    /// Where a new task goes when the text names no «#project»: kept until changed, also across openings; nil is
    /// «Sin proyecto», the default list.
    public var chosenProject: CaptureProject? { didSet { refresh() } }
    /// 1…3, nil for none; cleared after each task.
    public var chosenPriority: Int? { didSet { refresh() } }
    public var onHeightChange: (CGFloat) -> Void = { _ in }
    public private(set) var preferredHeight: CGFloat = 0
    /// Shows a chip's menu; tests replace it, since a real menu runs its own loop.
    var presentMenu: (NSMenu, NSView) -> Void = { menu, chip in
        menu.popUp(positioning: nil, at: NSPoint(x: chip.frame.minX, y: chip.frame.maxY + 6), in: chip.superview)
    }

    public var text: String {
        get { field.stringValue }
        set { field.stringValue = newValue; refresh() }
    }

    let field = CaptureField()
    let chipsView = CaptureChipsView()
    let projectChip = CaptureChipButton(label: "Proyecto")
    let priorityChip = CaptureChipButton(label: "Prioridad")
    let saveButton = CaptureSaveButton()
    let resultsLabel = CaptureLabel("Tareas", font: CaptureStyle.detailFont)
    let footer = CaptureLabel("", font: CaptureStyle.detailFont)
    private(set) var lines: [CaptureLine] = []
    private(set) var selection: Int?
    private(set) var rowViews: [CaptureRowView] = []
    private(set) var parse: CaptureParse?
    /// The task ⏎ or «Guardar» creates now; nil while there is nothing to save.
    private(set) var task: CaptureTask?
    private var divider: CGFloat?
    private var index: CaptureIndex
    var style: CaptureStyle { CaptureStyle(dark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua) }

    static let inset: CGFloat = 20, fieldTop: CGFloat = 18, fieldHeight: CGFloat = 30, footerHeight: CGFloat = 16
    static let listPadding: CGFloat = 6, sectionHeight: CGFloat = 24
    static let noProject = "Sin proyecto"

    public init(width: CGFloat = 640, context: CaptureContext, rows: [CaptureRow] = []) {
        self.context = context; self.rows = rows; index = CaptureIndex(rows)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 200))
        field.delegate = self
        field.setAccessibilityLabel("Título de la tarea, o / para buscar")
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Nueva tarea")
        for view in [field, chipsView, projectChip, priorityChip, saveButton, resultsLabel, footer] as [NSView] { addSubview(view) }
        projectChip.press = { [weak self] in self?.showProjectMenu() }
        priorityChip.press = { [weak self] in self?.showPriorityMenu() }
        saveButton.press = { [weak self] in self?.save() }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    override public var isFlipped: Bool { true }

    public func focusField() { window?.makeFirstResponder(field) }

    /// Clears the title and the priority; the project stays.
    public func reset() { field.stringValue = ""; chosenPriority = nil }

    // MARK: Keyboard

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): move(1); return true
        case #selector(NSResponder.moveUp(_:)): move(-1); return true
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

    /// ⌘1–⌘3 set the priority, ⌘4 clears it.
    override public func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard showsControls, flags == .command, let key = event.charactersIgnoringModifiers, let value = Int(key), (1...4).contains(value) else {
            return super.performKeyEquivalent(with: event)
        }
        chosenPriority = value == 4 ? nil : value
        return true
    }

    public func controlTextDidChange(_ notification: Notification) { refresh() }

    func move(_ step: Int) {
        let selectable = lines.indices.filter { lines[$0].selectable }
        guard let current = selection, let position = selectable.firstIndex(of: current) else { return }
        select(selectable[max(0, min(selectable.count - 1, position + step))])
    }

    /// ⏎: a «#» suggestion completes; otherwise the task is saved, or the selected row (search, routine, block) runs.
    func confirm() {
        if let selection, case .pickProject = lines[selection].action { perform(lines[selection]); return }
        if task != nil { save(); return }
        if let selection { perform(lines[selection]) }
    }

    func save() {
        guard let task else { return }
        onCreateTask(task)
        reset(); onDismiss()
    }

    func perform(_ line: CaptureLine) {
        switch line.action {
        case let .createTask(task): onCreateTask(task)
        case let .createRoutine(draft): onCreateRoutine(draft)
        case let .createBlock(block): onCreateBlock(block)
        case let .open(row): onOpenResult(row)
        case let .pickProject(project): complete(project); return
        case .problem: return
        }
        reset(); onDismiss()
    }

    // MARK: Project and priority

    /// Whether the chips show: while writing a task (or before writing anything), not for routines, blocks or search.
    var showsControls: Bool {
        guard !lines.contains(where: { if case .pickProject = $0.action { true } else { false } }) else { return false }
        switch parse?.intent {
        case .createTask?, nil: return true
        case .none?: return parse?.problem == nil || parse?.problem == "Falta el título de la tarea"
        default: return false
        }
    }

    /// A project picked from the menu or with ⇥; a typed «#tag» gives way to it.
    func choose(_ project: CaptureProject?) {
        if typedProject != nil, let hash = Self.tagRange(field.stringValue) {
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

    /// The «#…» the parser recognised, which wins over the menu.
    var typedProject: CaptureProject? {
        guard let parse, let project = parse.details.lazy.compactMap({ if case let .project(p) = $0 { p } else { nil } }).first else { return nil }
        return project
    }
    var effectiveProject: CaptureProject? { typedProject ?? chosenProject }

    /// Where a project's tasks are saved, in one word («Todoist», «Notion»).
    func destinationName(_ project: CaptureProject?) -> String {
        let label = project?.destination.label ?? context.defaultDestination.label
        return label.components(separatedBy: " · ").first ?? label
    }

    /// «Sin proyecto» and the projects, each with its logo and, on the right, where it is saved.
    func projectMenu() -> NSMenu {
        let menu = NSMenu(title: "Proyecto"); menu.autoenablesItems = false
        let style = self.style, current = effectiveProject?.name
        let tab = NSMutableParagraphStyle(); tab.tabStops = [NSTextTab(textAlignment: .right, location: 260)]
        for (offset, project) in ([nil] + context.projects).enumerated() {
            let name = project?.name ?? Self.noProject
            let item = NSMenuItem(title: name, action: #selector(pickProjectItem(_:)), keyEquivalent: "")
            item.target = self; item.tag = offset
            item.state = name == (current ?? Self.noProject) ? .on : .off
            item.image = style.logo(project.flatMap { projectImages[$0.name] }, name: project == nil ? "" : name, size: 18)
            let title = NSMutableAttributedString(string: name, attributes: [.font: CaptureStyle.rowFont, .paragraphStyle: tab])
            title.append(NSAttributedString(string: "\t" + destinationName(project),
                                            attributes: [.font: CaptureStyle.detailFont, .foregroundColor: CaptureStyle.menuSecondary, .paragraphStyle: tab]))
            item.attributedTitle = title
            menu.addItem(item)
        }
        return menu
    }

    /// Priority 1–3 and «Sin prioridad», with ⌘1–⌘4.
    func priorityMenu() -> NSMenu {
        let menu = NSMenu(title: "Prioridad"); menu.autoenablesItems = false
        for value in 1...4 {
            let item = NSMenuItem(title: value == 4 ? "Sin prioridad" : "Prioridad \(value)", action: #selector(pickPriorityItem(_:)), keyEquivalent: "\(value)")
            item.keyEquivalentModifierMask = .command
            item.target = self; item.tag = value
            item.state = (chosenPriority ?? 4) == value ? .on : .off
            item.image = style.flag(value)
            menu.addItem(item)
        }
        return menu
    }

    func showProjectMenu() { presentMenu(projectMenu(), projectChip) }
    func showPriorityMenu() { presentMenu(priorityMenu(), priorityChip) }

    @objc func pickProjectItem(_ item: NSMenuItem) { choose(item.tag == 0 ? nil : context.projects[item.tag - 1]) }
    @objc func pickPriorityItem(_ item: NSMenuItem) { chosenPriority = item.tag == 4 ? nil : item.tag; focusIfNeeded() }

    private func focusIfNeeded() { if field.currentEditor() == nil { focusField() } }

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
        let text = field.stringValue
        var parse = CaptureParser.parse(text, context: context)
        task = nil
        if case let .createTask(parsed) = parse.intent {
            // The title is what was typed: no dates or durations are read out of it; only a recognised «#tag» leaves.
            var title = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if parsed.project != nil, let tag = Self.tagRange(title) { title.removeSubrange(tag); title = title.trimmingCharacters(in: .whitespaces) }
            let project = parsed.project ?? chosenProject
            let made = CaptureTask(title: title, project: project, destination: project?.destination ?? context.defaultDestination, priority: chosenPriority)
            parse.intent = .createTask(made)
            task = title.isEmpty ? nil : made
        }
        self.parse = parse
        lines = CapturePresentation.lines(text: text, parse: parse, index: index, projects: context.projects)
        if case .createTask = parse.intent, !lines.contains(where: { if case .pickProject = $0.action { true } else { false } }) { lines = [] }
        let isTask: Bool = { if case .createTask = parse.intent { true } else { false } }()
        chipsView.chips = isTask ? [] : CapturePresentation.chips(parse.details.filter { switch $0 { case .project, .search: false; default: true } }, context: context)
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
        projectChip.icon = style.logo(project.flatMap { projectImages[$0.name] }, name: project?.name ?? "", size: CaptureChipButton.iconSize)
        projectChip.setAccessibilityLabel("Proyecto: \(projectChip.title), se guarda en \(destinationName(project))")
        priorityChip.title = chosenPriority.map { "P\($0)" } ?? "Prioridad"
        priorityChip.icon = style.flag(chosenPriority ?? 4); priorityChip.iconSize = 14
        priorityChip.setAccessibilityLabel(chosenPriority.map { "Prioridad \($0)" } ?? "Sin prioridad")
        saveButton.enabled = task != nil
        footer.text = showsControls ? "⇥ proyecto · ⌘1–4 prioridad · / busca · esc cerrar" : "↑↓ elegir · ↵ confirmar · esc cerrar"
        layoutContent()
    }

    override public func layout() { super.layout(); layoutContent() }

    override public func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refresh() }

    private func applyStyle() {
        let style = self.style
        field.textColor = style.foreground
        field.placeholderAttributedString = NSAttributedString(string: "¿Qué hay que hacer?",
                                                               attributes: [.font: CaptureStyle.fieldFont, .foregroundColor: style.faint])
        for row in rowViews { row.style = style }
        for label in [resultsLabel, footer] { label.style = style }
        for chip in [projectChip, priorityChip] { chip.style = style }
        saveButton.style = style
        chipsView.style = style; needsDisplay = true
    }

    private func layoutContent() {
        applyStyle()
        let width = bounds.width, inset = Self.inset
        field.frame = NSRect(x: inset + 4, y: Self.fieldTop, width: width - 2 * inset - 8, height: Self.fieldHeight)
        var y = Self.fieldTop + Self.fieldHeight + 14
        let controls = showsControls
        for view in [projectChip, priorityChip, saveButton] as [NSView] { view.isHidden = !controls }
        if controls {
            let save = saveButton.width
            saveButton.frame = NSRect(x: width - inset - save, y: y, width: save, height: CaptureSaveButton.height)
            let room = saveButton.frame.minX - inset - 12
            let priority = min(priorityChip.width, room / 2)
            let project = min(projectChip.width, room - priority - 6)
            projectChip.frame = NSRect(x: inset, y: y, width: project, height: CaptureChipButton.height)
            priorityChip.frame = NSRect(x: projectChip.frame.maxX + 6, y: y, width: priority, height: CaptureChipButton.height)
            y += CaptureChipButton.height
        }
        chipsView.isHidden = chipsView.chips.isEmpty
        if !chipsView.isHidden { chipsView.frame = NSRect(x: inset - 16, y: y - 8, width: width - 2 * inset + 32, height: CaptureChipsView.height); y += CaptureChipsView.height - 8 }
        divider = nil
        if !lines.isEmpty {
            y += 10; divider = y; y += 1 + Self.listPadding
            resultsLabel.isHidden = true
            for (offset, line) in lines.enumerated() {
                if line.firstResult && offset > 0 {
                    resultsLabel.isHidden = false
                    resultsLabel.frame = NSRect(x: 18, y: y, width: width - 36, height: Self.sectionHeight); y += Self.sectionHeight
                }
                rowViews[offset].frame = NSRect(x: 0, y: y, width: width, height: CaptureRowView.height); y += CaptureRowView.height
            }
        }
        if !lines.contains(where: { $0.firstResult }) || lines.first?.firstResult == true { resultsLabel.isHidden = true }
        footer.frame = NSRect(x: inset + 4, y: y + 12, width: width - 2 * inset - 8, height: Self.footerHeight)
        y += 12 + Self.footerHeight + 14
        if y != preferredHeight { preferredHeight = y; onHeightChange(y) }
        needsDisplay = true
    }

    override public func draw(_ dirtyRect: NSRect) {
        let style = self.style
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: CaptureStyle.cardRadius, yRadius: CaptureStyle.cardRadius)
        style.background.setFill(); card.fill()
        style.line.setStroke(); card.lineWidth = 1; card.stroke()
        if let divider { style.line.setFill(); NSRect(x: 0, y: divider, width: bounds.width, height: 1).fill() }
    }
}

/// Borderless field whose editor the panel drives with the keyboard.
final class CaptureField: NSTextField {
    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false; isBezeled = false; drawsBackground = false; focusRingType = .none
        font = CaptureStyle.fieldFont; usesSingleLineMode = true; lineBreakMode = .byTruncatingHead
        cell?.isScrollable = true; cell?.wraps = false
    }
    required init?(coder: NSCoder) { fatalError() }
}
