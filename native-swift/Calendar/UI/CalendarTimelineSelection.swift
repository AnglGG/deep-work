import AppKit

extension CalendarTimeline {
    override func mouseDown(with event:NSEvent) {
        guard let screen, screen.editor == nil, screen.controller.schedule.status=="ready" else{return}
        if screen.contextPanel.presented { screen.dismissContext(); return }
        let point=convert(event.locationInWindow,from:nil)
        let local=(point.x-42).truncatingRemainder(dividingBy:dayWidth)
        guard point.y>=header, point.x>=42 else{return}
        manualSelection = !screen.controller.week && local >= dayWidth/2
        if manualSelection && !screen.controller.canRegisterWork { return }
        anchor=point;dayIndex=Int((point.x-42)/dayWidth);updateSelection(point)
    }
    override func mouseDragged(with event:NSEvent){updateSelection(convert(event.locationInWindow,from:nil))}
    override func mouseUp(with event:NSEvent) {
        guard let screen, let anchor else{return}
        let point=convert(event.locationInWindow,from:nil),day=Calendar.current.date(byAdding:.day,value:dayIndex,to:screen.controller.range.start)!
        let a=Double((anchor.y-header)/CalendarGeometry.hour*60),b=abs(point.y-anchor.y)<3 ? nil:Optional(Double((point.y-header)/CalendarGeometry.hour*60))
        if let range=CalendarDates.selection(day:day,anchor:a,point:b) {
            let draft=CalendarEvent(calendarID:screen.controller.settings.destination,title:"",start:CalendarDates.text(range.start),end:CalendarDates.text(range.end))
            screen.openEditor(nil,draft:draft,manual:manualSelection)
        }
        self.anchor=nil
    }
    func updateSelection(_ point:NSPoint) {
        guard let anchor,let screen else{return}
        let day=Calendar.current.date(byAdding:.day,value:dayIndex,to:screen.controller.range.start)!
        guard let range=CalendarDates.selection(day:day,anchor:Double((anchor.y-header)/CalendarGeometry.hour*60),point:abs(point.y-anchor.y)<3 ? nil:Double((point.y-header)/CalendarGeometry.hour*60))else{return}
        let start=Calendar.current.dateComponents([.hour,.minute],from:range.start)
        selection=NSRect(x:42+CGFloat(dayIndex)*dayWidth+(manualSelection ? dayWidth/2:0)+2,y:header+(CGFloat(start.hour ?? 0)+CGFloat(start.minute ?? 0)/60)*CalendarGeometry.hour,
            width:dayWidth/(screen.controller.week ? 1:2)-4,height:range.end.timeIntervalSince(range.start)/3600*CalendarGeometry.hour)
        needsDisplay=true
    }
}
