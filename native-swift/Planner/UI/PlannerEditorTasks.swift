import AppKit
import MotionSystem

/// Popover task picker opened from «＋ Añadir tarea» inside `PlannerBlockEditor`: search bar on top and 28 pt
/// checkable rows below, with no outer box or counter (the popover itself is the container). Toggling applies
/// immediately to the card; there is no «Añadir» button.
final class PlannerEditorTasks: NSView {
    static let width: CGFloat = 320
    static let pad: CGFloat = 10, searchHeight: CGFloat = 28, headerGap: CGFloat = 6, rowHeight: CGFloat = 28
    static let separatorHeight: CGFloat = 9, announceDelay: TimeInterval = 0.45

    /// Not in a system popover (hidden test windows): draws its own popover background.
    var floats = true { didSet { needsDisplay = true } }

    private(set) var choices: [PlannerBlockDetail.Task] = []
    private var initialSelected: Set<String> = []
    private(set) var selectedIDs: [String] = []
    private(set) var shown: [PlannerBlockDetail.Task] = []
    private(set) var rowTops: [CGFloat] = []
    private(set) var separatorTop: CGFloat?
    private(set) var rows: [EditorTaskRow] = []
    private var controls: [String: EditorTaskRow] = [:]

    var onToggle: (PlannerBlockDetail.Task) -> Void = { _ in }
    var onClose: () -> Void = {}
    let search = PickerSearch()
    let scroll = NSScrollView(), list = EditorTasksList()
    let status = PickerStatus()
    private(set) var announcements: [String] = []
    private var announceTimer: Timer?, lastQuery = ""

    override var isFlipped: Bool { true }
    var hasSearchText: Bool { !search.stringValue.trimmingCharacters(in: .whitespaces).isEmpty }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 220))
        search.controlSize = .regular
        search.onChange = { [weak self] text in self?.filter(text) }
        search.onEnter = { [weak self] in self?.toggleFirstMatch() }
        search.onDown = { [weak self] in self?.focusRow(0) }
        search.onEscape = { [weak self] in
            guard let self else { return false }
            if clearSearchIfNeeded() { return true }
            onClose(); return true
        }
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.borderType = .noBorder
        scroll.documentView = list; list.section = self
        list.addSubview(status)
        list.setAccessibilityElement(true); list.setAccessibilityRole(.list)
        addSubview(search); addSubview(scroll)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Añadir tareas")
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Sets the available tasks and initial selection (initially selected tasks appear first, above a thin divider).
    func configure(choices: [PlannerBlockDetail.Task], selected: [PlannerBlockDetail.Task]) {
        var combined = choices
        let known = Set(choices.map(\.id))
        for task in selected where !known.contains(task.id) { combined.insert(task, at: 0) }
        let selectedSet = Set(selected.map(\.id))
        let top = combined.filter { selectedSet.contains($0.id) }
        let rest = combined.filter { !selectedSet.contains($0.id) }
        self.choices = top + rest
        initialSelected = selectedSet
        selectedIDs = selected.map(\.id)
        filter(search.stringValue, announce: false)
    }

    /// Updates checked states without reordering rows.
    func updateSelected(_ selected: [PlannerBlockDetail.Task]) {
        selectedIDs = selected.map(\.id)
        let set = Set(selectedIDs)
        for row in rows { row.setChecked(set.contains(row.task.id)) }
        updateAccessibility()
        list.needsDisplay = true
    }

    func clearSearchIfNeeded() -> Bool {
        guard hasSearchText else { return false }
        search.stringValue = ""
        filter("")
        return true
    }

    func filter(_ text: String, announce: Bool = true) {
        let query = text.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        if query.isEmpty {
            shown = choices
        } else {
            shown = choices.filter {
                ($0.title + " " + $0.subtitle + " " + ($0.elsewhere ?? "")).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains(query)
            }
        }
        rebuildRows(showSeparator: query.isEmpty)
        if announce, query != lastQuery { lastQuery = query; scheduleAnnouncement() }
    }

    private func toggleFirstMatch() {
        guard let first = shown.first else { return }
        onToggle(first)
        if hasSearchText { search.field.selectText(nil) }
    }

    func focusRow(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        window?.makeFirstResponder(rows[index].check)
        rows[index].check.scrollToVisible(rows[index].check.bounds)
    }

    func moveFromRow(_ row: EditorTaskRow, step: Int) {
        guard let index = rows.firstIndex(where: { $0 === row }) else { return }
        let next = index + step
        if next < 0 { window?.makeFirstResponder(search.field); return }
        if rows.indices.contains(next) { focusRow(next) }
    }

    func preferredSize() -> NSSize {
        let count = max(1, min(8, max(1, choices.count)))
        let sep: CGFloat = separatorTop != nil ? Self.separatorHeight : 0
        let height = Self.pad + Self.searchHeight + Self.headerGap + CGFloat(count) * Self.rowHeight + sep + Self.pad
        return NSSize(width: Self.width, height: height)
    }

    private func rebuildRows(showSeparator: Bool) {
        let selectedSet = Set(selectedIDs)
        var nextRows: [EditorTaskRow] = [], tops: [CGFloat] = []
        var y: CGFloat = 0, sep: CGFloat? = nil, sawInitial = false
        for task in shown {
            let isInitial = initialSelected.contains(task.id)
            if showSeparator, sawInitial, !isInitial, sep == nil {
                sep = y; y += Self.separatorHeight
            }
            if isInitial { sawInitial = true }
            let row = controls[task.id] ?? makeRow(task)
            row.setChecked(selectedSet.contains(task.id))
            if row.check.superview !== list { list.addSubview(row.check) }
            tops.append(y); nextRows.append(row)
            y += Self.rowHeight
        }
        let shownSet = Set(shown.map(\.id))
        for (id, row) in controls where !shownSet.contains(id) { row.check.removeFromSuperview() }
        rows = nextRows; rowTops = tops; separatorTop = sep
        status.isHidden = !shown.isEmpty
        status.text = choices.isEmpty ? "No hay tareas abiertas" : "Ninguna tarea coincide"
        updateAccessibility()
        needsLayout = true; list.needsDisplay = true
    }

    private func makeRow(_ task: PlannerBlockDetail.Task) -> EditorTaskRow {
        let row = EditorTaskRow(task: task) { [weak self] in self?.onToggle(task) }
        row.onArrow = { [weak self, weak row] step in if let self, let row { moveFromRow(row, step: step) } }
        row.onEscape = { [weak self] in
            guard let self else { return }
            if !clearSearchIfNeeded() { onClose() }
        }
        row.check.onFocusChange = { [weak self] _ in self?.list.needsDisplay = true }
        controls[task.id] = row
        return row
    }

    var focusedRow: EditorTaskRow? {
        guard let responder = window?.firstResponder as? NSView else { return nil }
        return rows.first { $0.check === responder }
    }

    private func updateAccessibility() {
        let count = selectedIDs.count
        let chosen = count == 0 ? "" : ", \(count) " + (count == 1 ? "elegida" : "elegidas")
        list.setAccessibilityLabel("Tareas: \(shown.count)\(chosen)")
    }

    private func scheduleAnnouncement() {
        announceTimer?.invalidate()
        announceTimer = Timer.scheduledTimer(withTimeInterval: Self.announceDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.announceResults() }
        }
    }
    func announceResults() {
        announceTimer?.invalidate(); announceTimer = nil
        guard window != nil else { return }
        let text = shown.isEmpty ? status.text : "\(shown.count) " + (shown.count == 1 ? "tarea" : "tareas")
        announcements.append(text)
        NSAccessibility.post(element: NSApp.mainWindow ?? window as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { announceTimer?.invalidate(); announceTimer = nil }
        super.viewWillMove(toWindow: newWindow)
    }

    override func layout() {
        super.layout()
        let innerW = bounds.width - 2 * Self.pad
        search.frame = NSRect(x: Self.pad, y: Self.pad, width: max(80, innerW), height: Self.searchHeight)
        let scrollTop = Self.pad + Self.searchHeight + Self.headerGap
        let scrollH = max(Self.rowHeight, bounds.height - scrollTop - Self.pad)
        scroll.frame = NSRect(x: Self.pad, y: scrollTop, width: innerW, height: scrollH)
        let contentH = max(scrollH, (rowTops.last ?? 0) + Self.rowHeight)
        list.frame = NSRect(x: 0, y: 0, width: max(1, scroll.contentSize.width), height: contentH)
        for (index, row) in rows.enumerated() {
            let y = rowTops[index]
            row.check.frame = NSRect(x: 4, y: y + 4, width: 22, height: 20)
        }
        status.frame = NSRect(x: 6, y: 4, width: max(1, list.frame.width - 12), height: 22)
    }

    override func draw(_ dirtyRect: NSRect) {
        if floats { Theme.drawPopover(NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 16)) }
    }
}

final class EditorTaskRow {
    let task: PlannerBlockDetail.Task
    let check: BlockButton
    var onArrow: (Int) -> Void = { _ in }
    var onEscape: () -> Void = {}
    init(task: PlannerBlockDetail.Task, toggle: @escaping () -> Void) {
        self.task = task
        let detail = PlannerTaskPicker.subtitle(task)
        let label = detail.isEmpty ? "«\(task.title)»" : "«\(task.title)», \(detail)"
        check = BlockButton("", style: .check(false), label: label, action: toggle)
        check.focusRingType = .none
        check.onKey = { [weak self] event in
            guard let self else { return false }
            if event.keyCode == 125 { onArrow(1); return true }
            if event.keyCode == 126 { onArrow(-1); return true }
            if event.keyCode == 53 { onEscape(); return true }
            return false
        }
    }
    func setChecked(_ on: Bool) { check.style = .check(on) }
}

final class EditorTasksList: NSView {
    weak var section: PlannerEditorTasks?
    override var isFlipped: Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let section else { return }
        let point = convert(event.locationInWindow, from: nil)
        for (index, top) in section.rowTops.enumerated() where point.y >= top && point.y < top + PlannerEditorTasks.rowHeight {
            section.onToggle(section.shown[index])
            return
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let section, !section.shown.isEmpty else { return }
        let titleFont = NSFont.systemFont(ofSize: 13), detailFont = NSFont.systemFont(ofSize: 12)
        if let sep = section.separatorTop {
            Theme.line.setFill()
            NSRect(x: 6, y: sep + 4, width: max(0, bounds.width - 12), height: 1).fill()
        }
        let maxDetailW = floor(bounds.width * 0.4)
        for (index, task) in section.shown.enumerated() where section.rowTops.indices.contains(index) {
            let y = section.rowTops[index]
            let detail = PlannerTaskPicker.subtitle(task)
            let detailW = detail.isEmpty ? 0 : min(maxDetailW, PlannerText.width(detail, detailFont))
            let titleX: CGFloat = 28
            let titleMaxW = max(20, bounds.width - titleX - (detailW > 0 ? detailW + 10 : 6))
            let title = PlannerText.ellipsized(task.title, width: titleMaxW, font: titleFont)
            BlockText.draw(title, at: NSPoint(x: titleX, y: y + 6), font: titleFont, color: EditorTokens.ink)
            if !detail.isEmpty {
                let dText = PlannerText.ellipsized(detail, width: maxDetailW, font: detailFont)
                let dw = PlannerText.width(dText, detailFont)
                BlockText.draw(dText, at: NSPoint(x: bounds.width - 6 - dw, y: y + 7), font: detailFont, color: EditorTokens.muted)
            }
        }
        if let focused = section.focusedRow, let index = section.rows.firstIndex(where: { $0 === focused }), section.rowTops.indices.contains(index) {
            let rect = NSRect(x: 2, y: section.rowTops[index] + 1, width: bounds.width - 4, height: PlannerEditorTasks.rowHeight - 2)
            KeyboardFocus.outline(rect, radius: PlannerBlockCard.focusRadius)
        }
    }
}

/// Clean inline list of the block's selected tasks inside `PlannerBlockEditor`: project logo (or subtle dot) +
/// single-line title + hover/focus «×». No checkboxes on the card; scrolls past 6 tasks; one Tab stop with ↑/↓ and ⌫.
final class EditorBlockTasks: NSView {
    static let rowHeight: CGFloat = 28, maxVisibleRows = 6
    private(set) var tasks: [PlannerBlockDetail.Task] = []
    private(set) var rows: [EditorBlockTaskRow] = []
    private var rowByID: [String: EditorBlockTaskRow] = [:]

    var onRemove: (String) -> Void = { _ in }
    var onExitTab: ((Bool) -> Void)?

    let scroll = NSScrollView(), document = FlippedClipDocument()
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.borderType = .noBorder
        scroll.documentView = document
        addSubview(scroll)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }

    var preferredHeight: CGFloat {
        CGFloat(min(Self.maxVisibleRows, tasks.count)) * Self.rowHeight
    }

    var firstFocus: NSView? { rows.first }

    func update(_ next: [PlannerBlockDetail.Task]) {
        tasks = next
        var ordered: [EditorBlockTaskRow] = []
        let kept = Set(next.map(\.id))
        for (id, row) in rowByID where !kept.contains(id) {
            row.removeFromSuperview()
            rowByID.removeValue(forKey: id)
        }
        for task in next {
            let row = rowByID[task.id] ?? makeRow(task)
            row.task = task
            if row.superview !== document { document.addSubview(row) }
            ordered.append(row)
        }
        rows = ordered
        needsLayout = true
    }

    func focusRow(at index: Int) -> Bool {
        guard rows.indices.contains(index) else { return false }
        let row = rows[index]
        let ok = window?.makeFirstResponder(row) == true
        row.scrollToVisible(row.bounds)
        return ok
    }

    private func makeRow(_ task: PlannerBlockDetail.Task) -> EditorBlockTaskRow {
        let row = EditorBlockTaskRow(task: task)
        row.onRemove = { [weak self] in self?.onRemove(task.id) }
        row.onArrow = { [weak self, weak row] step in
            guard let self, let row, let idx = rows.firstIndex(where: { $0 === row }) else { return }
            let next = idx + step
            if rows.indices.contains(next) { _ = focusRow(at: next) }
        }
        row.onTab = { [weak self] back in self?.onExitTab?(back) }
        rowByID[task.id] = row
        return row
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        scroll.hasVerticalScroller = tasks.count > Self.maxVisibleRows
        let contentW = max(1, scroll.contentSize.width)
        let contentH = max(bounds.height, CGFloat(tasks.count) * Self.rowHeight)
        document.frame = NSRect(x: 0, y: 0, width: contentW, height: contentH)
        for (index, row) in rows.enumerated() {
            row.frame = NSRect(x: 0, y: CGFloat(index) * Self.rowHeight, width: contentW, height: Self.rowHeight)
        }
    }
}

final class FlippedClipDocument: NSView {
    override var isFlipped: Bool { true }
}

final class EditorBlockTaskRow: NSView {
    var task: PlannerBlockDetail.Task { didSet { refreshMeta(); needsDisplay = true } }
    var onRemove: () -> Void = {}
    var onArrow: (Int) -> Void = { _ in }
    var onTab: (Bool) -> Void = { _ in }

    lazy var remove = BlockButton("", style: .icon(.x), label: "Quitar «\(task.title)»") { [weak self] in self?.onRemove() }
    private var hovered = false { didSet { if hovered != oldValue { updateRemove(); needsDisplay = true } } }
    private var focused = false { didSet { if focused != oldValue { updateRemove(); needsDisplay = true } } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    init(task: PlannerBlockDetail.Task) {
        self.task = task
        super.init(frame: .zero)
        addSubview(remove)
        remove.isHidden = true
        setAccessibilityElement(true); setAccessibilityRole(.group)
        refreshMeta()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func refreshMeta() {
        let detail = PlannerTaskPicker.subtitle(task)
        toolTip = detail.isEmpty ? task.title : "\(task.title)\n\(detail)"
        setAccessibilityLabel(detail.isEmpty ? task.title : "\(task.title), \(detail)")
        remove.setAccessibilityLabel("Quitar «\(task.title)»")
        let action = NSAccessibilityCustomAction(name: "Quitar del bloque") { [weak self] in self?.onRemove(); return true }
        setAccessibilityCustomActions([action])
    }

    private func updateRemove() { remove.isHidden = !(hovered || focused) }

    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area); tracking = area
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { focused = true; scrollToVisible(bounds) }
        return ok
    }
    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { focused = false }
        return ok
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 { onRemove(); return }
        if event.keyCode == 125 { onArrow(1); return }
        if event.keyCode == 126 { onArrow(-1); return }
        if event.keyCode == 48 { onTab(event.modifierFlags.contains(.shift)); return }
        super.keyDown(with: event)
    }

    override func layout() {
        super.layout()
        remove.frame = NSRect(x: bounds.width - 24, y: 2, width: 24, height: 24)
    }

    override func draw(_ dirtyRect: NSRect) {
        if focused {
            KeyboardFocus.outline(bounds.insetBy(dx: 0.5, dy: 0.5), radius: 7)
        }
        // Icon slot: x = 0..16 (aligns with x = 20 on the sheet).
        let iconRect = NSRect(x: 0, y: 6, width: 16, height: 16)
        if let logo = task.logo {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: iconRect, xRadius: 4, yRadius: 4).addClip()
            logo.draw(in: iconRect)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            EditorTokens.muted.setFill()
            NSBezierPath(ovalIn: NSRect(x: iconRect.midX - 3, y: iconRect.midY - 3, width: 6, height: 6)).fill()
        }
        // Title starts at x = 24 (aligns with x = 44 on the sheet).
        let titleFont = NSFont.systemFont(ofSize: 13)
        let titleX: CGFloat = 24
        let trailingRoom: CGFloat = remove.isHidden ? 4 : 28
        let title = PlannerText.ellipsized(task.title, width: max(20, bounds.width - titleX - trailingRoom), font: titleFont)
        BlockText.draw(title, at: NSPoint(x: titleX, y: 6), font: titleFont, color: EditorTokens.ink)
    }
}
