import AppKit

final class CalendarTimeline: NSView {
    weak var screen: CalendarScreen?
    var manualSelection = false
    var selection: NSRect?, anchor: NSPoint?, dayIndex = 0
    var nodes: [CalendarEventControl] = []
    override var isFlipped: Bool { true }
    var header: CGFloat { (screen?.controller.week == true ? 28 : 50) + (screen?.sticky.allDay.preferredHeight ?? 0) }
    var dayWidth: CGFloat { (bounds.width-42)/CGFloat(screen?.controller.week == true ? 7:1) }
    func reload(plans supplied: [CalendarPlan]? = nil) {
        guard let screen else{return}
        let previous = nodes; nodes = []
        var used = Set<ObjectIdentifier>()
        let byID = Dictionary(grouping: previous, by: { $0.event.eventID })
        let controller=screen.controller, plans=supplied ?? controller.plans()
        var planned=plans.map(\.event)
        planned += controller.schedule.events.filter { event in !event.isSegment && !planned.contains(where:{$0.planKey==event.planKey}) }
        planned.removeAll { $0.allDay }
        let actual=controller.segmentEntries(plans: plans)
        for day in 0..<(controller.week ? 7:1) {
            let date=Calendar.current.date(byAdding:.day,value:day,to:controller.range.start)!
            let end=Calendar.current.date(byAdding:.day,value:1,to:date)!
            let entries=planned.map { ($0,nil as CalendarSegmentEntry?) } + actual.map { ($0.event,Optional($0)) }
            let matching=entries.filter { (CalendarDates.parse($0.0.end) ?? .distantPast)>date && (CalendarDates.parse($0.0.start) ?? .distantFuture)<end }
            let groups=controller.week ? [matching]:[matching.filter{$0.1==nil},matching.filter{$0.1 != nil}]
            for (column,group) in groups.enumerated() {
                for placed in CalendarLanes.layout(group.map(\.0)) {
                    let event=placed.event, segment=group.first{$0.0.eventID==event.eventID}?.1
                    let node = byID[event.eventID]?.first { old in old.event == event && old.segment == segment && !used.contains(ObjectIdentifier(old)) }
                        ?? CalendarEventControl(event:event,segment:segment,screen:screen)
                    let start=max(date,CalendarDates.parse(event.start) ?? date), finish=min(end,CalendarDates.parse(event.end) ?? end)
                    let minute=Calendar.current.dateComponents([.hour,.minute],from:start)
                    let y=header+(CGFloat(minute.hour ?? 0)+CGFloat(minute.minute ?? 0)/60)*CalendarGeometry.hour
                    let columns:CGFloat=controller.week ? 1:2, unit=dayWidth/columns
                    node.frame=NSRect(x:42+CGFloat(day)*dayWidth+(CGFloat(column)+CGFloat(placed.lane)/CGFloat(placed.count))*unit+2,
                        y:y,width:unit/CGFloat(placed.count)-4,height:max(28,finish.timeIntervalSince(start)/3600*CalendarGeometry.hour))
                    used.insert(ObjectIdentifier(node)); nodes.append(node)
                    if node.superview == nil { addSubview(node) }
                    node.needsDisplay = true
                }
            }
        }
        previous.filter { !used.contains(ObjectIdentifier($0)) }.forEach { $0.removeFromSuperview() }
        needsDisplay=true
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let screen else{return}; let style=screen.style, controller=screen.controller
        style.line.setStroke()
        for hour in 0...24 {
            style.line.setStroke();let y=header+CGFloat(hour)*CalendarGeometry.hour, line=NSBezierPath(); line.move(to:NSPoint(x:42,y:y));line.line(to:NSPoint(x:bounds.width,y:y));line.stroke()
            if hour<24 { style.text(String(format:"%02d:00",hour),in:NSRect(x:0,y:y-6,width:40,height:17),size:11,color:style.muted) }
        }
        let formatter=DateFormatter();formatter.locale=Locale(identifier:"es_ES");formatter.dateFormat="EEE d"
        for day in 0..<(controller.week ? 7:1) {
            let x=42+CGFloat(day)*dayWidth, date=Calendar.current.date(byAdding:.day,value:day,to:controller.range.start)!
            style.text(formatter.string(from:date),in:NSRect(x:x,y:5,width:dayWidth,height:20),centered:true)
            if !controller.week {
                for (index,text) in ["Previsto","Realizado"].enumerated(){style.text(text,in:NSRect(x:x+CGFloat(index)*dayWidth/2,y:28,width:dayWidth/2,height:18),color:style.muted,centered:true)}
            }
            if Calendar.current.isDate(date, inSameDayAs: screen.presentationNow()) {
                let now=screen.presentationNow(), minute=Calendar.current.component(.hour,from:now)*60+Calendar.current.component(.minute,from:now)
                let y=header+CGFloat(minute)/60*CalendarGeometry.hour
                style.foreground.setFill();NSRect(x:x,y:y,width:dayWidth,height:1).fill()
                NSBezierPath(ovalIn:NSRect(x:x-3,y:y-3,width:7,height:7)).fill()
                formatter.dateFormat="HH:mm"
                style.text("Ahora · "+formatter.string(from:now),in:NSRect(x:x+dayWidth-103,y:y<70 ? y+4:y-20,width:99,height:18),size:12)
                formatter.dateFormat="EEE d"
            }
        }
        if let selection { style.soft.setFill();selection.fill();style.foreground.setStroke();let path=NSBezierPath(rect:selection);path.setLineDash([4,3],count:2,phase:0);path.stroke() }
    }
}
