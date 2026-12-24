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
        var spoken: String { more.isEmpty ? item.title + ", todo el día" : "\(more.count) más, todo el día: " + more.map(\.title).joined(separator: ", ") }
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

    func height(for geometry: PlannerGeometry) -> CGFloat {
        guard !items.isEmpty else { return 0 }
        var maxRows = 0
        for day in geometry.days {
            let next = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
            let count = items.filter { $0.start < next && $0.end > day }.count
            maxRows = max(maxRows, min(count, Self.rows))
        }
        guard maxRows > 0 else { return 0 }
        return Self.top * 2 + CGFloat(maxRows) * Self.rowHeight + CGFloat(max(0, maxRows - 1)) * Self.rowGap
    }

    private func refresh() {
        pills = []
        guard let columns, !items.isEmpty else {
            preferredHeight = 0
            elements = []; setAccessibilityElement(false)
            needsDisplay = true
            return
        }
        var maxRows = 0
        for (index, day) in columns.days.enumerated() {
            let next = columns.days.indices.contains(index + 1) ? columns.days[index + 1] : day.addingTimeInterval(86400)
            let dayItems = items.filter { $0.start < next && $0.end > day }
            maxRows = max(maxRows, min(dayItems.count, Self.rows))
            let x = columns.columnX(index) + Self.inset
            let width = max(20, columns.itemSpan(index).width - Self.inset * 2)
            let shown = dayItems.count > Self.rows ? Self.rows - 1 : dayItems.count
            for (row, item) in dayItems.prefix(shown + 1).enumerated() {
                let y = Self.top + CGFloat(row) * (Self.rowHeight + Self.rowGap)
                pills.append(Pill(rect: NSRect(x: x, y: y, width: width, height: Self.rowHeight), item: item, more: row < shown ? [] : Array(dayItems.dropFirst(shown))))
            }
        }
        preferredHeight = maxRows == 0 ? 0 : Self.top * 2 + CGFloat(maxRows) * Self.rowHeight + CGFloat(max(0, maxRows - 1)) * Self.rowGap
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
            palette.soft.setFill(); path.fill()
            let title = PlannerText.compactTitle(pill.title, width: max(1, pill.rect.width - 14), font: Self.font)
            PlannerText.draw(title, x: pill.rect.minX + 7, top: pill.rect.minY, height: pill.rect.height, font: Self.font, color: pill.item.kind == .event || !pill.more.isEmpty ? palette.muted : palette.foreground)
        }
    }
}
