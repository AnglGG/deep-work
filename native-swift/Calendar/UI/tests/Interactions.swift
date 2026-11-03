import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

func interactionChecks(_ screen:CalendarScreen,_ window:NSWindow,_ service:Service,_ checks:Checks)throws {
    screen.buttons["new"]!.performClick(nil)
    let editor=screen.editor!;editor.title.stringValue="From native action"
    editor.start.dateValue=CalendarDates.parse(event().start)!;editor.end.dateValue=CalendarDates.parse(event().end)!
    editor.controls[0].performClick(nil)
    try checks.check("Native new/save action creates event",service.events.contains{$0.title=="From native action"} && screen.editor==nil)
    screen.buttons["undo"]!.performClick(nil)
    try checks.check("Native undo action removes created event",!service.events.contains{$0.title=="From native action"})
    let node=screen.timeline.nodes.first{$0.event.eventID=="essay"}!
    node.performClick(nil);screen.buttons["edit-plan"]!.performClick(nil);let edit=screen.editor!
    edit.priority.state = .on;edit.expectation.stringValue="Finish writing";edit.controls[0].performClick(nil)
    try checks.check("Native editor persists local priority",screen.controller.plans().first{$0.event.eventID=="essay"}?.priority==true)
    screen.buttons["complete"]!.performClick(nil)
    try checks.check("Native outcome action is explicit",screen.controller.priorityProgress.completed==1)
    let key=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.option],timestamp:0,windowNumber:window.windowNumber,
        context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:125)!
    let before=service.events.first{$0.eventID=="essay"}!.start
    screen.timeline.nodes.first{$0.event.eventID=="essay"}!.keyDown(with:key)
    try checks.check("Local NSEvent moves occurrence by fifteen minutes",CalendarDates.parse(service.events.first{$0.eventID=="essay"}!.start)!.timeIntervalSince(CalendarDates.parse(before)!)==900)
    screen.buttons["undo"]!.performClick(nil)
    screen.buttons["calendars"]!.performClick(nil);let chooser=screen.chooser!
    chooser.visible.forEach{$0.state = .off};chooser.buttons[0].performClick(nil)
    try checks.check("Native calendar picker preserves explicit empty",screen.controller.settings.visibleIDs.isEmpty && screen.timeline.nodes.isEmpty)
    try screen.controller.configure(enabled:true,visibleIDs:["work"]);screen.refresh()
    var guest=service.events[0];guest.hasOtherAttendees=true
    screen.openEditor(guest)
    try checks.check("Readonly event fields disabled",screen.editor?.title.isEnabled==false && screen.editor?.controls[0].isEnabled==true)
    screen.closeEditor()
    screen.dismissContext()
    let point=screen.timeline.convert(NSPoint(x:70,y:screen.timeline.header+12*64),to:nil)
    let down=NSEvent.mouseEvent(with:.leftMouseDown,location:point,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
    screen.timeline.mouseDown(with:down);screen.timeline.mouseUp(with:down)
    try checks.check("Local timeline click opens thirty-minute draft",screen.editor != nil && screen.editor!.end.dateValue.timeIntervalSince(screen.editor!.start.dateValue)==1800)
    screen.closeEditor()
    try weekGestureChecks(screen,window,service,checks)
    try checks.check("Actions keep fixture hidden and inactive",!window.isVisible && !NSApp.isActive)
}
