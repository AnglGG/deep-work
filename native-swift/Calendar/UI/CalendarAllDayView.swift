import AppKit

final class CalendarAllDayBody: NSView { override var isFlipped: Bool { true } }
final class CalendarAllDayView: NSView {
    weak var screen: CalendarScreen?
    let viewport = NSScrollView(), body = CalendarAllDayBody()
    let toggle = CalendarButton("", action: {})
    var days: [[CalendarEvent]] = [], labels: [[NSTextField]] = []
    var expanded = false
    override var isFlipped: Bool { true }
    var count: Int { days.map(\.count).max() ?? 0 }
    var preferredHeight: CGFloat { count == 0 ? 0 : 22 + min(expanded ? 120 : 48, CGFloat(count) * 24) + (count > 2 ? 26 : 4) }
    override init(frame: NSRect) {
        super.init(frame:frame)
        viewport.documentView = body; viewport.drawsBackground = false; viewport.hasVerticalScroller = true
        addSubview(viewport); addSubview(toggle); toggle.plain = true; toggle.alignLeading = true
        toggle.handler = { [weak self] in
            guard let self, self.screen?.editor == nil else { return }
            self.expanded.toggle(); self.screen?.render()
        }
    }
    required init?(coder:NSCoder) { fatalError() }
    func reload(screen: CalendarScreen) {
        self.screen = screen
        let events = screen.controller.schedule.events.filter { $0.allDay && !$0.cancelled && !$0.declined }
        let next = (0..<(screen.controller.week ? 7 : 1)).map { day -> [CalendarEvent] in
            let start = Calendar.current.date(byAdding:.day,value:day,to:screen.controller.range.start)!
            let end = Calendar.current.date(byAdding:.day,value:1,to:start)!
            return events.filter { (CalendarDates.parse($0.start) ?? .distantFuture) < end && (CalendarDates.parse($0.end) ?? .distantPast) > start }
        }
        if next != days {
            days = next; labels.flatMap { $0 }.forEach { $0.removeFromSuperview() }
            labels = days.map { events in events.map { event in
                let label = NSTextField(labelWithString:event.title)
                label.font = .systemFont(ofSize:11,weight:.medium); label.lineBreakMode = .byTruncatingTail
                label.maximumNumberOfLines = 1
                let formatter = DateFormatter(); formatter.locale = Locale(identifier:"es_ES"); formatter.dateStyle = .medium
                let start = CalendarDates.parse(event.start).map(formatter.string) ?? event.start
                let end = CalendarDates.parse(event.end).map { formatter.string(from:$0.addingTimeInterval(-1)) } ?? event.end
                label.toolTip = event.title + " · Todo el día · " + start + (start == end ? "" : " → " + end)
                label.setAccessibilityLabel(label.toolTip!); body.addSubview(label); return label
            }}
        }
        isHidden = count == 0; toggle.isHidden = count <= 2
        toggle.title = expanded ? "Mostrar menos" : "Ver todos (\(days.reduce(0) { $0 + max(0, $1.count - 2) }) más)"
        toggle.setAccessibilityLabel(toggle.title); toggle.setAccessibilityExpanded(expanded); toggle.style = screen.style
        needsLayout = true; needsDisplay = true
    }
    override func layout() {
        super.layout()
        let height = max(0, preferredHeight - 22 - (count > 2 ? 26 : 4))
        viewport.frame = NSRect(x:0,y:22,width:bounds.width,height:height)
        body.frame.size = NSSize(width:viewport.contentSize.width,height:expanded ? CGFloat(count)*24 : height)
        let width = body.bounds.width / CGFloat(max(1,days.count))
        for (day,items) in labels.enumerated() { for (row,label) in items.enumerated() {
            label.isHidden = !expanded && row >= 2
            label.textColor = screen?.style.foreground; label.backgroundColor = screen?.style.soft ?? .clear
            label.drawsBackground = true
            label.frame = NSRect(x:CGFloat(day)*width+2,y:CGFloat(row)*24,width:max(0,width-4),height:21)
        }}
        toggle.frame = NSRect(x:0,y:viewport.frame.maxY,width:bounds.width,height:26)
    }
    override func draw(_ dirtyRect:NSRect) {
        screen?.style.text("Todo el día",in:NSRect(x:2,y:2,width:bounds.width-4,height:18),size:11,color:screen?.style.muted)
    }
}
