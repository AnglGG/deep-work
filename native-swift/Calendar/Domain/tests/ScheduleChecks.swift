import Foundation
import Sessions
import CalendarDomain

func scheduleChecks(_ checks:Checks)throws{
    let settings=MemorySettings(),service=Service(),clock=Clock(),sessions=try makeSessions(storage:MemorySessions(),clock:Clock())
    let calendar=try controller(settings,service,sessions,clock);calendar.refresh()
    let original=event()
    let created=try calendar.create(title:original.title,start:original.start,end:original.end)
    try checks.check("Create and refresh",calendar.schedule.events.count==1 && calendar.canUndo)
    let edited=try calendar.edit(created,title:"New title",start:created.start,end:created.end)
    try checks.check("Edit updates event",service.events[0].title=="New title")
    try calendar.undo();try checks.check("Undo edit restores prior fields",service.events[0].title==created.title)
    let current=service.events[0];service.events[0].title="External"
    try checks.rejects("Concurrent edit conflicts"){_ = try calendar.edit(current,title:"Mine",start:current.start,end:current.end)}
    try checks.check("Conflict records explicit intent",calendar.conflict?.fields?.title=="Mine")
    try calendar.retryConflict();try checks.check("Explicit apply rereads current version",service.events[0].title=="Mine")
    var readonly=service.events[0];readonly.hasOtherAttendees=true
    try checks.rejects("Guests are readonly"){_ = try calendar.edit(readonly,title:"No",start:readonly.start,end:readonly.end)}
    var recurring=service.events[0];recurring.recurrent=true
    try checks.rejects("Recurring deletion rejected"){try calendar.delete(recurring)}
    try checks.rejects("Future occurrences rejected"){_ = try calendar.edit(recurring,title:"No",start:recurring.start,end:recurring.end,scope:"futureEvents")}
    try checks.rejects("Invalid range rejected"){_ = try calendar.create(title:"X",start:created.end,end:created.start)}
    let before=service.events[0];try calendar.delete(before);try checks.check("Delete confirmed",service.events.isEmpty)
    try calendar.undo();try checks.check("Undo delete recreates",service.events.count==1 && service.events[0].title==before.title)
    try checks.rejects("Overlap requires confirmation"){try calendar.moveFollowing(service.events[0],to:Date(),confirmed:false)}
    let moveBefore=service.events[0];try calendar.moveFollowing(moveBefore,to:CalendarDates.parse(moveBefore.start)!.addingTimeInterval(1800),confirmed:true)
    try checks.check("Move preserves duration and undo expires",calendar.canUndoOverlap && CalendarDates.parse(service.events[0].end)!.timeIntervalSince(CalendarDates.parse(service.events[0].start)!)==5400)
    try calendar.undoMoveFollowing();try checks.check("Undo following event",service.events[0].start==moveBefore.start)
    try calendar.updatePlan(service.events[0],priority:true,expectation:"  Finish chapter  ",outcome:"complete")
    try checks.check("Explicit result completes priority",calendar.priorityProgress.completed==1 && calendar.priorityProgress.total==1)
    try calendar.updatePlan(service.events[0],outcome:"partial");try checks.check("Partial is not completed",calendar.priorityProgress.completed==0)
    try calendar.updatePlan(service.events[0],clearOutcome:true);try checks.check("Result can return to review",calendar.plans().first?.outcome==nil)
    let plansBefore=settings.values;settings.fail=true
    try checks.rejects("Plan write failure propagates"){try calendar.updatePlan(service.events[0],outcome:"complete")}
    try checks.check("Plan rollback preserves confirmed metadata",settings.values==plansBefore && calendar.priorityProgress.completed==0)
    settings.fail=false;service.events=[];calendar.refreshSchedule()
    try checks.check("Missing external plan remains locally",calendar.plans().count==1 && calendar.plans()[0].current==nil)
    _ = edited
}
