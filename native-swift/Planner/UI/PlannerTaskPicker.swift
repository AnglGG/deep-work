import AppKit

/// «+ Añadir tarea» on a block: «Añadir tareas al bloque», the open tasks to add to its list. A pick only adds the task;
/// on a block already started or past (`allowDone`) each picked row also offers «Hecha» (complete it in its origin too),
/// always off until pressed; a block that has not started offers no «Hecha» at all. It only hands the picks back
/// (`onAdd`); the caller writes them.
/// VoiceOver hears the list's state too: the empty message is an accessible static text (`status`), the list is named
/// with its result count, and a change of search announces that count once the typing pauses («3 tareas»).
/// The rows keep their controls by task id: a toggle or a search never rebuilds them, so the focus stays on the row.
/// Tasks already planned in another block (`elsewhere`) stay out of the list until the search has text; then the ones
/// that match follow the others under «En otros bloques», each with where it is planned as its subtitle.
final class PlannerTaskPicker: NSView {
    static let width: CGFloat = 384, rowHeight: CGFloat = 40, visibleRows = 7
    /// The «En otros bloques» heading's band in the list.
    static let sectionHeight: CGFloat = 28
    static let title = "Añadir tareas al bloque", elsewhereTitle = "En otros bloques"
    /// How long the search must rest before its result count is announced.
    static let announceDelay: TimeInterval = 0.45
    let choices: [PlannerBlockDetail.Task]
    /// Whether picked rows offer «Hecha»: false for a block that has not started (nothing to complete yet).
    let allowDone: Bool
    /// The room each row keeps at its right for «Hecha» (none without it).
    var doneRoom: CGFloat { allowDone ? 70 : 0 }
    /// The empty list's message, as an accessible static text drawn where the rows would be; hidden while rows show.
    let status = PickerStatus()
    /// What the picker announced to VoiceOver (result counts after a search pauses), in order.
    private(set) var announcements: [String] = []
    private var announceTimer: Timer?
    private var lastQuery = ""
    /// The choices in no other block (shown without a search) and those already planned elsewhere (only with one).
    let free: [PlannerBlockDetail.Task], elsewhere: [PlannerBlockDetail.Task]
    private(set) var shown: [PlannerBlockDetail.Task]
    /// Each shown row's top in the list, and the «En otros bloques» heading's top when a row planned elsewhere shows.
    private(set) var rowTops: [CGFloat] = []
    private(set) var sectionTop: CGFloat?
    /// Picked task ids in the order they were picked, and those also to be completed (only by an explicit «Hecha»).
    private(set) var picked: [String] = []
    private(set) var complete: [String: Bool] = [:]
    var onAdd: ([PlannerTaskPick]) -> Void = { _ in }, onCancel: () -> Void = {}
    let search = PickerSearch()
    let scroll = NSScrollView(), list = PickerList()
    lazy var close = BlockButton("", style: .icon(.x), label: "Cerrar (esc)") { [weak self] in self?.onCancel() }
    lazy var cancel = BlockButton("Cancelar", style: .bordered) { [weak self] in self?.onCancel() }
    lazy var add = BlockButton("Añadir", style: .primary) { [weak self] in self?.commit() }
    /// The shown rows' controls, in the shown order; every task keeps its pair for the picker's life (`controls`).
    private(set) var rows: [(check: BlockButton, done: BlockButton)] = []
    private var controls: [String: (check: BlockButton, done: BlockButton)] = [:]
    /// Not in the system's popover: it draws its own ground and arrow, and its ✕.
    var floats = true { didSet { close.isHidden = !floats; needsDisplay = true } }
    var arrowY: CGFloat = 0 { didSet { needsDisplay = true } }
    var arrowRight = true { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .semibold)

    init(_ choices: [PlannerBlockDetail.Task], allowDone: Bool = true) {
        self.choices = choices; self.allowDone = allowDone
        free = choices.filter { $0.elsewhere == nil }; elsewhere = choices.filter { $0.elsewhere != nil }
        shown = free
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.documentView = list; list.picker = self
        list.addSubview(status)
        list.setAccessibilityElement(true); list.setAccessibilityRole(.list)
        search.onChange = { [weak self] text in self?.filter(text) }
        search.onEnter = { [weak self] in self?.commit() }
        for view in [search, scroll, close, cancel, add] as [NSView] { addSubview(view) }
        setAccessibilityElement(true); setAccessibilityRole(.popover); setAccessibilityLabel(Self.title)
        refresh()
        frame.size.height = 8 + 28 + 10 + 28 + 10 + listHeight + 12 + 32 + 12
    }
    required init?(coder: NSCoder) { fatalError() }
    /// The free choices' rows (at most seven); with choices planned elsewhere, room for at least their heading and two
    /// rows, so a search that finds them does not change the picker's size.
    var listHeight: CGFloat {
        let rows = max(1, min(Self.visibleRows, free.count), elsewhere.isEmpty ? 0 : 3)
        return CGFloat(rows) * Self.rowHeight
    }

    func filter(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        func matches(_ task: PlannerBlockDetail.Task) -> Bool {
            (task.title + " " + task.subtitle + " " + (task.elsewhere ?? "")).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains(query)
        }
        shown = query.isEmpty ? free : free.filter(matches) + elsewhere.filter(matches)
        refresh()
        if query != lastQuery { lastQuery = query; scheduleAnnouncement() }
    }
    /// «3 tareas», «1 tarea» or the empty message: what the list holds now.
    var resultSummary: String {
        shown.isEmpty ? emptyMessage : "\(shown.count) " + (shown.count == 1 ? "tarea" : "tareas")
    }
    /// The empty list's message: no open tasks, all planned elsewhere (without a search), or no match.
    var emptyMessage: String {
        choices.isEmpty ? "No hay tareas abiertas"
            : free.isEmpty && search.field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Todas están en otros bloques: búscalas" : "Ninguna tarea coincide"
    }
    /// The search changed: once it rests (`announceDelay`), VoiceOver hears the result count; typing on restarts the wait.
    private func scheduleAnnouncement() {
        announceTimer?.invalidate()
        announceTimer = Timer.scheduledTimer(withTimeInterval: Self.announceDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.announceResults() }
        }
    }
    func announceResults() {
        announceTimer?.invalidate(); announceTimer = nil
        guard window != nil else { return }
        let text = resultSummary
        announcements.append(text)
        NSAccessibility.post(element: NSApp.mainWindow ?? window as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { announceTimer?.invalidate(); announceTimer = nil }
        super.viewWillMove(toWindow: newWindow)
    }
    /// The subtitle a row shows: where it is planned, for a task in another block; else its project · origin.
    static func subtitle(_ task: PlannerBlockDetail.Task) -> String {
        (task.elsewhere ?? task.subtitle).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Picks or unpicks a task. A new pick is only added, never completed; the row the person toggled keeps the focus.
    func toggle(_ id: String) {
        if let index = picked.firstIndex(of: id) { picked.remove(at: index); complete[id] = nil } else { picked.append(id); complete[id] = false }
        refresh()
        if let check = controls[id]?.check, check.superview != nil { window?.makeFirstResponder(check) }
    }
    /// «Hecha» on a picked row: complete it in its origin too (or not again). The focus stays on that «Hecha».
    func toggleDone(_ id: String) {
        guard allowDone, picked.contains(id) else { return }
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
        var visible = Set<String>()
        var y: CGFloat = 0, tops: [CGFloat] = []
        sectionTop = nil
        rows = shown.map { task in
            visible.insert(task.id)
            let pair = controls[task.id] ?? makeControls(task)
            controls[task.id] = pair
            if task.elsewhere != nil, sectionTop == nil { sectionTop = y; y += Self.sectionHeight }
            tops.append(y); y += Self.rowHeight
            let on = picked.contains(task.id), done = complete[task.id] ?? false
            // Only what changed is set: a refresh never restyles a check to the value it has, so VoiceOver hears a
            // value change only from the row that flipped.
            if case let .check(was) = pair.check.style, was != on { pair.check.style = .check(on) }
            if case let .check(was) = pair.done.style, was != done { pair.done.style = .check(done) }
            let hidesDone = !on || !allowDone
            if pair.done.isHidden != hidesDone { pair.done.isHidden = hidesDone }
            let help = on ? "Se añadirá al bloque. Pulsa para quitarla" : "Pulsa para añadirla al bloque"
            if pair.check.accessibilityHelp() != help { pair.check.setAccessibilityHelp(help) }
            let doneHelp = done ? "Se completará en su origen al añadirla" : "Solo se añadirá al bloque; pulsa para completarla también"
            if pair.done.accessibilityHelp() != doneHelp { pair.done.setAccessibilityHelp(doneHelp) }
            if pair.check.superview !== list { list.addSubview(pair.check) }
            if allowDone { if pair.done.superview !== list { list.addSubview(pair.done) } } else if pair.done.superview != nil { pair.done.removeFromSuperview() }
            return pair
        }
        rowTops = tops
        for (id, pair) in controls where !visible.contains(id) { pair.check.removeFromSuperview(); pair.done.removeFromSuperview() }
        add.title = picked.isEmpty ? "Añadir" : "Añadir \(picked.count)"; add.isEnabled = !picked.isEmpty
        add.setAccessibilityLabel(picked.isEmpty ? "Añadir" : "Añadir \(picked.count) " + (picked.count == 1 ? "tarea" : "tareas") + " al bloque")
        status.text = shown.isEmpty ? emptyMessage : ""
        if status.isHidden != !shown.isEmpty { status.isHidden = !shown.isEmpty }
        list.setAccessibilityLabel("Tareas: " + resultSummary)
        needsLayout = true; list.needsDisplay = true
    }
    /// The accessible names: title and project · origin (and where it is planned, for a task in another block), on the
    /// row and on its «Hecha» alike.
    static func accessibleName(_ task: PlannerBlockDetail.Task) -> String {
        let parts = [task.subtitle, task.elsewhere ?? ""].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return (["«\(task.title)»"] + parts).joined(separator: ", ")
    }
    /// A task's pair, made once with what never changes for it (title and names); `refresh` sets only its values.
    private func makeControls(_ task: PlannerBlockDetail.Task) -> (check: BlockButton, done: BlockButton) {
        let id = task.id
        let title = PlannerText.ellipsized(task.title, width: Self.width - 2 * 20 - doneRoom - 26, font: NSFont.systemFont(ofSize: 13))
        let check = BlockButton(title, style: .check(false), label: Self.accessibleName(task)) { [weak self] in self?.toggle(id) }
        let done = BlockButton("Hecha", style: .check(false), label: "Marcar hecha: " + Self.accessibleName(task)) { [weak self] in self?.toggleDone(id) }
        done.isHidden = true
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
        list.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: max(listHeight, (rowTops.last ?? 0) + (rowTops.isEmpty ? 0 : Self.rowHeight)))
        for (index, row) in rows.enumerated() {
            let y = rowTops[index]
            row.check.frame = NSRect(x: 8, y: y + 2, width: list.frame.width - 8 - max(8, doneRoom), height: 20)
            row.done.frame = NSRect(x: list.frame.width - 8 - row.done.fittingWidth, y: y + 2, width: row.done.fittingWidth, height: 20)
        }
        status.frame = NSRect(x: 8, y: 8, width: list.frame.width - 16, height: 24)
        let footer = scroll.frame.maxY + 12
        add.frame = NSRect(x: Self.width - 20 - add.fittingWidth, y: footer, width: add.fittingWidth, height: 32)
        cancel.frame = NSRect(x: add.frame.minX - 8 - cancel.fittingWidth, y: footer, width: cancel.fittingWidth, height: 32)
    }
    override func draw(_ dirtyRect: NSRect) {
        if floats { Theme.drawPopover(NSBezierPath(continuousRect: bounds.insetBy(dx: 1, dy: 1), radius: 16)) }
        let tip = arrowRight ? bounds.maxX - 1 + 6 : bounds.minX + 1 - 6, base = arrowRight ? bounds.maxX - 1 : bounds.minX + 1
        if floats, arrowY > 14 && arrowY < bounds.height - 14 {
            let arrow = NSBezierPath(); arrow.move(to: NSPoint(x: base, y: arrowY - 7)); arrow.line(to: NSPoint(x: tip, y: arrowY)); arrow.line(to: NSPoint(x: base, y: arrowY + 7)); arrow.close()
            Theme.popBackground.setFill(); arrow.fill()
        }
        BlockText.draw(Self.title, at: NSPoint(x: 20, y: 13), font: Self.titleFont, color: Theme.text)
    }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

/// «Buscar tarea»: the system's search field.
final class PickerSearch: NSSearchField, NSSearchFieldDelegate {
    var field: NSSearchField { self }
    var onChange: (String) -> Void = { _ in }, onEnter: () -> Void = {}
    var text: String { get { stringValue } set { stringValue = newValue } }
    init() {
        super.init(frame: .zero)
        controlSize = .large; placeholderString = "Buscar tarea"; delegate = self; setAccessibilityLabel("Buscar tarea")
    }
    required init?(coder: NSCoder) { fatalError() }
    func controlTextDidChange(_ notification: Notification) { onChange(stringValue) }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
        onEnter(); return true
    }
}

/// The picker's rows: each task's subtitle under its checkbox, a hairline between rows, the «En otros bloques» heading
/// and the focused row's outline. The empty message is the picker's `status`, a subview.
final class PickerList: NSView {
    weak var picker: PlannerTaskPicker?
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let picker else { return }
        if picker.shown.isEmpty { return }
        let font = NSFont.systemFont(ofSize: 11)
        if let top = picker.sectionTop {
            if top > 0 { Theme.line.setFill(); NSRect(x: 8, y: top, width: bounds.width - 16, height: 1).fill() }
            BlockText.draw(PlannerTaskPicker.elsewhereTitle, at: NSPoint(x: 8, y: top + 10), font: NSFont.systemFont(ofSize: 11, weight: .semibold), color: Theme.text2)
        }
        for (index, task) in picker.shown.enumerated() where picker.rowTops.indices.contains(index) {
            let y = picker.rowTops[index], subtitle = PlannerTaskPicker.subtitle(task)
            if !subtitle.isEmpty {
                BlockText.draw(PlannerText.ellipsized(subtitle, width: bounds.width - 30 - max(8, picker.doneRoom), font: font), at: NSPoint(x: 30, y: y + 22), font: font, color: Theme.text2)
            }
            // A hairline between rows of a section; the heading starts the second.
            if index > 0, y != (picker.sectionTop.map { $0 + PlannerTaskPicker.sectionHeight } ?? -1) {
                Theme.line.setFill(); NSRect(x: 8, y: y, width: bounds.width - 16, height: 1).fill()
            }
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
            return NSRect(x: 2, y: control.frame.minY - 2, width: bounds.width - 4 - max(4, picker.doneRoom) - 2, height: PlannerTaskPicker.rowHeight - 1)
        }
        return control.frame.insetBy(dx: -4, dy: -3)
    }
}

/// The picker's empty message («No hay tareas abiertas», «Ninguna tarea coincide», «Todas están en otros bloques:
/// búscalas»): drawn in the list and read by VoiceOver as a static text.
final class PickerStatus: NSView {
    var text = "" { didSet { if text != oldValue { needsDisplay = true; setAccessibilityValue(text); setAccessibilityLabel(text) } } }
    override var isFlipped: Bool { true }
    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true); setAccessibilityRole(.staticText)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        BlockText.draw(text, at: NSPoint(x: 0, y: 3), font: NSFont.systemFont(ofSize: 13), color: Theme.text2)
    }
}
