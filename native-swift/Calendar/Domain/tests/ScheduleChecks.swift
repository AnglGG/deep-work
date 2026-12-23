import Foundation
import Sessions
import CalendarDomain

func scheduleChecks(_ checks:Checks)throws{
    let settings=MemorySettings(),service=Service(),clock=Clock(),sessions=try makeSessions(storage:MemorySessions(),clock:Clock())
    let calendar=try controller(settings,service,sessions,clock);calendar.refresh()
    let original=event()
    let created=try calendar.create(title:original.title,start:original.start,end:original.end)
    try checks.check("Create and refresh",calendar.schedule.events.count==1 && calendar.canUndo)
    func renamed(_ event:CalendarEvent,_ title:String)->CalendarEvent{var copy=event;copy.title=title;return copy}
    try calendar.update(created,to:renamed(created,"New title"))
    try checks.check("Edit updates event",service.events[0].title=="New title")
    try calendar.undo();try checks.check("Undo edit restores prior fields",service.events[0].title==created.title)
    let current=service.events[0];service.events[0].title="External"
    try checks.rejects("Concurrent edit conflicts"){_ = try calendar.update(current,to:renamed(current,"Mine"))}
    try checks.check("Conflict records explicit intent",calendar.conflict?.fields?.title=="Mine")
    var readonly=service.events[0];readonly.isOwn=false;readonly.editable=false
    try checks.rejects("Someone else's event is readonly"){_ = try calendar.update(readonly,to:renamed(readonly,"No"))}
    var recurring=service.events[0];recurring.recurrent=true
    try checks.rejects("Recurring deletion rejected"){try calendar.remove(recurring)}
    try checks.rejects("Invalid range rejected"){_ = try calendar.create(title:"X",start:created.end,end:created.start)}
    let before=service.events[0];try calendar.remove(before);try checks.check("Delete confirmed",service.events.isEmpty)
    try calendar.undo();try checks.check("Undo delete recreates",service.events.count==1 && service.events[0].title==before.title)
    try calendar.updatePlan(service.events[0],priority:true,expectation:"  Finish chapter  ",outcome:"complete")
    try checks.check("Explicit result completes priority",calendar.plans().first?.outcome=="complete" && calendar.plans().first?.priority==true)
    try calendar.updatePlan(service.events[0],outcome:"partial");try checks.check("Partial is not completed",calendar.plans().first?.outcome=="partial")
    try calendar.updatePlan(service.events[0],clearOutcome:true);try checks.check("Result can return to review",calendar.plans().first?.outcome==nil)
    let plansBefore=settings.values;settings.fail=true
    try checks.rejects("Plan write failure propagates"){try calendar.updatePlan(service.events[0],outcome:"complete")}
    try checks.check("Plan rollback preserves confirmed metadata",settings.values==plansBefore && calendar.plans().first?.outcome==nil)
    settings.fail=false;service.events=[];calendar.refreshSchedule()
    try checks.check("Missing external plan remains locally",calendar.plans().count==1 && calendar.plans()[0].current==nil)
}
