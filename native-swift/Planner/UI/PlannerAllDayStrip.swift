import AppKit

/// Compact clickable strip for all-day Google Calendar events/blocks above the hour grid.
/// Stays hidden (`height = 0`) when there are no all-day items in the visible days, preserving the exact layout
/// of days without all-day events. Clicking an item opens its `PlannerBlockCard`.
final class PlannerAllDayStrip: NSView {
    static let top: CGFloat = 5, rowHeight: CGFloat = 22, rowGap: CGFloat = 3, inset: CGFloat = 6
    static let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
    var items: [PlannerItem] = [] { didSet { if items != oldValue { refresh() } } }
    var columns: PlannerGeometry? { didSet { refresh() } }
    let palette = PlannerPalette()
    var onOpen: (String) -> Void = { _ in }
    override var isFlipped: Bool { true }

    struct Pill: Equatable { var rect: NSRect; var item: PlannerItem }
    private(set) var pills: [Pill] = []
    private(set) var preferredHeight: CGFloat = 0

    func height(for geometry: PlannerGeometry) -> CGFloat {
        guard !items.isEmpty else { return 0 }
        var maxRows = 0
        for day in geometry.days {
            let next = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
            let count = items.filter { $0.start < next && $0.end > day }.count
            maxRows = max(maxRows, min(count, 3))
        }
        guard maxRows > 0 else { return 0 }
        return Self.top * 2 + CGFloat(maxRows) * Self.rowHeight + CGFloat(max(0, maxRows - 1)) * Self.rowGap
    }

    private func refresh() {
        pills = []
        guard let columns, !items.isEmpty else {
            preferredHeight = 0
            setAccessibilityElement(false)
            needsDisplay = true
            return
        }
        var maxRows = 0
        for (index, day) in columns.days.enumerated() {
            let next = columns.days.indices.contains(index + 1) ? columns.days[index + 1] : day.addingTimeInterval(86400)
            let dayItems = items.filter { $0.start < next && $0.end > day }
            maxRows = max(maxRows, min(dayItems.count, 3))
            let x = columns.columnX(index) + Self.inset
            let width = max(20, columns.columnWidth - Self.inset * 2)
            for (row, item) in dayItems.prefix(3).enumerated() {
                let y = Self.top + CGFloat(row) * (Self.rowHeight + Self.rowGap)
                pills.append(Pill(rect: NSRect(x: x, y: y, width: width, height: Self.rowHeight), item: item))
            }
        }
        preferredHeight = maxRows == 0 ? 0 : Self.top * 2 + CGFloat(maxRows) * Self.rowHeight + CGFloat(max(0, maxRows - 1)) * Self.rowGap
        removeAllToolTips()
        for pill in pills { addToolTip(pill.rect, owner: ("Todo el día · " + pill.item.title) as NSString, userData: nil) }
        setAccessibilityElement(!pills.isEmpty); setAccessibilityRole(.group)
        setAccessibilityLabel(pills.isEmpty ? nil : "Todo el día: " + pills.map(\.item.title).joined(separator: ", "))
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    func rect(for id: String) -> NSRect? { pills.first { $0.item.id == id }?.rect }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return pills.contains { $0.rect.contains(local) } ? self : nil
    }
    override func resetCursorRects() {
        for pill in pills { addCursorRect(pill.rect, cursor: .pointingHand) }
    }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let pill = pills.first(where: { $0.rect.contains(point) }) { onOpen(pill.item.id) }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard !pills.isEmpty else { return }
        palette.background.setFill(); bounds.fill()
        for pill in pills {
            let path = NSBezierPath(continuousRect: pill.rect.insetBy(dx: 0.5, dy: 0.5), radius: 6)
            palette.soft.setFill(); path.fill()
            (pill.item.color ?? palette.outline(pill.item.depth)).setStroke()
            path.lineWidth = 1.25; path.stroke()
            let title = PlannerText.compactTitle(pill.item.title, width: max(1, pill.rect.width - 14), font: Self.font)
            PlannerText.draw(title, x: pill.rect.minX + 7, top: pill.rect.minY, height: pill.rect.height, font: Self.font, color: palette.foreground)
        }
        palette.separator.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }
}
