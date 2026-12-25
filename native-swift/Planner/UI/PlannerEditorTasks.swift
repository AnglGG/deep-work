import AppKit

/// Always-visible multi-task checklist inside `PlannerBlockEditor`: search bar + counter on top, 28 pt single-line
/// rows below, initial selections grouped above a thin divider when opened, never reordered on click.
final class PlannerEditorTasks: NSView {
    static let pad: CGFloat = 8, searchHeight: CGFloat = 28, headerGap: CGFloat = 6, rowHeight: CGFloat = 28
    static let separatorHeight: CGFloat = 9, announceDelay: TimeInterval = 0.45

    private(set) var choices: [PlannerBlockDetail.Task] = []
    /// Task IDs that were selected when the section was first populated (keeps initial grouping stable).
    private var initialSelected: Set<String> = []
    private(set) var selectedIDs: [String] = []
    private(set) var shown: [PlannerBlockDetail.Task] = []
    private(set) var rowTops: [CGFloat] = []
    private(set) var separatorTop: CGFloat?
    private(set) var rows: [EditorTaskRow] = []
    private var controls: [String: EditorTaskRow] = [:]

    var onToggle: (PlannerBlockDetail.Task) -> Void = { _ in }
    var onExitTab: ((Bool) -> Void)?
    let search = PickerSearch()
    let scroll = NSScrollView(), list = EditorTasksList()
    let status = PickerStatus()
    private(set) var announcements: [String] = []
    private var announceTimer: Timer?, lastQuery = ""

    override var isFlipped: Bool { true }
    var hasSearchText: Bool { !search.stringValue.trimmingCharacters(in: .whitespaces).isEmpty }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 520, height: 120))
        search.controlSize = .regular
        search.onChange = { [weak self] text in self?.filter(text) }
        search.onEnter = { [weak self] in self?.toggleFirstMatch() }
        search.onDown = { [weak self] in self?.focusRow(0) }
        search.onEscape = { [weak self] in self?.clearSearchIfNeeded() ?? false }
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.borderType = .noBorder
        scroll.documentView = list; list.section = self
        list.addSubview(status)
        list.setAccessibilityElement(true); list.setAccessibilityRole(.list)
        addSubview(search); addSubview(scroll)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Tareas del bloque")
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
        needsDisplay = true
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

    func preferredHeight(maxRows: Int) -> CGFloat {
        let cap = max(3, min(7, maxRows))
        let count = max(1, min(cap, max(1, choices.count)))
        let sep: CGFloat = separatorTop != nil ? Self.separatorHeight : 0
        return Self.pad + Self.searchHeight + Self.headerGap + CGFloat(count) * Self.rowHeight + sep + Self.pad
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
        needsLayout = true; list.needsDisplay = true; needsDisplay = true
    }

    private func makeRow(_ task: PlannerBlockDetail.Task) -> EditorTaskRow {
        let row = EditorTaskRow(task: task) { [weak self] in self?.onToggle(task) }
        row.onArrow = { [weak self, weak row] step in if let self, let row { moveFromRow(row, step: step) } }
        row.onTab = { [weak self] back in self?.onExitTab?(back) }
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

    private var counterText: String? {
        guard !selectedIDs.isEmpty else { return nil }
        return selectedIDs.count == 1 ? "1 elegida" : "\(selectedIDs.count) elegidas"
    }

    override func layout() {
        super.layout()
        let innerW = bounds.width - 2 * Self.pad
        let counterW: CGFloat = counterText.map { PlannerText.width($0, NSFont.systemFont(ofSize: 12)) + 12 } ?? 0
        search.frame = NSRect(x: Self.pad, y: Self.pad, width: max(80, innerW - counterW), height: Self.searchHeight)
        let scrollTop = Self.pad + Self.searchHeight + Self.headerGap
        let scrollH = max(Self.rowHeight, bounds.height - scrollTop - Self.pad)
        scroll.frame = NSRect(x: Self.pad, y: scrollTop, width: innerW, height: scrollH)
        let contentH = max(scrollH, (rowTops.last ?? 0) + (rowTops.isEmpty ? Self.rowHeight : Self.rowHeight))
        list.frame = NSRect(x: 0, y: 0, width: max(1, scroll.contentSize.width), height: contentH)
        for (index, row) in rows.enumerated() {
            let y = rowTops[index]
            row.check.frame = NSRect(x: 4, y: y + 4, width: 22, height: 20)
        }
        status.frame = NSRect(x: 6, y: 4, width: max(1, list.frame.width - 12), height: 22)
    }

    override func draw(_ dirtyRect: NSRect) {
        let searchFocused = window?.firstResponder.map { ($0 as? NSView)?.isDescendant(of: search) == true } ?? false
        EditorTokens.drawField(bounds, focused: searchFocused)
        if let counter = counterText {
            let font = NSFont.systemFont(ofSize: 12)
            let w = PlannerText.width(counter, font)
            BlockText.draw(counter, at: NSPoint(x: bounds.width - Self.pad - w - 2, y: Self.pad + 6), font: font, color: EditorTokens.muted)
        }
    }
}

final class EditorTaskRow {
    let task: PlannerBlockDetail.Task
    let check: BlockButton
    var onArrow: (Int) -> Void = { _ in }
    var onTab: (Bool) -> Void = { _ in }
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
            if event.keyCode == 48 { onTab(event.modifierFlags.contains(.shift)); return true }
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
            let titleMaxW = max(20, bounds.width - titleX - (detailW > 0 ? detailW + 12 : 6))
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
