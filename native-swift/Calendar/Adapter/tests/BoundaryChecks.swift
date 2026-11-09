import Foundation
import CalendarAdapter
import CalendarDomain

func boundaryChecks(_ checks:Checks)throws{
    let backend=Backend();var status=CalendarPermission.denied,constructions=0
    let service=EventKitCalendarService(authorization:{status},request:{completion in status = .fullAccess;completion(status)},makeBackend:{constructions += 1;return backend})
    try checks.check("Adapter lazy before explicit configuration",constructions==0)
    try checks.rejects("Denied access never constructs EventKit backend"){_ = try service.calendars()}
    try checks.check("Denied backend remains absent",constructions==0)
    status = .unknown;service.requestPermission{_ in}
    try checks.check("Explicit simulated permission request",service.permission == .fullAccess)
    _ = try service.read(start:Date(),end:Date().addingTimeInterval(60),calendarIDs:[])
    try checks.check("Empty visibles never query all calendars",backend.calls==0 && constructions==0)
    let event=CalendarEvent(calendarID:"work",title:"Block",start:"2026-10-24T09:00:00.000Z",end:"2026-10-24T10:00:00.000Z")
    let created=try service.save(event,replacing:nil)
    try checks.check("Injected backend exercised without personal EventKit",constructions==1 && backend.events.count==1)
    backend.events[0].title="External edit"
    try checks.rejects("Write boundary revalidates version"){_ = try service.save(created,replacing:created)}
    let current=backend.events[0];backend.events[0].hasOtherAttendees=true
    try checks.rejects("Write boundary revalidates ownership"){try service.delete(current)}
    backend.events[0].isOwn=false
    let foreign=backend.events[0];try checks.rejects("Foreign events stay read-only"){try service.delete(foreign)}
    backend.events[0].isOwn=true;var invited=backend.events[0];invited.title="Con invitados"
    let renamed=try service.save(invited,replacing:backend.events[0])
    try checks.check("Own events with guests are editable (Google notifies them)",renamed.title=="Con invitados" && backend.events[0].title=="Con invitados")
    backend.events[0].hasOtherAttendees=false;backend.events[0].recurrent=true
    try checks.rejects("Recurring event cannot be removed"){try service.delete(backend.events[0])}
    var moved=backend.events[0];moved.start="2026-10-24T09:15:00.000Z";moved.end="2026-10-24T10:15:00.000Z"
    let saved=try service.save(moved,replacing:backend.events[0])
    try checks.check("Single occurrence edit retains identity",saved.eventID==created.eventID && saved.recurrent)
    var notified=0;service.onChange={_ in notified += 1};backend.onChange();backend.onChange()
    RunLoop.current.run(until:Date().addingTimeInterval(0.4))
    try checks.check("Store notifications debounce and type",notified==1)
}
