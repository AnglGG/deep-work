import AppKit

/// The AI's proposals as ProposalList.dc.html draws them: a dashed box with one row per change (checkbox, what it is
/// about, what changes), «Guardar N marcadas» / «Descartar», and one line saying exactly what is written where and
/// what does not change. Nothing is written here: «Guardar» hands the ticked items to `onSave`.
public final class ProposalList: NSView {
    public var onSave: ([ProposalItem]) -> Void = { _ in }
    /// The list grew or shrank (a tick folded a dependency, saving showed results): the host lays it out again.
    var onHeightChange: () -> Void = {}
    public var onDiscard: () -> Void = {}
    public var onUndo: () -> Void = {}
    /// Cierre: ids of the pending tasks ticked in «Pendiente de hoy».
    public var onMoveToTomorrow: ([String]) -> Void = { _ in }

    public private(set) var proposal: Proposal?
    public private(set) var checked: Set<String> = []
    public private(set) var pendingChecked: Set<String> = []
    /// What the last «Guardar» or «Pasar a mañana» handed over (proposal ids and pending task ids): results
    /// are shown only for these.
    public private(set) var sent: Set<String> = []
    public var saving: ProposalSaving = .editing { didSet { rebuild() } }
    /// Width the rows are built for; the composition or the composer sets it.
    public var width: CGFloat = 360 { didSet { if width != oldValue { rebuild() } } }

    var wording: ProposalWording?
    private(set) var buttons: [String: AssistantButton] = [:]
    private(set) var checks: [String: AssistantCheck] = [:]
    private(set) var texts: [String] = []
    /// The verb of the main button: «Guardar» (calendar plans), «Aplicar» (Bandeja).
    var verb: String { context == .inbox || context == .chat ? "Aplicar" : "Guardar" }
    /// Height of everything laid out at `width`.
    public private(set) var height: CGFloat = 0
    let box = ProposalBox()

    public override init(frame: NSRect) {
        super.init(frame: frame)
        width = frame.width > 0 ? frame.width : width
        setAccessibilityRole(.group); setAccessibilityLabel("Propuestas de Claude")
    }
    required init?(coder: NSCoder) { fatalError() }
    public override var isFlipped: Bool { true }

    /// Shows a new reply's proposal (or none). Every change starts ticked; in the Cierre the pending list starts with
    /// what the AI moves to tomorrow, never what is overdue or due today.
    public func show(_ proposal: Proposal?, context: AssistantContext, places: ProposalPlaces) {
        self.proposal = proposal
        let wording = ProposalWording(context: context, places: places)
        self.wording = wording
        checked = Set(visibleItems.map(\.id))
        pendingChecked = context.flow == .closeDay ? Set(wording.pending(proposal).filter(\.checked).map(\.id)) : []
        sent = []
        saving = .editing
    }

    /// A block of the list dragged to another time in the calendar: the same list with that time; ticks stay.
    public func move(_ id: String, start: Date, end: Date) -> ProposalRejection? {
        guard saving == .editing, let proposal, let context = wording?.context else { return ProposalRejection(id: id, reason: "no se puede mover") }
        switch proposal.moving(id, start: start, end: end, context: context) {
        case .failure(let rejection): return rejection
        case .success(let moved): self.proposal = moved; rebuild(); return nil
        }
    }

    var visibleItems: [ProposalItem] {
        guard let proposal, let wording else { return [] }
        let folded = wording.folded(proposal)
        return proposal.items.filter { !folded.contains($0.id) }
    }
    public var isEmpty: Bool { visibleItems.isEmpty && (proposal?.rejected.isEmpty ?? true) && pending.isEmpty }
    var pending: [PendingTask] { wording.map { $0.context.flow == .closeDay ? $0.pending(proposal) : [] } ?? [] }

    /// Cierre: the folded proposal item behind each pending task, by task id.
    var foldedItems: [String: ProposalItem] {
        guard let proposal, let wording else { return [:] }
        let folded = wording.folded(proposal)
        return Dictionary(proposal.items.filter { folded.contains($0.id) }.map { ($0.taskID ?? "", $0) },
                          uniquingKeysWith: { first, _ in first })
    }
    /// Ticked items blocked by an unticked requirement, with «depende de …». The ticked changes and the folded
    /// changes of the ticked pending tasks are validated together.
    public var blocked: [String: String] {
        let folded = foldedItems
        return proposal?.blocked(checked: checked.union(pendingChecked.compactMap { folded[$0]?.id })) ?? [:]
    }
    public var canSave: Bool {
        let blocked = blocked
        return saving == .editing && !checked.isEmpty && !saveBatch.contains { blocked[$0.id] != nil }
    }
    /// Why «Guardar» is disabled, naming what depends on what.
    public var saveExplanation: String? {
        guard saving == .editing else { return nil }
        if let first = visibleItems.first(where: { blocked[$0.id] != nil }), let reason = blocked[first.id] {
            return "Guardar desactivado — " + first.summary + ": " + reason
        }
        return checked.isEmpty && !visibleItems.isEmpty ? "Marca al menos un cambio para guardar." : nil
    }

    public func setChecked(_ id: String, _ value: Bool) {
        guard saving == .editing, visibleItems.contains(where: { $0.id == id }) else { return }
        if value { checked.insert(id) } else { checked.remove(id) }
        rebuild()
    }
    public func setPending(_ id: String, _ value: Bool) {
        guard saving == .editing, pending.contains(where: { $0.id == id }) else { return }
        if value { pendingChecked.insert(id) } else { pendingChecked.remove(id) }
        rebuild()
    }

    /// «Guardar» sends the ticked changes together with the folded changes of the ticked pending tasks, so a
    /// change never leaves without the requirements it was validated with.
    func save() {
        guard canSave else { return }
        let folded = foldedItems, batch = saveBatch
        sent = Set(batch.map(\.id)).union(moving.filter { folded[$0] != nil })
        onSave(batch)
    }
    /// What «Guardar» sends and validates: ticked changes plus the folded changes of ticked pending tasks.
    var saveBatch: [ProposalItem] {
        let folded = foldedItems
        return visibleItems.filter { checked.contains($0.id) } + moving.compactMap { folded[$0] }
    }
    /// Ticked pending tasks, in list order.
    var moving: [String] { pending.map(\.id).filter(pendingChecked.contains) }
    /// The first ticked pending task whose folded change is blocked, with why.
    var moveBlock: (item: ProposalItem, reason: String)? {
        let folded = foldedItems, blocked = proposal?.blocked(checked: Set(moving.compactMap { folded[$0]?.id })) ?? [:]
        for id in moving { if let item = folded[id], let reason = blocked[item.id] { return (item, reason) } }
        return nil
    }
    var canMove: Bool { saving == .editing && !moving.isEmpty && moveBlock == nil }
    /// Why «Pasar a mañana» is disabled, naming what depends on what.
    var moveExplanation: String? {
        guard saving == .editing, let block = moveBlock else { return nil }
        return "Pasar a mañana desactivado — " + block.item.summary + ": " + block.reason
    }
    func moveToTomorrow() {
        guard canMove else { return }
        sent = Set(moving)
        onMoveToTomorrow(moving)
    }

    // MARK: Layout

    public override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: height) }
    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if newSize.width > 0 { width = newSize.width }
    }

    static let font = AssistantStyle.font(12)
    static let line: CGFloat = 17.4, badgeLine: CGFloat = 15.95

    func rebuild() {
        subviews.forEach { $0.removeFromSuperview() }
        box.subviews.forEach { $0.removeFromSuperview() }
        buttons = [:]; checks = [:]; texts = []
        guard let wording, proposal != nil || !pending.isEmpty else {
            let old = height; height = 0; invalidateIntrinsicContentSize()
            if old != 0 { onHeightChange() }
            return
        }
        var y: CGFloat = 0
        let rows = pendingRows(wording) + itemRows(wording)
        if !rows.isEmpty {
            let inner = width - 2 * 12
            var top: CGFloat = 1.5 + 4
            for (index, row) in rows.enumerated() {
                row.separator = index < rows.count - 1
                row.layout(width: inner)
                row.frame.origin = NSPoint(x: 12, y: top); top += row.frame.height
                box.addSubview(row)
            }
            box.frame = NSRect(x: 0, y: 0, width: width, height: top + 4 + 1.5)
            addSubview(box); y = box.frame.maxY + 10
        }
        for view in footer(wording) {
            view.frame.origin.y = y; addSubview(view); y = view.frame.maxY + 10
        }
        for view in rejectedSection() { view.frame.origin.y = y; addSubview(view); y = view.frame.maxY + 6 }
        let old = height
        height = ceil(max(0, y - 10)); frame.size.height = height
        if height != old { onHeightChange() }
        invalidateIntrinsicContentSize()
    }

    private func block(_ value: String, size: CGFloat = 12, line: CGFloat = 17.4, color: NSColor = AssistantStyle.muted,
                       weight: NSFont.Weight = .regular) -> TextBlock {
        texts.append(value)
        let view = TextBlock(value, size: size, lineHeight: line, color: color, weight: weight, width: width)
        return view
    }

    /// Cierre: everything pending today, ticked only what the AI moves to tomorrow.
    private func pendingRows(_ wording: ProposalWording) -> [ProposalRow] {
        let folded = foldedItems, blocked = blocked
        var results: [String: ProposalItemResult] = [:], saved = false
        if case .saved(let values) = saving { results = values; saved = true }
        return pending.map { task in
            let ticked = pendingChecked.contains(task.id)
            let check = AssistantCheck("Pasar «" + task.title + "» a mañana", checked: ticked)
            check.isEnabled = saving == .editing
            check.handler = { [weak self] value in self?.setPending(task.id, value) }
            checks["pending:" + task.id] = check
            var extras: [(String, NSColor)] = []
            if ticked, let item = folded[task.id], let reason = blocked[item.id] { extras.append((reason, AssistantStyle.foreground)) }
            if saved, sent.contains(task.id) {
                let line = status(results[task.id] ?? folded[task.id].flatMap { results[$0.id] })
                extras.append(line)
            }
            let spoken = folded[task.id].map { wording.targets($0).map(\.spoken) } ?? []
            texts += [task.title] + (task.badge.map { [$0] } ?? []) + [task.change] + extras.map(\.0)
            return ProposalRow(check: check, title: task.title, badge: task.badge, change: task.change, extras: extras,
                               dimmed: false, help: ([task.source + " · " + task.project] + spoken).joined(separator: ". "))
        }
    }

    private func itemRows(_ wording: ProposalWording) -> [ProposalRow] {
        let blocked = blocked
        var results: [String: ProposalItemResult] = [:], saved = false
        if case .saved(let values) = saving { results = values; saved = true }
        return visibleItems.map { item in
            let reason = blocked[item.id]
            let check = AssistantCheck(item.summary, checked: checked.contains(item.id))
            check.isEnabled = saving == .editing
            check.handler = { [weak self] value in self?.setChecked(item.id, value) }
            checks[item.id] = check
            var extras: [(String, NSColor)] = []
            if let reason { extras.append((reason, AssistantStyle.foreground)) }
            if saved { extras.append(sent.contains(item.id) ? status(results[item.id]) : ("No se guarda", AssistantStyle.muted)) }
            let title = wording.title(item) + (proposal?.part(item) ?? ""), badge = proposal.flatMap { wording.badge(item, in: $0) }
            // The right column is the change itself («＋ 15:00–16:00», «→ 11:30»): the title already names the task, and
            // repeating the AI's summary there cut both.
            let change = wording.brief(item)
            texts += [title] + (badge.map { [$0] } ?? []) + [change] + extras.map(\.0)
            return ProposalRow(check: check, title: title, badge: badge, change: change, extras: extras,
                               dimmed: reason != nil || (saved && !checked.contains(item.id)),
                               help: wording.targets(item).map(\.spoken).joined(separator: ". "))
        }
    }

    private var context: AssistantFlow? { wording?.context.flow }

    /// Line under a sent change once Sync reports it.
    private func status(_ result: ProposalItemResult?) -> (String, NSColor) {
        switch result {
        case .applied, nil: return ("Guardado", AssistantStyle.muted)
        case .failed(let message): return ("Error: " + message, AssistantStyle.error)
        case .waiting(let id):
            let name = proposal?.items.first { $0.id == id }?.summary ?? pending.first { $0.id == id }?.title ?? id
            return ("En espera de «" + name + "»", AssistantStyle.foreground)
        case .cannotUndo(let origin): return ("No se puede deshacer: cambió en " + origin, AssistantStyle.error)
        }
    }

    private func rejectedSection() -> [NSView] {
        guard let rejected = proposal?.rejected, !rejected.isEmpty else { return [] }
        return [block("No se incluyen · \(rejected.count)", color: AssistantStyle.foreground, weight: .semibold)] + rejected.map { value in
            block((value.summary.map { "«" + $0 + "»: " } ?? "") + value.reason, size: 11.5, line: 16.7)
        }
    }

    /// Buttons, then what is written where (or the save result), then why a button is disabled.
    private func footer(_ wording: ProposalWording) -> [NSView] {
        // The Cierre may hold only folded changes: its pending list still saves, reports and undoes here.
        guard !visibleItems.isEmpty || (proposal != nil && !pending.isEmpty) || !pending.isEmpty else { return [] }
        var views: [NSView] = []
        switch saving {
        case .editing, .saving:
            var row: [AssistantButton] = []
            if !pending.isEmpty {
                let count = moving.count
                let move = AssistantButton(saving == .saving ? "Guardando…" : "Pasar \(count) " + (count == 1 ? "marcada" : "marcadas"), kind: .primary,
                                           accessibility: count == 1 ? "Pasar 1 tarea a mañana" : "Pasar \(count) tareas a mañana") { [weak self] in
                    self?.moveToTomorrow()
                }
                move.isEnabled = canMove
                buttons["tomorrow"] = move; row.append(move)
            }
            if !visibleItems.isEmpty {
                let count = checked.count
                let save = AssistantButton(saving == .saving ? "Guardando…" : verb + " \(count) " + (count == 1 ? "marcada" : "marcadas"),
                                           kind: pending.isEmpty ? .primary : .secondary,
                                           accessibility: count == 1 ? verb + " 1 cambio" : verb + " \(count) cambios") { [weak self] in
                    self?.save()
                }
                save.isEnabled = canSave
                save.toolTip = "⌘S"
                buttons["save"] = save; row.append(save)
            }
            let discard = AssistantButton("Descartar", kind: .secondary) { [weak self] in self?.onDiscard() }
            discard.isEnabled = saving == .editing
            buttons["discard"] = discard; row.append(discard)
            views.append(line(row))
            let destination = wording.destination(saveBatch)
            views.append(block(destination))
            for reason in [moveExplanation, saveExplanation].compactMap({ $0 }) {
                views.append(block(reason, color: AssistantStyle.foreground, weight: .medium))
            }
        case .saved(let results):
            let folded = foldedItems
            let saved = visibleItems.map(\.id).filter(sent.contains) + pending.map(\.id).filter(sent.contains)
            let applied = saved.filter { id in
                switch results[id] ?? folded[id].flatMap({ results[$0.id] }) { case .applied, .cannotUndo, nil: return true; default: return false }
            }.count
            let whole = applied == saved.count
            let undo = AssistantButton("Deshacer", kind: .secondary) { [weak self] in self?.onUndo() }
            buttons["undo"] = undo
            let text = whole ? "Guardado · Se puede deshacer" : "Guardado a medias: \(applied) de \(saved.count)"
            let label = block(text, size: 13, line: 18.85, color: AssistantStyle.foreground, weight: .medium)
            let size = undo.intrinsicContentSize
            label.frame.size.width = width - size.width - 12
            label.frame.size.height = label.height(width: label.frame.width)
            let row = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: max(size.height, label.frame.height)))
            undo.frame = NSRect(x: width - size.width, y: ((row.frame.height - size.height) / 2).rounded(), width: size.width, height: size.height)
            label.frame.origin = NSPoint(x: 0, y: ((row.frame.height - label.frame.height) / 2).rounded())
            row.addSubview(undo); row.addSubview(label)
            views.append(row)
        }
        return views
    }

    /// Buttons in a row, gap 8.
    private func line(_ items: [AssistantButton]) -> NSView {
        // Buttons wrap onto a second line in a narrow panel instead of leaving it.
        let row = WrapRow(items, width: width)
        row.spacing = 8
        for (item, frame) in zip(items, row.frames(width: width)) { item.frame = frame }
        row.frame = NSRect(x: 0, y: 0, width: width, height: row.height)
        return row
    }
}

/// The dashed box around the rows (ProposalListV2): `--surface` fill, 1.5 px `--text-2` dashes, radius 10.
final class ProposalBox: FlippedView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 9.25, yRadius: 9.25)
        AssistantStyle.surface.setFill(); path.fill()
        path.lineWidth = 1.5; path.setLineDash([4.5, 3], count: 2, phase: 0)
        AssistantStyle.proposal.setStroke(); path.stroke()
    }
}

/// One change: checkbox, title (and an amber note), and what changes on the right; min-height 32 + padding 4.
final class ProposalRow: FlippedView {
    let check: AssistantCheck
    let title: String, badge: String?, change: String
    let extras: [(String, NSColor)]
    let dimmed: Bool
    var separator = false
    private var extraBlocks: [TextBlock] = []
    /// The amber note wraps under the title (it is never cut), as in the mockups.
    private var badgeBlock: TextBlock?
    private var titleWidth: CGFloat = 0, changeWidth: CGFloat = 0, contentTop: CGFloat = 0, textTop: CGFloat = 0

    init(check: AssistantCheck, title: String, badge: String?, change: String, extras: [(String, NSColor)], dimmed: Bool, help: String) {
        self.check = check; self.title = title; self.badge = badge; self.change = change; self.extras = extras; self.dimmed = dimmed
        super.init(frame: .zero)
        addSubview(check)
        check.setAccessibilityHelp(help)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }

    func layout(width: CGFloat) {
        // As in the mockups the change never wraps or shortens; the title gives way (down to 60 pt).
        changeWidth = min(max(0, width - 26 - 10 - 60), ceil((change as NSString).size(withAttributes: [.font: ProposalList.font]).width))
        titleWidth = max(40, width - 26 - 10 - changeWidth)
        extraBlocks.forEach { $0.removeFromSuperview() }; badgeBlock?.removeFromSuperview()
        extraBlocks = extras.map { TextBlock($0.0, size: 11.5, lineHeight: 16.7, color: $0.1, weight: .medium, width: titleWidth) }
        badgeBlock = badge.map { TextBlock($0, size: 11, lineHeight: ProposalList.badgeLine, color: AssistantStyle.badge, width: titleWidth) }
        let badgeHeight = badgeBlock?.frame.height ?? 0
        var textHeight = ProposalList.line + badgeHeight
        textHeight += extraBlocks.reduce(0) { $0 + $1.frame.height }
        let content = max(32, textHeight)
        textTop = 4 + (content - textHeight) / 2
        if let badgeBlock { badgeBlock.frame.origin = NSPoint(x: 26, y: textTop + ProposalList.line); addSubview(badgeBlock) }
        var y = textTop + ProposalList.line + badgeHeight
        for block in extraBlocks { block.frame.origin = NSPoint(x: 26, y: y); addSubview(block); y += block.frame.height }
        contentTop = 4
        frame.size = NSSize(width: width, height: 4 + content + 4 + (separator ? 1 : 0))
        check.frame = NSRect(x: -4, y: (4 + content / 2 - 12).rounded(), width: 24, height: 24)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        func put(_ text: String, x: CGFloat, top: CGFloat, width: CGFloat, line: CGFloat, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) {
            let natural = font.ascender - font.descender + font.leading
            let paragraph = style.mutableCopy() as! NSMutableParagraphStyle; paragraph.alignment = alignment
            (text as NSString).draw(with: NSRect(x: x, y: top + (line - natural) / 2, width: width, height: natural + 1),
                                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                    attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
        }
        let content = bounds.height - 8 - (separator ? 1 : 0)
        put(title, x: 26, top: textTop, width: titleWidth, line: ProposalList.line, font: ProposalList.font,
            color: dimmed ? AssistantStyle.muted : AssistantStyle.foreground)
        put(change, x: bounds.width - changeWidth, top: 4 + (content - ProposalList.line) / 2, width: changeWidth, line: ProposalList.line,
            font: ProposalList.font, color: AssistantStyle.muted, alignment: .right)
        if separator { AssistantStyle.separator.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill() }
    }
}
