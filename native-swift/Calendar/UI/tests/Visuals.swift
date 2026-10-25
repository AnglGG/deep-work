import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

func snapshot(_ view:NSView,_ url:URL)throws{
    view.layoutSubtreeIfNeeded()
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(view.bounds.width*2),pixelsHigh:Int(view.bounds.height*2),
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    bitmap.size=view.bounds.size;view.cacheDisplay(in:view.bounds,to:bitmap)
    try bitmap.representation(using:.png,properties:[:])!.write(to:url)
}
func visualChecks(_ root:URL,_ checks:Checks)throws{
    for dark in [false,true]{for width in [560,420]{
        let storage=MemorySettings(),service=Service(),clock=Clock()
        let day=Calendar.current.startOfDay(for:Date()),nine=Calendar.current.date(bySettingHour:9,minute:0,second:0,of:day)!
        clock.now=nine.timeIntervalSince1970*1000
        var first=event("Estudiar SEM"),second=event("CutMax",offset:7200,minutes:60)
        first.start=CalendarDates.text(nine);first.end=CalendarDates.text(nine.addingTimeInterval(5400))
        second.eventID="access";second.start=CalendarDates.text(nine.addingTimeInterval(7200));second.end=CalendarDates.text(nine.addingTimeInterval(10800))
        service.events=[first,second]
        let store=MemorySessions();store.archive=SessionsArchive(configuration:SessionConfiguration(),active:nil,records:try visualRecords(first,second))
        let sessions=try makeSessions(storage:store,clock:clock),calendar=try controller(storage,service,sessions,clock)
        calendar.refresh();try calendar.updatePlan(first,priority:true,expectation:"Ejercicios 1–3",outcome:"complete")
        try calendar.updatePlan(second,priority:true,expectation:"Pantalla de acceso")
        let size=NSSize(width:width,height:width==560 ? 660:520),screen=CalendarScreen(controller:calendar,size:size,dark:dark)
        let window=NSWindow(contentRect:screen.bounds,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.appearance=NSAppearance(named:dark ? .darkAqua:.aqua);window.contentView=screen
        let name="\(dark ? "dark":"light")-\(width)"
        screen.selected=second;screen.render();screen.scroll.contentView.scroll(to:NSPoint(x:0,y:8*64+28))
        try snapshot(screen,root.appendingPathComponent(name+"-planning.png"))
        screen.openEditor(first);try snapshot(screen,root.appendingPathComponent(name+"-editor.png"))
        try checks.check(name+" editor fits content area",screen.editor!.frame.maxY<=screen.bounds.height && screen.editor!.frame.minY>=0)
        screen.closeEditor();var readonly=second;readonly.hasOtherAttendees=true;screen.openEditor(readonly)
        try snapshot(screen,root.appendingPathComponent(name+"-readonly.png"));screen.closeEditor()
        service.events[0].title="Cambio desde Calendario"
        do{_ = try calendar.edit(first,title:"My edit",start:first.start,end:first.end)}catch{}
        screen.render();try snapshot(screen,root.appendingPathComponent(name+"-conflict.png"))
        calendar.dismissConflict();screen.refresh()
        if width==560{screen.frame.size.width=800;screen.render();screen.buttons["week"]!.performClick(nil);try snapshot(screen,root.appendingPathComponent(name+"-week.png"));screen.buttons["day"]!.performClick(nil);screen.frame.size.width=560;screen.render()}
        try checks.check(name+" adaptive range and horizontal geometry",screen.timeline.frame.width<=screen.scroll.frame.width && calendar.week==false)
        try checks.check(name+" priority actions stay above footer",screen.buttons["complete"]!.frame.maxY<screen.bounds.height-50)
        try checks.check(name+" hidden fixture",!window.isVisible && !NSApp.isActive)
    }}
}
