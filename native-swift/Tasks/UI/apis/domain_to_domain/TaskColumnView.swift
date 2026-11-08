import AppKit

/// Tasks column: tabs Hoy · Mañana · Bandeja, the day's capacity and the rows. Pure presentation: inputs are
/// plain values set with `update`, every action leaves through a callback. The composition turns edits into a
/// confirmed `TaskWriteUnit` and feeds the resulting per-task states back.
public final class TaskColumnView: NSView {
    public private(set) var items: [TaskItem] = []
    public private(set) var today: Date
    public private(set) var states: [String: TaskRowState] = [:]
    /// AI screens: no completion checkbox, so it is not mistaken for a proposal's checkbox.
    public private(set) var aiMode = false
    public private(set) var capacity: TaskCapacity?
    public private(set) var tab: TaskTab = .today
    public let calendar: Calendar

    public var onComplete: (String) -> Void = { _ in }
    public var onEdit: (String, [TaskChange]) -> Void = { _, _ in }
    public var onStart: (String, Int?, Bool) -> Void = { _, _, _ in }
    public var onSelectTab: (TaskTab) -> Void = { _ in }
    public var onKeepMine: (String) -> Void = { _ in }

    let style: TaskStyle
    private(set) var tabButtons: [TaskTab: TaskButton] = [:]
    let scroll = NSScrollView()
    let document = TaskDocumentView()
    private(set) var rows: [String: TaskRowView] = [:]
    private(set) var listing: TaskListing
    private var expanded: Set<String> = []

    public init(frame: NSRect, today: Date, calendar: Calendar = .current, dark: Bool = false) {
        self.today = today; self.calendar = calendar; style = TaskStyle(dark: dark)
        listing = TaskListing(tab: .today, items: [], today: today, calendar: calendar)
        super.init(frame: frame)
        document.style = style
        for tab in TaskTab.allCases {
            let button = TaskButton(.tab(selected: tab == self.tab), title: tab.title, label: tab.title, style: style) { [weak self] in self?.select(tab) }
            addSubview(button); tabButtons[tab] = button
        }
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.borderType = .noBorder
        scroll.documentView = document
        addSubview(scroll)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Tareas")
        render()
    }
    required init?(coder: NSCoder) { fatalError() }
    public override var isFlipped: Bool { true }

    public func update(items: [TaskItem], today: Date, states: [String: TaskRowState] = [:], aiMode: Bool = false, capacity: TaskCapacity? = nil) {
        self.items = items; self.today = today; self.states = states; self.aiMode = aiMode; self.capacity = capacity
        render()
    }

    public func select(_ tab: TaskTab) {
        guard tab != self.tab else { return }
        self.tab = tab; render(); onSelectTab(tab)
    }

    public func setDark(_ dark: Bool) {
        style.dark = dark
        func invalidate(_ view: NSView) { view.needsDisplay = true; view.subviews.forEach(invalidate) }
        invalidate(self)
        for field in rows.values.compactMap(\.editor).flatMap({ [$0.title, $0.due, $0.duration] }) { field.textColor = style.foreground }
    }

    // MARK: Rendering

    static let tabsHeight: CGFloat = 40, capacityHeight: CGFloat = 40, sectionHeight: CGFloat = 28
    var showsCapacity: Bool { tab == .today && capacity != nil }

    func render() {
        listing = TaskListing(tab: tab, items: items, today: today, calendar: calendar)
        for (tab, button) in tabButtons {
            let count = TaskListing.openCount(tab, items: items, today: today, calendar: calendar)
            button.title = count > 0 ? "\(tab.title) \(count)" : tab.title
            button.kind = .tab(selected: tab == self.tab)
            button.setAccessibilityLabel(count == 1 ? "\(tab.title), 1 tarea" : "\(tab.title), \(count) tareas")
        }
        let todayKey = TaskText.dayKey(today, calendar), tomorrowKey = TaskText.dayKey(TaskText.shift(today, 1, calendar), calendar)
        var visible: [String: TaskRowView] = [:]
        for item in listing.sections.flatMap(\.items) {
            let row = rows[item.id] ?? makeRow(item)
            row.aiMode = aiMode; row.today = today
            row.configure(item: item, children: listing.children[item.id] ?? [], state: states[item.id], expanded: expanded.contains(item.id),
                          omitDay: tab == .tomorrow ? tomorrowKey : todayKey)
            visible[item.id] = row
        }
        for (id, row) in rows where visible[id] == nil { row.removeFromSuperview() }
        rows = visible
        document.sections = []; document.empty = nil
        needsDisplay = true
        layoutFrames()
    }

    private func makeRow(_ item: TaskItem) -> TaskRowView {
        let row = TaskRowView(item: item, today: today, calendar: calendar, compact: false, aiMode: aiMode, style: style)
        row.onComplete = { [weak self] in self?.onComplete($0) }
        row.onEdit = { [weak self] in self?.onEdit($0, $1) }
        row.onStart = { [weak self] in self?.onStart($0, $1, $2) }
        row.onKeepMine = { [weak self] in self?.onKeepMine($0) }
        row.onToggleSubtasks = { [weak self] id in
            guard let self else { return }
            if expanded.remove(id) == nil { expanded.insert(id) }
            render()
        }
        row.onResize = { [weak self] in self?.layoutRows() }
        row.onMove = { [weak self, weak row] step in if let self, let row { moveFocus(from: row, by: step) } }
        document.addSubview(row)
        return row
    }

    public override func layout() {
        super.layout()
        layoutFrames()
    }

    private func layoutFrames() {
        var x: CGFloat = 8
        for tab in TaskTab.allCases {
            let button = tabButtons[tab]!, width = style.width(button.title, style.font(12, .semibold)) + 24
            button.frame = NSRect(x: x, y: 6, width: width, height: 28); x += width + 4
        }
        let top = Self.tabsHeight + (showsCapacity ? Self.capacityHeight : 0)
        scroll.frame = NSRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))
        layoutRows()
    }

    func layoutRows() {
        let width = scroll.contentSize.width > 0 ? scroll.contentSize.width : bounds.width
        var y: CGFloat = 0
        var sections: [(String, CGFloat)] = []
        for section in listing.sections {
            if let title = section.title {
                sections.append((title + " · \(section.items.count)", y)); y += Self.sectionHeight
            }
            for item in section.items {
                guard let row = rows[item.id] else { continue }
                row.frame.size.width = width - 8  // the height depends on the width (stacked conflict)
                row.frame = NSRect(x: 4, y: y, width: width - 8, height: row.preferredHeight); y += row.preferredHeight
            }
            y += 6
        }
        document.sections = sections
        document.empty = listing.sections.isEmpty ? emptyText : nil
        document.frame = NSRect(x: 0, y: 0, width: width, height: max(y, scroll.contentSize.height))
        document.needsDisplay = true
    }

    var emptyText: String {
        switch tab {
        case .today: "Nada para hoy"
        case .tomorrow: "Nada para mañana"
        case .inbox: "La bandeja está vacía"
        }
    }

    /// Rows in display order, for keyboard moves.
    var orderedRows: [TaskRowView] { listing.sections.flatMap(\.items).compactMap { rows[$0.id] } }

    private func moveFocus(from row: TaskRowView, by step: Int) {
        let ordered = orderedRows
        guard let index = ordered.firstIndex(where: { $0 === row }), ordered.indices.contains(index + step) else { return }
        let next = ordered[index + step]
        window?.makeFirstResponder(next)
        next.scrollToVisible(next.bounds)
    }

    public override func draw(_ dirtyRect: NSRect) {
        style.background.setFill(); bounds.fill()
        style.line.setFill(); NSRect(x: 0, y: Self.tabsHeight - 1, width: bounds.width, height: 1).fill()
        guard showsCapacity, let capacity else { return }
        let parts = TaskText.capacityParts(capacity), over = parts.over != nil, font = style.digits(11)
        let overWidth = parts.over.map { style.width($0, font) + 12 } ?? 0
        let text = style.width(parts.full, font) <= bounds.width - 24 - overWidth ? parts.full : parts.short
        style.draw(text, in: NSRect(x: 12, y: Self.tabsHeight + 6, width: bounds.width - 24 - overWidth, height: 16), font: font, color: style.muted)
        if let excess = parts.over {
            style.draw(excess, in: NSRect(x: bounds.width - 12 - overWidth, y: Self.tabsHeight + 6, width: overWidth, height: 16), font: font,
                       color: style.danger, alignment: .right)
        }
        let track = NSRect(x: 12, y: Self.tabsHeight + 26, width: bounds.width - 24, height: 4)
        style.line.setFill(); NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
        let ratio = capacity.freeMinutes > 0 ? min(1, CGFloat(capacity.committedMinutes) / CGFloat(capacity.freeMinutes)) : (capacity.committedMinutes > 0 ? 1 : 0)
        (over ? style.danger : style.foreground).setFill()
        NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: track.width * ratio, height: 4), xRadius: 2, yRadius: 2).fill()
    }

    public override func accessibilityChildren() -> [Any]? {
        var children: [Any] = TaskTab.allCases.compactMap { tabButtons[$0] }
        if showsCapacity, let capacity {
            let element = NSAccessibilityElement.element(withRole: .staticText, frame: NSRect(x: 0, y: 0, width: 1, height: 1),
                                                         label: "Capacidad: " + TaskText.capacity(capacity), parent: self) as! NSAccessibilityElement
            children.append(element)
        }
        children.append(scroll)
        return children
    }
}

final class TaskDocumentView: NSView {
    var style = TaskStyle(dark: false)
    var sections: [(String, CGFloat)] = [] { didSet { needsDisplay = true } }
    var empty: String?
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        for (title, y) in sections {
            style.draw(title, in: NSRect(x: 14, y: y + 9, width: bounds.width - 28, height: 15), font: style.font(11, .semibold), color: style.muted)
        }
        if let empty {
            style.draw(empty, in: NSRect(x: 12, y: 40, width: bounds.width - 24, height: 17), font: style.font(12), color: style.muted, alignment: .center)
        }
    }
    override func isAccessibilityElement() -> Bool { false }
    /// Section titles and the empty message are read in place, between the rows.
    override func accessibilityChildren() -> [Any]? {
        func text(_ label: String, _ rect: NSRect) -> (CGFloat, Any) {
            let element = NSAccessibilityElement(); element.setAccessibilityRole(.staticText); element.setAccessibilityLabel(label)
            element.setAccessibilityParent(self); element.setAccessibilityFrameInParentSpace(rect)
            return (rect.minY, element)
        }
        var children = sections.map { text($0.0, NSRect(x: 14, y: $0.1 + 9, width: bounds.width - 28, height: 15)) }
        if let empty { children.append(text(empty, NSRect(x: 12, y: 40, width: bounds.width - 24, height: 17))) }
        children += subviews.map { ($0.frame.minY, $0 as Any) }
        return children.sorted { $0.0 < $1.0 }.map(\.1)
    }
}
