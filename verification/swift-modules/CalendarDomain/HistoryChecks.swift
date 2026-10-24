import Foundation
import Sessions
import CalendarDomain

func historyChecks(_ checks:Checks)throws{
    let settings=MemorySettings(),service=Service(),clock=Clock(),store=MemorySessions()
    let sessions=try makeSessions(storage:store,clock:clock,identify:{"history"}),reading=VisibleSessionsPlaceholder()
    reading.source=sessions
    let metadata=FailingMetadata(sessions)
    let calendar=try CalendarController(storage:settings,deletions:settings,service:service,reading:reading,metadata:metadata,
        clock:{Date(timeIntervalSince1970:clock.now/1000)})
    try sessions.start(objective:"History");clock.now += 120000;try sessions.finish();try calendar.synchronize()
    try checks.check("Reading restored segments never backfills Calendar",service.events.isEmpty)
    try reconcileSessions(calendar,reading)
    let before=sessions.records()[0];reading.excluded=[before.id]
    settings.fail=true
    try checks.rejects("History cannot acknowledge failed durable queue"){try calendar.reconcileHistoryMutation(id:"delete-1",operation:"delete",before:before,after:nil,segmentIndex:nil)}
    try checks.check("Failed history compensation leaves queue unchanged",settings.queue.isEmpty)
    settings.fail=false
    for _ in 0..<2{try calendar.reconcileHistoryMutation(id:"delete-1",operation:"delete",before:before,after:nil,segmentIndex:nil)}
    try checks.check("Journal replay deduplicates stable operation ID",settings.queue.count==1)
    service.fail=true;try checks.rejects("Compensation survives service failure"){try calendar.synchronize()}
    try checks.check("Failed service retains durable compensation",settings.queue.count==1)
    service.fail=false;try calendar.synchronize()
    let writes=service.writes
    try calendar.reconcileHistoryMutation(id:"delete-1",operation:"delete",before:before,after:nil,segmentIndex:nil)
    try calendar.synchronize()
    try checks.check("Crash after reconcile before acknowledgement safely replays",service.events.isEmpty && service.writes==writes)
    reading.excluded=[];metadata.fail=true
    try checks.rejects("Undo cannot acknowledge failed metadata"){try calendar.reconcileHistoryMutation(id:"undo-1",operation:"undo",before:nil,after:before,segmentIndex:nil)}
    metadata.fail=false
    for _ in 0..<2{try calendar.reconcileHistoryMutation(id:"undo-1",operation:"undo",before:nil,after:before,segmentIndex:nil)}
    try calendar.configure(enabled:false);service.permission = .denied
    try checks.rejects("Undo restoration reports missing permission while disconnected"){try calendar.synchronize()}
    service.permission = .fullAccess
    try calendar.synchronize();let restored=service.events.count
    try calendar.reconcileHistoryMutation(id:"undo-1",operation:"undo",before:nil,after:before,segmentIndex:nil)
    try calendar.synchronize()
    try checks.check("Undo replay restores one actual marker",restored==1 && service.events.count==restored)
    try checks.rejects("Unknown history operation rejected"){try calendar.reconcileHistoryMutation(id:"bad",operation:"other",before:before,after:nil,segmentIndex:nil)}
}
final class VisibleSessionsPlaceholder:SessionsReading{
    var source:(any SessionsReading)!,excluded:Set<String>=[]
    func records()->[SessionRecord]{source.records().filter{!excluded.contains($0.id)}}
    func snapshot()->SessionSnapshot{source.snapshot()}
}
final class FailingMetadata:SessionCalendarMetadata{
    let source:any SessionCalendarMetadata;var fail=false
    init(_ source:any SessionCalendarMetadata){self.source=source}
    func calendarMetadata(sessionID:String,segmentIndex:Int?)->CalendarSyncFields?{source.calendarMetadata(sessionID:sessionID,segmentIndex:segmentIndex)}
    func updateCalendarMetadata(sessionID:String,segmentIndex:Int?,fields:CalendarSyncFields)throws{
        if fail{throw CocoaError(.fileWriteUnknown)}
        try source.updateCalendarMetadata(sessionID:sessionID,segmentIndex:segmentIndex,fields:fields)
    }
}
