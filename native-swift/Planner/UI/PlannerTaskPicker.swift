import AppKit

/// «+ Añadir» on «Tareas hechas»: the open tasks to pick the ones done in the block, each with «Hecha» (complete it in
/// its origin, on by default). It only hands the picks back (`onAdd`); the caller writes them.
final class PlannerTaskPicker: NSView {
    static let width: CGFloat = 384, rowHeight: CGFloat = 40, visibleRows = 7
    let choices: [PlannerBlockDetail.Task]
    let heading: String
    let showsComplete: Bool
    private(set) var shown: [PlannerBlockDetail.Task]
    /// Picked task ids in the order they were picked, and whether each is completed too.
    private(set) var picked: [String] = []
    private(set) var complete: [String: Bool] = [:]
    var onAdd: ([PlannerTaskPick]) -> Void = { _ in }, onCancel: () -> Void = {}
    let search = BlockInput("", placeholder: "Buscar tarea", label: "Buscar tarea")
    let scroll = NSScrollView(), list = PickerList()
    lazy var close = BlockButton("", style: .icon(.x), label: "Cerrar (esc)") { [weak self] in self?.onCancel() }
    lazy var cancel = BlockButton("Cancelar", style: .bordered) { [weak self] in self?.onCancel() }
    lazy var add = BlockButton("Añadir", style: .primary) { [weak self] in self?.commit() }
    private(set) var rows: [(check: BlockButton, done: BlockButton)] = []
    var arrowY: CGFloat = 0 { didSet { needsDisplay = true } }
    var arrowRight = true { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .semibold)

    init(_ choices: [PlannerBlockDetail.Task], title: String = "Tareas hechas en este bloque", showsComplete: Bool = true) {
        self.choices = choices; self.heading = title; self.showsComplete = showsComplete; shown = choices
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.documentView = list; list.picker = self
        search.onChange = { [weak self] text in self?.filter(text) }
        search.onEnter = { [weak self] in self?.commit() }
        for view in [search, scroll, close, cancel, add] as [NSView] { addSubview(view) }
        setAccessibilityElement(true); setAccessibilityRole(.popover); setAccessibilityLabel(title)
        rebuild()
        frame.size.height = 8 + 28 + 10 + 28 + 10 + listHeight + 12 + 32 + 12
    }
    required init?(coder: NSCoder) { fatalError() }
    var listHeight: CGFloat { CGFloat(max(1, min(Self.visibleRows, choices.count))) * Self.rowHeight }

    func filter(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        shown = query.isEmpty ? choices : choices.filter {
            ($0.title + " " + $0.subtitle).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains(query)
        }
        rebuild()
    }
    func toggle(_ id: String) {
        if let index = picked.firstIndex(of: id) { picked.remove(at: index) } else { picked.append(id); complete[id] = complete[id] ?? true }
        rebuild()
    }
    func toggleDone(_ id: String) { complete[id] = !(complete[id] ?? true); rebuild() }
    func commit() {
        guard !picked.isEmpty else { return }
        onAdd(picked.map { PlannerTaskPick(id: $0, complete: complete[$0] ?? true) })
    }

    func rebuild() {
        rows.forEach { $0.check.removeFromSuperview(); $0.done.removeFromSuperview() }
        rows = shown.map { task in
            let on = picked.contains(task.id)
            let trailing: CGFloat = showsComplete ? 70 : 0
            let width = Self.width - 2 * 20 - trailing
            let check = BlockButton(PlannerText.ellipsized(task.title, width: width - 26, font: NSFont.systemFont(ofSize: 13)), style: .check(on),
                                    label: task.title) { [weak self] in self?.toggle(task.id) }
            let done = BlockButton("Hecha", style: .check(complete[task.id] ?? true), label: "Completar «\(task.title)» en su origen") { [weak self] in
                self?.toggleDone(task.id)
            }
            done.isHidden = !showsComplete || !on
            list.addSubview(check); list.addSubview(done)
            return (check, done)
        }
        add.title = picked.isEmpty ? "Añadir" : "Añadir (\(picked.count))"; add.isEnabled = !picked.isEmpty
        needsLayout = true; list.needsDisplay = true
    }

    override func layout() {
        super.layout()
        close.frame = NSRect(x: Self.width - 8 - 28, y: 8, width: 28, height: 28)
        search.frame = NSRect(x: 20, y: 8 + 28 + 10, width: Self.width - 40, height: 28)
        scroll.frame = NSRect(x: 12, y: search.frame.maxY + 10, width: Self.width - 24, height: listHeight)
        list.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: max(listHeight, CGFloat(shown.count) * Self.rowHeight))
        for (index, row) in rows.enumerated() {
            let y = CGFloat(index) * Self.rowHeight
            let trailing: CGFloat = showsComplete ? 70 : 8
            row.check.frame = NSRect(x: 8, y: y + 2, width: list.frame.width - 8 - trailing, height: 20)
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
        BlockText.draw(heading, at: NSPoint(x: 20, y: 13), font: Self.titleFont, color: Theme.text)
    }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

/// The picker's rows: each task's subtitle under its checkbox, a hairline between rows, and «No hay tareas abiertas».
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
    }
}
