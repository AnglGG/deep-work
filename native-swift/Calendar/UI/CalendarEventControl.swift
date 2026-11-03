import AppKit

final class CalendarEventControl:NSButton {
    let event:CalendarEvent, segment:CalendarSegmentEntry?
    weak var screen:CalendarScreen?
    var anchor:NSPoint?, originalFrame=NSRect.zero, dragMode="move"
    override var isFlipped:Bool{true}
    init(event:CalendarEvent,segment:CalendarSegmentEntry?,screen:CalendarScreen) {
        self.event=event;self.segment=segment;self.screen=screen;super.init(frame:.zero)
        target=self;action=#selector(selectOccurrence);isBordered=false
        let prefix=segment == nil ? "Previsto":"Realizado"
        setAccessibilityLabel(prefix+" · "+event.title+" · "+event.start+"–"+event.end)
        toolTip=event.title + " · " + event.start + "–" + event.end + (segment.map { " · " + CalendarFormat.duration($0.elapsedMs) + " efectivos" } ?? "") + (segment?.source == "manual" ? " · Registro manual":"") + (segment?.plannedKey != nil ? " · Vinculado al plan":"");focusRingType = .none
    }
    required init?(coder:NSCoder){fatalError()}
    @objc func open(){screen?.openEditor(event,segment:segment)}
    @objc func selectOccurrence(){screen?.selectEvent(event,segment:segment)}
    var canEdit:Bool { segment.map{!$0.open} ?? event.ownedWithoutGuests }
    override func draw(_ dirtyRect:NSRect) {
        guard let screen else{return};let style=screen.style, kind=segment?.kind ?? screen.controller.workKind(event)
        let actual=segment != nil, readonly = !canEdit, filled = actual && kind=="deep"
        let background=filled ? style.foreground:style.soft
        background.setFill();NSBezierPath(roundedRect:bounds,xRadius:4,yRadius:4).fill()
        let foreground=filled ? style.background:kind=="hidden" ? style.muted:style.foreground
        (readonly || kind=="hidden" ? style.muted:actual ? style.line:style.foreground).setStroke()
        let border=NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:4,yRadius:4)
        if readonly || kind=="hidden" {border.setLineDash([3,2],count:2,phase:0)};border.stroke()
        let format=DateFormatter();format.dateFormat="HH:mm"
        let start=CalendarDates.parse(event.start).map(format.string) ?? "",end=CalendarDates.parse(event.end).map(format.string) ?? ""
        let title = event.title
        let minimal = bounds.height < 36, compact = bounds.height < 55
        if !minimal {
            style.text(start+"–"+end,in:NSRect(x:6,y:4,width:bounds.width-12,height:16),size:compact ? 12:11,color:foreground)
        }
        let titleY: CGFloat = minimal ? 3 : compact ? 18 : 21
        style.text(title, in: NSRect(x:6,y:titleY,width:bounds.width-12,height:min(32,max(16,bounds.height-titleY-(compact ? 3 : 23)))),
            color:foreground,weight:.medium,wrap:true)
        if !compact,let segment {style.text((segment.open ? "En curso · " : "") + CalendarFormat.duration(segment.elapsedMs)+" efectivos",in:NSRect(x:6,y:bounds.height-19,width:bounds.width-12,height:17),size:11,color:foreground)}
        if screen.plansByKey[event.planKey]?.outcome=="complete" || segment?.completed == true {
            let mark=NSRect(x:bounds.width-22,y:bounds.height-21,width:16,height:16)
            if !actual {NSColor(red:0.83,green:0.96,blue:0.60,alpha:1).setFill();NSBezierPath(roundedRect:mark,xRadius:3,yRadius:3).fill()}
            (filled ? style.background : style.success).setStroke()
            let check=NSBezierPath();check.move(to:NSPoint(x:mark.minX+3,y:mark.minY+8))
            check.line(to:NSPoint(x:mark.minX+7,y:mark.minY+12));check.line(to:NSPoint(x:mark.minX+14,y:mark.minY+4));check.lineWidth=1.5;check.stroke()
        }
        if segment == nil, !compact, let plan = screen.plansByKey[event.planKey], plan.elapsedMs > 0 { style.text("Vinculado · "+CalendarFormat.duration(plan.elapsedMs),in:NSRect(x:6,y:bounds.height-19,width:bounds.width-28,height:17),size:11,color:foreground) }
        if canEdit {foreground.withAlphaComponent(0.5).setFill();NSRect(x:bounds.midX-8,y:bounds.height-5,width:16,height:2).fill()}
        let linkedKey = screen.selectedSegment?.plannedKey ?? screen.selected?.planKey
        if linkedKey == (segment?.plannedKey ?? event.planKey) || window?.firstResponder === self || (screen.editor != nil && screen.editorNode() === self) {foreground.setStroke();let ring=NSBezierPath(rect:bounds.insetBy(dx:3,dy:3));ring.lineWidth=2;ring.stroke()}
    }
}
