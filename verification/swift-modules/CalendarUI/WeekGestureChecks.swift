import AppKit
import CalendarDomain
@testable import CalendarUI

func weekGestureChecks(_ screen:CalendarScreen,_ window:NSWindow,_ service:Service,_ checks:Checks)throws{
    let original=service.events.first{$0.eventID=="essay"}!,date=CalendarDates.parse(original.start)!
    screen.frame.size.width=800;screen.controller.setRange(date,week:true);screen.refresh()
    let node=screen.timeline.nodes.first{$0.event.eventID=="essay"}!
    let point=node.convert(NSPoint(x:node.bounds.midX,y:node.bounds.midY),to:nil)
    func mouse(_ type:NSEvent.EventType,_ point:NSPoint)->NSEvent{
        NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,
            context:nil,eventNumber:0,clickCount:1,pressure:1)!
    }
    node.mouseDown(with:mouse(.leftMouseDown,point))
    let moved=NSPoint(x:point.x+screen.timeline.dayWidth,y:point.y)
    node.mouseDragged(with:mouse(.leftMouseDragged,moved));node.mouseUp(with:mouse(.leftMouseUp,moved))
    let expected=Calendar.current.date(byAdding:.day,value:1,to:date)!
    try checks.check("Local week drag moves one calendar day",CalendarDates.parse(service.events.first{$0.eventID=="essay"}!.start)==expected)
    screen.buttons["undo"]!.performClick(nil)
    try checks.check("Week drag undo restores occurrence date",service.events.first{$0.eventID=="essay"}!.start==original.start)
    screen.frame.size.width=560;screen.controller.setRange(date,week:false);screen.refresh()
}
