import AppKit

/// Compact clickable strip for all-day Google Calendar events/blocks above the hour grid.
/// Stays hidden (`height = 0`) when there are no all-day items in the visible days, preserving the exact layout
/// of days without all-day events. Clicking an item opens its `PlannerBlockCard`; with the keyboard, ⇥ reaches the strip, the
/// arrows go from one to another and ↵ opens it.
final class PlannerAllDayStrip: NSView, NSViewToolTipOwner {
    static let top: CGFloat = 5, rowHeight: CGFloat = 22, rowGap: CGFloat = 3, inset: CGFloat = 0
    static let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
    var items: [PlannerItem] = [] { didSet { if items != oldValue { refresh() } } }
    var columns: PlannerGeometry? { didSet { refresh() } }
    let palette = PlannerPalette()
    var onOpen: (String) -> Void = { _ in }
    override var isFlipped: Bool { true }

    /// `more`: the ones of that day with no row of their own; this row says how many and lists them.
    struct Pill: Equatable {
        var rect: NSRect, item: PlannerItem, more: [PlannerItem] = []
        var title: String { more.isEmpty ? item.title : "+\(more.count) más" }
        var help: String { "Todo el día · " + (more.isEmpty ? item.title : more.map(\.title).joined(separator: " · ")) }
        var spoken: String { more.isEmpty ? item.title + ", todo el día" + (item.asks ? ", falta algo" : "") : "\(more.count) más, todo el día: " + more.map(\.title).joined(separator: ", ") }
    }
    static let rows = 3
    private(set) var pills: [Pill] = []
    private(set) var preferredHeight: CGFloat = 0
    /// The one the keyboard is on, while the strip has it.
    private(set) var focused = 0 { didSet { if focused != oldValue { noteFocusRingMaskChanged() } } }
    /// Each one is a button for VoiceOver.
    final class Element: NSAccessibilityElement {
        var open: () -> Void = {}, place: () -> NSRect = { .zero }
        override func accessibilityFrame() -> NSRect { place() }
        override func accessibilityPerformPress() -> Bool { open(); return true }
    }
    private var elements: [Element] = []

    /// Each item over the days on screen that it takes, in the first row free all along; `rest`: those with no row, day by day.
    private func arrange(_ geometry: PlannerGeometry) -> (placed: [(item: PlannerItem, days: ClosedRange<Int>, row: Int)], rest: [Int: [PlannerItem]], rows: Int) {
        let days = geometry.days
        func ends(_ index: Int) -> Date { Calendar.current.date(byAdding: .day, value: 1, to: days[index]) ?? days[index].addingTimeInterval(86400) }
        // The long ones first, or a short one would cut them.
        let spans = items.compactMap { item -> (item: PlannerItem, days: ClosedRange<Int>)? in
            let on = days.indices.filter { item.start < ends($0) && item.end > days[$0] }
            return on.first.map { (item, $0...on.last!) }
        }.enumerated().sorted { ($0.element.days.lowerBound, -$0.element.days.count, $0.offset) < ($1.element.days.lowerBound, -$1.element.days.count, $1.offset) }.map(\.element)
        var taken = days.map { _ in Set<Int>() }, placed: [(PlannerItem, ClosedRange<Int>, Int)] = []
        for span in spans {
            let row = (0...).first { row in span.days.allSatisfy { !taken[$0].contains(row) } }!
            span.days.forEach { taken[$0].insert(row) }; placed.append((span.item, span.days, row))
        }
        // A day with more than fits says how many in its last row.
        let crowded = Set(days.indices.filter { (taken[$0].max() ?? -1) >= Self.rows })
        var rest: [Int: [PlannerItem]] = [:]
        placed = placed.filter { item, span, row in
            guard row >= Self.rows - 1, span.contains(where: crowded.contains) else { return true }
            span.forEach { rest[$0, default: []].append(item) }; return false
        }
        return (placed, rest, max(placed.map { $0.2 + 1 }.max() ?? 0, rest.isEmpty ? 0 : Self.rows))
    }
    func height(for geometry: PlannerGeometry) -> CGFloat { items.isEmpty ? 0 : Self.height(arrange(geometry).rows) }
    private static func height(_ rows: Int) -> CGFloat { rows == 0 ? 0 : top * 2 + CGFloat(rows) * rowHeight + CGFloat(rows - 1) * rowGap }

    private func refresh() {
        pills = []
        guard let columns, !items.isEmpty else {
            preferredHeight = 0
            elements = []; setAccessibilityElement(false)
            needsDisplay = true
            return
        }
        let (placed, rest, rows) = arrange(columns)
        func rect(_ days: ClosedRange<Int>, _ row: Int) -> NSRect {
            let x = columns.columnX(days.lowerBound) + Self.inset, last = columns.columnX(days.upperBound) + columns.itemSpan(days.upperBound).width
            return NSRect(x: x, y: Self.top + CGFloat(row) * (Self.rowHeight + Self.rowGap), width: max(20, last - x - Self.inset), height: Self.rowHeight)
        }
        pills = placed.map { Pill(rect: rect($0.days, $0.row), item: $0.item) }
            + rest.sorted { $0.key < $1.key }.map { day, items in Pill(rect: rect(day...day, Self.rows - 1), item: items[0], more: items.count > 1 ? items : []) }
        pills.sort { ($0.rect.minX, $0.rect.minY) < ($1.rect.minX, $1.rect.minY) }
        preferredHeight = Self.height(rows)
        removeAllToolTips()
        // AppKit does not keep the owner: a text made here would be gone when the pointer asks for it.
        for pill in pills { addToolTip(pill.rect, owner: self, userData: nil) }
        focused = min(focused, max(0, pills.count - 1))
        elements = pills.map { pill in
            let element = Element()
            element.setAccessibilityRole(.button); element.setAccessibilityLabel(pill.spoken); element.setAccessibilityParent(self)
            element.place = { [weak self] in self.flatMap { view in view.window?.convertToScreen(view.convert(pill.rect, to: nil)) } ?? .zero }
            element.open = { [weak self] in self?.open(pill) }
            return element
        }
        setAccessibilityElement(!pills.isEmpty); setAccessibilityRole(.group); setAccessibilityLabel(pills.isEmpty ? nil : "Todo el día")
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    func rect(for id: String) -> NSRect? { pills.first { $0.item.id == id || $0.more.contains { $0.id == id } }?.rect }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        pills.first { $0.rect.contains(point) }?.help ?? ""
    }
    func menu(for pill: Pill) -> NSMenu {
        let menu = NSMenu()
        for item in pill.more { menu.addItem(PlannerMenuItem(item.title, key: "", modifiers: []) { [weak self] in self?.onOpen(item.id) }) }
        return menu
    }
    /// Seam for the hidden checks: a menu on screen waits for a choice.
    lazy var popUp: (NSMenu, NSRect) -> Void = { [weak self] menu, rect in menu.popUp(positioning: menu.items.first, at: NSPoint(x: rect.minX, y: rect.maxY), in: self) }
    private func open(_ pill: Pill) { if pill.more.isEmpty { onOpen(pill.item.id) } else { popUp(menu(for: pill), pill.rect) } }

    override func accessibilityChildren() -> [Any]? { elements }
    // A click opens the card, which takes the keyboard by itself.
    override var acceptsFirstResponder: Bool { !pills.isEmpty && NSApp.currentEvent?.type != .leftMouseDown }
    override func becomeFirstResponder() -> Bool { announceFocus(); return true }
    override var focusRingMaskBounds: NSRect { pills.indices.contains(focused) ? pills[focused].rect : .zero }
    override func drawFocusRingMask() { NSBezierPath(continuousRect: focusRingMaskBounds, radius: 6).fill() }
    override var accessibilityFocusedUIElement: Any? { elements.indices.contains(focused) ? elements[focused] : self }
    private func announceFocus() { if elements.indices.contains(focused) { NSAccessibility.post(element: elements[focused], notification: .focusedUIElementChanged) } }
    override func keyDown(with event: NSEvent) {
        guard pills.indices.contains(focused), event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { super.keyDown(with: event); return }
        switch event.keyCode {
        case 36, 76, 49: if !event.isARepeat { open(pills[focused]) }
        case 124, 125: focused = min(pills.count - 1, focused + 1); announceFocus()
        case 123, 126: focused = max(0, focused - 1); announceFocus()
        default: super.keyDown(with: event)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return pills.contains { $0.rect.contains(local) } ? self : nil
    }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let pill = pills.first(where: { $0.rect.contains(point) }) { open(pill) }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard !pills.isEmpty else { return }
        for pill in pills {
            let path = NSBezierPath(continuousRect: pill.rect.insetBy(dx: 0.5, dy: 0.5), radius: 6)
            // Of his colour while something has to be done for it; once all is, it is only to be known.
            let asks = pill.more.isEmpty ? pill.item.asks : pill.more.contains(where: \.asks)
            (asks ? palette.asks : palette.soft).setFill(); path.fill()
            let title = PlannerText.compactTitle(pill.title, width: max(1, pill.rect.width - 14), font: Self.font)
            PlannerText.draw(title, x: pill.rect.minX + 7, top: pill.rect.minY, height: pill.rect.height, font: Self.font, color: asks ? palette.onAsks : pill.item.editable ? palette.foreground : palette.muted)
        }
    }
}
