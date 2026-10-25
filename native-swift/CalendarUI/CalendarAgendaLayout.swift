import AppKit

final class CalendarAgendaContent: NSView {
    override var isFlipped: Bool { true }
}
extension CalendarAgendaView {
    func dayKey(_ event: CalendarEvent) -> String {
        guard let date = CalendarDates.parse(event.start) else { return event.start }
        return CalendarDates.text(Calendar.current.startOfDay(for: date))
    }
    func rememberScrollAnchor() {
        guard scrollAnchor == nil else { return }
        let top = scroll.contentView.bounds.minY
        if let row = rows.first(where: { $0.frame.maxY > top }) {
            scrollAnchor = (row.event.occurrenceKey, top - row.frame.minY)
        }
    }
    public override func layout() {
        super.layout()
        let offset = scroll.contentView.bounds.origin
        disclosure.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 28)
        refreshButton.frame = NSRect(x: bounds.width - 106, y: 44, width: 90, height: 28)
        scroll.frame = NSRect(x: 16, y: 80, width: bounds.width - 32, height: max(0, bounds.height - 106))
        guard expanded else { return }
        let height = max(scroll.contentSize.height, CGFloat(rows.count) * 82 + CGFloat(headers.count) * 32)
        content.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: height)
        var y: CGFloat = 0, last = ""
        for row in rows {
            let day = dayKey(row.event)
            if day != last {
                headers.first { $0.identifier?.rawValue == day }?.frame = NSRect(x: 0, y: y, width: content.bounds.width, height: 22)
                y += 32; last = day
            }
            row.frame = NSRect(x: 0, y: y, width: content.bounds.width, height: 78); y += 82
        }
        let anchor = scrollAnchor.flatMap { id, inset in rows.first { $0.event.occurrenceKey == id }.map { $0.frame.minY + inset } }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: min(max(0, anchor ?? offset.y), max(0, height - scroll.contentSize.height))))
        scrollAnchor = nil
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}
