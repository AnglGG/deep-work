import AppKit

extension CalendarEventControl {
    override func mouseDown(with event:NSEvent) {
        guard screen?.editor == nil else { return }; window?.makeFirstResponder(self);anchor=convert(event.locationInWindow,from:nil);originalFrame=frame
        if let anchor {dragMode=anchor.y<8 ? "start":anchor.y>bounds.height-8 ? "end":"move"}
    }
    override func mouseDragged(with event:NSEvent) {
        guard screen?.editor == nil, canEdit,let anchor,let parent=superview else{return}
        let point=parent.convert(event.locationInWindow,from:nil),delta=point.y-originalFrame.minY-anchor.y
        if screen?.controller.week == true,dragMode=="move",let timeline=parent as? CalendarTimeline {
            let days=((point.x-originalFrame.midX)/timeline.dayWidth).rounded()
            frame.origin.x=originalFrame.minX+days*timeline.dayWidth
        }
        let offset=(delta/CalendarGeometry.hour*60/5).rounded()*5/60*CalendarGeometry.hour
        if dragMode=="move"{frame.origin.y=originalFrame.minY+offset}
        else if dragMode=="start"{frame=NSRect(x:originalFrame.minX,y:originalFrame.minY+offset,width:originalFrame.width,height:max(5,originalFrame.height-offset))}
        else{frame.size.height=max(5,originalFrame.height+offset)}
    }
    override func mouseUp(with event:NSEvent) {
        guard anchor != nil, screen?.editor == nil else { return }; defer{anchor=nil}
        let delta=(dragMode=="end" ? frame.height-originalFrame.height:frame.minY-originalFrame.minY)/CalendarGeometry.hour*60
        let days=screen?.controller.week == true && dragMode=="move" ? Int(((frame.minX-originalFrame.minX)/(screen?.timeline.dayWidth ?? 1)).rounded()):0
        if abs(delta)<1 && days==0 {
            if event.clickCount > 1 { open() }
            else { screen?.selectEvent(self.event, segment: segment) }
            return
        }
        mutate(minutes:Double(delta),edge:dragMode,days:days)
    }
    func mutate(minutes:Double,edge:String,days:Int=0) {
        guard let screen,canEdit,let start=CalendarDates.parse(event.start),let end=CalendarDates.parse(event.end)else{return}
        let shiftedStart=Calendar.current.date(byAdding:.day,value:days,to:start) ?? start
        let shiftedEnd=Calendar.current.date(byAdding:.day,value:days,to:end) ?? end
        let a=CalendarDates.text(shiftedStart.addingTimeInterval(edge=="end" ? 0:minutes*60))
        let b=CalendarDates.text(shiftedEnd.addingTimeInterval(edge=="start" ? 0:minutes*60))
        if event.recurrent{var draft=event;draft.start=a;draft.end=b;screen.openEditor(event,segment:segment,draft:draft);return}
        screen.perform {
            if let segment{try screen.controller.editSegment(segment,title:event.title,start:a,end:b)}
            else{_ = try screen.controller.edit(event,title:event.title,start:a,end:b)}
        }
    }
    override func keyDown(with event:NSEvent) {
        if event.keyCode==36 || event.keyCode==49{selectOccurrence();return}
        if event.modifierFlags.contains(.option),[125,126].contains(event.keyCode){mutate(minutes:event.keyCode==126 ? -15:15,edge:event.modifierFlags.contains(.shift) ? "end":"move");return}
        if event.keyCode==51 || event.keyCode==117{open();screen?.editor?.remove();return}
        super.keyDown(with:event)
    }
}
