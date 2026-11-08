import AppKit

/// The AI's proposals with one checkbox per change. For each change it says what is written in each origin and
/// calendar and what does not change. Nothing is written here: «Guardar» hands the ticked items to `onSave`.
public final class ProposalList: NSView {
    public var onSave: ([ProposalItem]) -> Void = { _ in }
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
    private let content = stack([], spacing: 10)

    public override init(frame: NSRect) {
        super.init(frame: frame)
        width = frame.width > 0 ? frame.width : width
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor), content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
        ])
        setAccessibilityRole(.group); setAccessibilityLabel("Propuestas de la IA")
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

    public override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: ceil(content.fittingSize.height))
    }
    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if newSize.width > 0 { width = newSize.width }
    }

    func rebuild() {
        content.arrangedSubviews.forEach { $0.removeFromSuperview() }
        buttons = [:]; checks = [:]; texts = []
        guard let wording else { invalidateIntrinsicContentSize(); return }
        let sections = [pendingSection(), changesSection(wording), rejectedSection(), footer()].compactMap { $0 }
        sections.forEach { content.addArrangedSubview($0); $0.widthAnchor.constraint(equalToConstant: width).isActive = true }
        invalidateIntrinsicContentSize()
    }

    private func text(_ value: String, _ width: CGFloat, size: CGFloat = 12, weight: NSFont.Weight = .regular,
                      color: NSColor = AssistantStyle.foreground, fill: Bool = true) -> NSTextField {
        texts.append(value)
        return label(value, width: width, size: size, weight: weight, color: color, fill: fill)
    }

    private func header(_ title: String, _ detail: String? = nil) -> NSView {
        let views = [text(title, width - 40, size: 13, weight: .semibold, fill: false)]
            + (detail.map { [text($0, 40, size: 12, color: AssistantStyle.muted, fill: false)] } ?? [])
        return stack(views, vertical: false, spacing: 6)
    }

    /// «● Google · Trabajo  mueve el bloque …»: place in medium weight, change in regular, «no cambia» muted.
    private func target(_ value: ProposalTarget, width: CGFloat) -> NSView {
        let line = NSMutableAttributedString(string: value.place, attributes: [.font: AssistantStyle.font(11.5, .medium),
                                                                               .foregroundColor: AssistantStyle.foreground])
        line.append(NSAttributedString(string: "  " + value.text, attributes: [.font: AssistantStyle.font(11.5),
            .foregroundColor: value.change == nil ? AssistantStyle.muted : AssistantStyle.foreground]))
        // Keep «9:00–10:30» on one line.
        line.mutableString.replaceOccurrences(of: "–", with: "\u{2060}–\u{2060}", options: [],
                                              range: NSRange(location: 0, length: line.length))
        let field = label("", width: width - 14)
        field.attributedStringValue = line
        field.setAccessibilityLabel(value.spoken)
        texts.append(value.place + "  " + value.text)
        return stack([Dot(value.color), field], vertical: false, spacing: 6)
    }

    private func changesSection(_ wording: ProposalWording) -> NSView? {
        let items = visibleItems
        guard !items.isEmpty else { return nil }
        let blocked = blocked
        var results: [String: ProposalItemResult] = [:], saved = false
        if case .saved(let values) = saving { results = values; saved = true }
        let inner = width - 20 - AssistantStyle.control - 6
        var rows: [NSView] = [header(context == .closeDay ? "Otros cambios" : "Cambios propuestos", "\(items.count)")]
        for item in items {
            let reason = blocked[item.id]
            let check = AssistantCheck(item.summary, checked: checked.contains(item.id))
            check.isEnabled = saving == .editing
            check.handler = { [weak self] value in self?.setChecked(item.id, value) }
            checks[item.id] = check
            let dimmed = reason != nil || (saved && !checked.contains(item.id))
            var lines: [NSView] = [text(item.summary, inner, size: 12.5, weight: .medium,
                                        color: dimmed ? AssistantStyle.muted : AssistantStyle.foreground)]
            lines += wording.targets(item).map { target($0, width: inner) }
            if let reason { lines.append(text(reason, inner, size: 11.5, weight: .medium)) }
            if saved {
                let line = sent.contains(item.id) ? status(results[item.id]) : ("No se guarda", AssistantStyle.muted)
                lines.append(text(line.0, inner, size: 11.5, weight: .medium, color: line.1))
            }
            let body = stack([check, stack(lines, spacing: 4)], vertical: false, spacing: 6, alignment: .top)
            let card = Card(body, dashed: true)
            card.setAccessibilityElement(false)
            rows.append(card)
            card.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        return stack(rows, spacing: 8)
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

    private func pendingSection() -> NSView? {
        let tasks = pending
        guard !tasks.isEmpty else { return nil }
        let inner = width - AssistantStyle.control - 6
        let folded = foldedItems, blocked = blocked
        var results: [String: ProposalItemResult] = [:], saved = false
        if case .saved(let values) = saving { results = values; saved = true }
        var rows: [NSView] = [header("Pendiente de hoy", "\(tasks.count)")]
        for task in tasks {
            let ticked = pendingChecked.contains(task.id)
            let check = AssistantCheck("Pasar «" + task.title + "» a mañana", checked: ticked)
            check.isEnabled = saving == .editing
            check.handler = { [weak self] value in self?.setPending(task.id, value) }
            checks["pending:" + task.id] = check
            let meta = ProposalTarget(place: task.source + " · " + task.project, color: AssistantStyle.origin(task.source),
                                      change: task.note)
            var lines: [NSView] = [text(task.title, inner, size: 12.5), target(meta, width: inner)]
            // What moving it writes in its origin and Google, as the other changes say.
            if ticked, let item = folded[task.id] {
                lines += wording?.targets(item).map { target($0, width: inner) } ?? []
                if let reason = blocked[item.id] { lines.append(text(reason, inner, size: 11.5, weight: .medium)) }
            }
            if saved, sent.contains(task.id) {
                let line = status(results[task.id] ?? folded[task.id].flatMap { results[$0.id] })
                lines.append(text(line.0, inner, size: 11.5, weight: .medium, color: line.1))
            }
            rows.append(stack([check, stack(lines, spacing: 2)], vertical: false, spacing: 6, alignment: .top))
        }
        let count = moving.count
        let move = AssistantButton(count == 0 ? "Pasar a mañana" : "Pasar \(count) a mañana", kind: .secondary) { [weak self] in
            self?.moveToTomorrow()
        }
        move.isEnabled = canMove
        buttons["tomorrow"] = move
        rows.append(stack([move], vertical: false))
        if let reason = moveExplanation { rows.append(text(reason, width, size: 11.5, weight: .medium)) }
        return stack(rows, spacing: 6)
    }

    private func rejectedSection() -> NSView? {
        guard let rejected = proposal?.rejected, !rejected.isEmpty else { return nil }
        let rows = [header("No se incluyen", "\(rejected.count)")] + rejected.map { value in
            text((value.id ?? "Sin id") + ": " + value.reason, width, size: 11.5, color: AssistantStyle.muted)
        }
        return stack(rows, spacing: 4)
    }

    private func footer() -> NSView? {
        // The Cierre may hold only folded changes: its pending list still saves, reports and undoes here.
        guard !visibleItems.isEmpty || (proposal != nil && !pending.isEmpty) else { return nil }
        var rows: [NSView] = []
        switch saving {
        case .editing, .saving:
            rows.append(text("Eventos y rutinas no cambian · Se puede deshacer", width, size: 11.5, color: AssistantStyle.muted))
            if let reason = saveExplanation { rows.append(text(reason, width, size: 11.5, weight: .medium)) }
            let discard = AssistantButton("Descartar", kind: .secondary) { [weak self] in self?.onDiscard() }
            let count = checked.count
            let save = AssistantButton(saving == .saving ? "Guardando…" : "Guardar", kind: .primary,
                                       accessibility: count == 1 ? "Guardar 1 cambio" : "Guardar \(count) cambios") { [weak self] in
                self?.save()
            }
            save.isEnabled = canSave
            discard.isEnabled = saving == .editing
            buttons["discard"] = discard
            if visibleItems.isEmpty {
                rows.append(stack([discard], vertical: false, spacing: 8))
            } else {
                buttons["save"] = save
                rows.append(stack([discard, save], vertical: false, spacing: 8))
            }
        case .saved(let results):
            let folded = foldedItems
            let saved = visibleItems.map(\.id).filter(sent.contains) + pending.map(\.id).filter(sent.contains)
            let applied = saved.filter { id in
                switch results[id] ?? folded[id].flatMap({ results[$0.id] }) { case .applied, .cannotUndo, nil: return true; default: return false }
            }.count
            let whole = applied == saved.count
            rows.append(text(whole ? "Guardado · Se puede deshacer" : "Guardado a medias: \(applied) de \(saved.count)",
                             width - 110, size: 12, weight: .medium, fill: false))
            let undo = AssistantButton("Deshacer", kind: .secondary) { [weak self] in self?.onUndo() }
            buttons["undo"] = undo
            rows = [stack([rows[0], undo], vertical: false, spacing: 8, alignment: .centerY)]
        }
        return stack(rows, spacing: 6)
    }
}
