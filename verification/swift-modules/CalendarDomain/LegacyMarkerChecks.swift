import Foundation
import Sessions
import CalendarDomain

func legacyMarkerChecks(_ checks:Checks)throws{
    let settings=MemorySettings(),service=Service(),clock=Clock(),store=MemorySessions()
    let sessions=try makeSessions(storage:store,clock:clock,identify:{"old-marker"})
    try sessions.start(objective:"Migrated");clock.now += 60000;try sessions.finish()
    var raw=try JSONSerialization.jsonObject(with:JSONEncoder().encode(sessions.records()[0])) as! [String:Any]
    var segments=raw["segments"] as! [[String:Any]]
    segments[0]["compatibilityPayload"]=Data("{\"legacyMarker\":true,\"unknown\":42}".utf8).base64EncodedString()
    segments[0]["calendarSync"]=["values":["calendarPending":true]];raw["segments"]=segments
    let record=try JSONDecoder().decode(SessionRecord.self,from:JSONSerialization.data(withJSONObject:raw))
    store.archive=SessionsArchive(configuration:SessionConfiguration(),active:nil,records:[record])
    let restored=try makeSessions(storage:store,clock:clock),calendar=try controller(settings,service,restored,clock)
    try calendar.synchronize()
    try checks.check("Opaque legacy marker preserves original URL",service.events.count==1 && service.events[0].url=="deepwork://session/old-marker")
    let writes=service.writes;try calendar.synchronize()
    try checks.check("Legacy marker recovery never duplicates event",service.writes==writes)
    try checks.check("Subsecond EventKit precision follows legacy tolerance",CalendarDates.same("2026-10-24T14:00:00.555Z","2026-10-24T14:00:00.000Z") && !CalendarDates.same("2026-10-24T14:00:02.000Z","2026-10-24T14:00:00.000Z"))
}
