import AppKit

/// «+ Añadir tarea» on a block: «Añadir tareas al bloque», the open tasks to add to its list. A pick only adds the task;
/// each picked row also offers «Hecha» (complete it in its origin too), always off until pressed, so planning tomorrow's
/// block never completes anything by itself. It only hands the picks back (`onAdd`); the caller writes them.
/// The rows keep their controls by task id: a toggle or a search never rebuilds them, so the focus stays on the row.
final class PlannerTaskPicker: NSView {
    static let width: CGFloat = 384, rowHeight: CGFloat = 40, visibleRows = 7
    static let title = "Añadir tareas al bloque"
    let choices: [PlannerBlockDetail.Task]
    private(set) var shown: [PlannerBlockDetail.Task]
    /// Picked task ids in the order they were picked, and those also to be completed (only by an explicit «Hecha»).
    private(set) var picked: [String] = []
    private(set) var complete: [String: Bool] = [:]
    var onAdd: ([PlannerTaskPick]) -> Void = { _ in }, onCancel: () -> Void = {}
    let search = BlockInput("", placeholder: "Buscar tarea", label: "Buscar tarea")
    let scroll = NSScrollView(), list = PickerList()
    lazy var close = BlockButton("", style: .icon(.x), label: "Cerrar (esc)") { [weak self] in self?.onCancel() }
    lazy var cancel = BlockButton("Cancelar", style: .bordered) { [weak self] in self?.onCancel() }
    lazy var add = BlockButton("Añadir", style: .primary) { [weak self] in self?.commit() }
    /// The shown rows' controls, in the shown order; every task keeps its pair for the picker's life (`controls`).
    private(set) var rows: [(check: BlockButton, done: BlockButton)] = []
    private var controls: [String: (check: BlockButton, done: BlockButton)] = [:]
    var arrowY: CGFloat = 0 { didSet { needsDisplay = true } }
    var arrowRight = true { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .semibold)

    init(_ choices: [PlannerBlockDetail.Task]) {
        self.choices = choices; shown = choices
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.documentView = list; list.picker = self
        search.onChange = { [weak self] text in self?.filter(text) }
        search.onEnter = { [weak self] in self?.commit() }
        for view in [search, scroll, close, cancel, add] as [NSView] { addSubview(view) }
        setAccessibilityElement(true); setAccessibilityRole(.popover); setAccessibilityLabel(Self.title)
        refresh()
        frame.size.height = 8 + 28 + 10 + 28 + 10 + listHeight + 12 + 32 + 12
    }
    required init?(coder: NSCoder) { fatalError() }
    var listHeight: CGFloat { CGFloat(max(1, min(Self.visibleRows, choices.count))) * Self.rowHeight }

    func filter(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        shown = query.isEmpty ? choices : choices.filter {
            ($0.title + " " + $0.subtitle).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains(query)
        }
        refresh()
    }
    /// Picks or unpicks a task. A new pick is only added, never completed; the row the person toggled keeps the focus.
    func toggle(_ id: String) {
        if let index = picked.firstIndex(of: id) { picked.remove(at: index); complete[id] = nil } else { picked.append(id); complete[id] = false }
        refresh()
        if let check = controls[id]?.check, check.superview != nil { window?.makeFirstResponder(check) }
    }
    /// «Hecha» on a picked row: complete it in its origin too (or not again). The focus stays on that «Hecha».
    func toggleDone(_ id: String) {
        guard picked.contains(id) else { return }
        complete[id] = !(complete[id] ?? false)
        refresh()
        if let done = controls[id]?.done, done.superview != nil { window?.makeFirstResponder(done) }
    }
    func commit() {
        guard !picked.isEmpty else { return }
        onAdd(picked.map { PlannerTaskPick(id: $0, complete: complete[$0] ?? false) })
    }

    /// Brings the rows up to date in place: each shown task's pair is reused (made once), its values set; the pairs of
    /// tasks the search hides leave the list but are kept for when they show again.
    func refresh() {
        let width = Self.width - 2 * 20 - 70
        var visible = Set<String>()
        rows = shown.map { task in
            visible.insert(task.id)
            let pair = controls[task.id] ?? makeControls(task)
            controls[task.id] = pair
            let on = picked.contains(task.id), done = complete[task.id] ?? false
            let subtitle = task.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
            pair.check.title = PlannerText.ellipsized(task.title, width: width - 26, font: NSFont.systemFont(ofSize: 13))
            pair.check.style = .check(on)
            pair.check.setAccessibilityLabel("«\(task.title)»" + (subtitle.isEmpty ? "" : ", " + subtitle))
            pair.check.setAccessibilityHelp(on ? "Se añadirá al bloque. Pulsa para quitarla" : "Pulsa para añadirla al bloque")
            pair.done.style = .check(done)
            pair.done.isHidden = !on
            pair.done.setAccessibilityLabel("Hecha: completar «\(task.title)» también en su origen")
            pair.done.setAccessibilityHelp(done ? "Se completará en su origen al añadirla" : "Solo se añadirá al bloque; pulsa para completarla también")
            if pair.check.superview !== list { list.addSubview(pair.check) }
            if pair.done.superview !== list { list.addSubview(pair.done) }
            return pair
        }
        for (id, pair) in controls where !visible.contains(id) { pair.check.removeFromSuperview(); pair.done.removeFromSuperview() }
        add.title = picked.isEmpty ? "Añadir" : "Añadir \(picked.count)"; add.isEnabled = !picked.isEmpty
        add.setAccessibilityLabel(picked.isEmpty ? "Añadir" : "Añadir \(picked.count) " + (picked.count == 1 ? "tarea" : "tareas") + " al bloque")
        needsLayout = true; list.needsDisplay = true
    }
    private func makeControls(_ task: PlannerBlockDetail.Task) -> (check: BlockButton, done: BlockButton) {
        let id = task.id
        let check = BlockButton("", style: .check(false)) { [weak self] in self?.toggle(id) }
        let done = BlockButton("Hecha", style: .check(false)) { [weak self] in self?.toggleDone(id) }
        for button in [check, done] { button.onFocusChange = { [weak self] _ in self?.list.needsDisplay = true } }
        return (check, done)
    }
    /// The row control with the keyboard focus, outlined by the list (`PickerList.focusRect`).
    var focusedControl: BlockButton? {
        guard let responder = window?.firstResponder as? BlockButton, responder.superview === list else { return nil }
        return rows.contains { $0.check === responder || $0.done === responder } ? responder : nil
    }

    override func layout() {
        super.layout()
        close.frame = NSRect(x: Self.width - 8 - 28, y: 8, width: 28, height: 28)
        search.frame = NSRect(x: 20, y: 8 + 28 + 10, width: Self.width - 40, height: 28)
        scroll.frame = NSRect(x: 12, y: search.frame.maxY + 10, width: Self.width - 24, height: listHeight)
        list.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: max(listHeight, CGFloat(shown.count) * Self.rowHeight))
        for (index, row) in rows.enumerated() {
            let y = CGFloat(index) * Self.rowHeight
            row.check.frame = NSRect(x: 8, y: y + 2, width: list.frame.width - 8 - 70, height: 20)
            row.done.frame = NSRect(x: list.frame.width - 8 - row.done.fittingWidth, y: y + 2, width: row.done.fittingWidth, height: 20)
        }
        let footer = scroll.frame.maxY + 12
        add.frame = NSRect(x: Self.width - 20 - add.fittingWidth, y: footer, width: add.fittingWidth, height: 32)
        cancel.frame = NSRect(x: add.frame.minX - 8 - cancel.fittingWidth, y: footer, width: cancel.fittingWidth, height: 32)
    }
    override func draw(_ dirtyRect: NSRect) {
        Theme.drawPopover(NSBezierPath(continuousRect: bounds.insetBy(dx: 1, dy: 1), radius: 12))
        let tip = arrowRight ? bounds.maxX - 1 + 6 : bounds.minX + 1 - 6, base = arrowRight ? bounds.maxX - 1 : bounds.minX + 1
        if arrowY > 14 && arrowY < bounds.height - 14 {
            let arrow = NSBezierPath(); arrow.move(to: NSPoint(x: base, y: arrowY - 7)); arrow.line(to: NSPoint(x: tip, y: arrowY)); arrow.line(to: NSPoint(x: base, y: arrowY + 7)); arrow.close()
            Theme.popBackground.setFill(); arrow.fill()
        }
        BlockText.draw(Self.title, at: NSPoint(x: 20, y: 13), font: Self.titleFont, color: Theme.text)
    }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

/// The picker's rows: each task's subtitle under its checkbox, a hairline between rows, the focused row's outline and
/// «No hay tareas abiertas».
final class PickerList: NSView {
    weak var picker: PlannerTaskPicker?
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let picker else { return }
        if picker.shown.isEmpty {
            BlockText.draw(picker.choices.isEmpty ? "No hay tareas abiertas" : "Ninguna tarea coincide", at: NSPoint(x: 8, y: 11),
                           font: NSFont.systemFont(ofSize: 13), color: Theme.text2)
            return
        }
        let font = NSFont.systemFont(ofSize: 11)
        for (index, task) in picker.shown.enumerated() {
            let y = CGFloat(index) * PlannerTaskPicker.rowHeight
            if !task.subtitle.isEmpty {
                BlockText.draw(PlannerText.ellipsized(task.subtitle, width: bounds.width - 30 - 70, font: font), at: NSPoint(x: 30, y: y + 22), font: font, color: Theme.text2)
            }
            if index > 0 { Theme.line.setFill(); NSRect(x: 8, y: y, width: bounds.width - 16, height: 1).fill() }
        }
        if let rect = focusRect {
            let path = NSBezierPath(continuousRect: rect.insetBy(dx: PlannerBlockCard.focusWidth / 2, dy: PlannerBlockCard.focusWidth / 2), radius: 7)
            path.lineWidth = PlannerBlockCard.focusWidth; Theme.accent.setStroke(); path.stroke()
        }
    }
    /// The keyboard focus, as in the block card: a 2 pt accent outline around the focused row (its check and subtitle)
    /// or around its «Hecha».
    var focusRect: NSRect? {
        guard let picker, let control = picker.focusedControl else { return nil }
        if picker.rows.contains(where: { $0.check === control }) {
            return NSRect(x: 2, y: control.frame.minY - 2, width: bounds.width - 4 - 70 - 2, height: PlannerTaskPicker.rowHeight - 1)
        }
        return control.frame.insetBy(dx: -4, dy: -3)
    }
}
