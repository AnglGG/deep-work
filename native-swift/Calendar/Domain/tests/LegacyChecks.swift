import Foundation
import Sessions
import CalendarDomain

func legacyChecks(_ checks:Checks)throws{
    let settings=MemorySettings(),service=Service(),clock=Clock(),store=MemorySessions()
    var plan=event();plan.notes="Original notes";service.events=[plan]
    let raw:[String:Any]=["id":"legacy","objective":"Legacy","kind":"deep","mode":"timer","targetMs":5400000,
        "elapsedMs":1800000,"startedAt":CalendarDates.text(CalendarDates.parse(plan.start)!.addingTimeInterval(600)),
        "endedAt":CalendarDates.text(CalendarDates.parse(plan.start)!.addingTimeInterval(2400)),"phase":"finished","audioPaused":false,
        "calendarSync":["values":["plannedEvent":try JSONSerialization.jsonObject(with:JSONEncoder().encode(plan)),"calendarPending":true]]]
    let record=try JSONDecoder().decode(SessionRecord.self,from:JSONSerialization.data(withJSONObject:raw))
    store.archive=SessionsArchive(configuration:SessionConfiguration(),active:nil,records:[record])
    let sessions=try makeSessions(storage:store,clock:clock),reading=VisibleSessions(sessions)
    let calendar=try CalendarController(storage:settings,deletions:settings,service:service,reading:reading,metadata:sessions,clock:{Date(timeIntervalSince1970:clock.now/1000)})
    try calendar.synchronize()
    try checks.check("Legacy planned occurrence remains linked",service.events.count==1 && service.events[0].eventID==plan.eventID && service.events[0].title==plan.title)
    try checks.check("Legacy write retains original notes and marker",service.events[0].notes.contains("Original notes") && service.events[0].notes.contains("deepwork-session:legacy"))
    try calendar.queueDeletion(sessions.records()[0]);reading.excluded=["legacy"];try calendar.synchronize()
    try checks.check("Legacy delete restores original plan rather than deleting",service.events.count==1 && service.events[0].start==plan.start && service.events[0].notes==plan.notes)
    reading.excluded=[];try calendar.cancelDeletion(recordID:"legacy");try calendar.synchronize()
    try checks.check("Legacy undo replays linked actual interval",service.events.count==1 && service.events[0].start==record.startedAt)
    let before=service.writes;try calendar.synchronize();try checks.check("Legacy retry idempotent",service.writes==before)
    service.events=[];try calendar.cancelDeletion(recordID:"legacy")
    try checks.rejects("Missing original plan never creates duplicate"){try calendar.synchronize()}
    try calendar.resolveSyncConflict(calendar.syncConflicts[0],keepCalendar:true);try calendar.synchronize()
    try checks.check("Keep Calendar resolves missing linked occurrence",service.events.isEmpty && calendar.syncConflicts.isEmpty)
    var empty=event();empty.allDay=true;service.events=[empty];calendar.refresh()
    try checks.rejects("All-day events cannot start a session"){_ = try calendar.prepareStart(empty)}
}
