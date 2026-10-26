import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

func adaptiveCalendarChecks(_ root:URL,_ checks:Checks) throws {
    for dark in [false,true] { for width in [420,560,1100,1440] {
        let storage=MemorySettings(), service=Service(), clock=Clock(), store=MemorySessions()
        let start=Calendar.current.startOfDay(for:Date(timeIntervalSince1970:clock.now/1000))
        let end=Calendar.current.date(byAdding:.day,value:1,to:start)!
        let first=event()
        var second=event("Segundo bloque",offset:7200);second.eventID="second"
        store.archive=SessionsArchive(configuration:SessionConfiguration(),active:nil,records:try visualRecords(first,second))
        let sessions=try makeSessions(storage:store,clock:clock)
        let days=(0..<4).map { index -> CalendarEvent in
            var value=event(index == 0 ? "Examen SEM — todo el día" : "Evento de día completo \(index+1)")
            value.eventID="all-day-\(index)"; value.allDay=true
            value.start=CalendarDates.text(start); value.end=CalendarDates.text(end); value.originalStart=value.start
            return value
        }
        var long=event("Evento largo con hora");long.eventID="long-timed"
        long.start=CalendarDates.text(start);long.end=CalendarDates.text(start.addingTimeInterval(23*3600));long.originalStart=long.start
        service.events=days+[first,long]
        let calendar=try controller(storage,service,sessions,clock);calendar.refresh()
        let size=NSSize(width:width,height:width==420 ? 520:800)
        let screen=CalendarScreen(controller:calendar,size:size,dark:dark,presentationNow:{Date(timeIntervalSince1970:clock.now/1000)})
        let window=NSWindow(contentRect:screen.bounds,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.contentView=screen;window.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
        screen.layoutSubtreeIfNeeded()
        let name="adaptive-\(dark ? "dark":"light")-\(width)", band=screen.sticky.allDay
        try checks.check(name+" real allDay only in separate band",band.count==4 && screen.timeline.nodes.allSatisfy{!$0.event.allDay})
        try checks.check(name+" timed 23h event stays timed",screen.timeline.nodes.contains{$0.event.eventID==long.eventID})
        try checks.check(name+" day grid centered and capped",screen.scroll.frame.width<=1000 && abs(screen.scroll.frame.midX-screen.bounds.midX)<1)
        try checks.check(name+" collapsed band only shows two rows",band.labels[0].filter{!$0.isHidden}.count==2)
        band.toggle.performClick(nil);screen.layoutSubtreeIfNeeded()
        try checks.check(name+" expanded band reaches every event",band.expanded && band.labels[0].allSatisfy{!$0.isHidden})
        try snapshot(screen,root.appendingPathComponent(name+"-expanded.png"))
        band.toggle.performClick(nil);screen.layoutSubtreeIfNeeded()
        let hour=Calendar.current.dateComponents([.hour,.minute],from:CalendarDates.parse(first.start)!)
        let expected=screen.timeline.header+(CGFloat(hour.hour ?? 0)+CGFloat(hour.minute ?? 0)/60)*64
        try checks.check(name+" timed geometry keeps 64 points per hour",screen.timeline.nodes.first{$0.event.eventID==first.eventID}?.frame.minY==expected)
        service.events=days+[first];screen.refresh()
        try snapshot(screen,root.appendingPathComponent(name+"-day.png"))
        if width>=740 {
            screen.buttons["week"]!.performClick(nil)
            try snapshot(screen,root.appendingPathComponent(name+"-week.png"))
            try checks.check(name+" week uses same allDay data",band.days.count==7 && screen.timeline.nodes.allSatisfy{!$0.event.allDay})
            screen.buttons["day"]!.performClick(nil)
        }
        var multi=days[0];multi.eventID="multi-day";multi.end=CalendarDates.text(Calendar.current.date(byAdding:.day,value:2,to:start)!)
        var canceled=days[1];canceled.cancelled=true
        var declined=days[2];declined.declined=true
        service.events=[multi,canceled,declined,first];calendar.setRange(start,week:true)
        window.setContentSize(NSSize(width:1100,height:800));screen.refresh()
        try checks.check(name+" exclusive end shows multi-day event on exactly two dates",band.days.flatMap{$0}.filter{$0.eventID==multi.eventID}.count==2)
        try checks.check(name+" canceled and declined days are excluded",band.days.flatMap{$0}.allSatisfy{!$0.cancelled && !$0.declined})
        screen.buttons["day"]!.performClick(nil);service.events=[first];screen.refresh()
        try checks.check(name+" empty allDay gives back vertical space",band.preferredHeight==0 && screen.timeline.header==50)
        screen.buttons["week"]!.performClick(nil)
        window.setContentSize(NSSize(width:420,height:520));screen.layoutSubtreeIfNeeded()
        try checks.check(name+" narrow resize exits week without a refresh",!calendar.week && screen.buttons["week"]!.isHidden)
        try checks.check(name+" resize recomputes event lanes",screen.timeline.nodes.allSatisfy{$0.frame.maxX<=screen.timeline.bounds.width})
        try checks.check(name+" presentation never writes external events",service.writes==0)
        try checks.check(name+" fixture remains hidden",!window.isVisible && !NSApp.isActive)
    }}
}
