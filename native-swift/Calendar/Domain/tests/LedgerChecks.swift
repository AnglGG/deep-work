import Foundation
import Sessions
import CalendarDomain

func ledgerChecks(_ checks:Checks)throws{
    let settings=MemorySettings(),service=Service(),clock=Clock(),store=MemorySessions()
    let sessions=try makeSessions(storage:store,clock:clock,identify:{"ledger"})
    let reading=VisibleSessions(sessions)
    let calendar=try CalendarController(storage:settings,deletions:settings,service:service,reading:reading,metadata:sessions,clock:{Date(timeIntervalSince1970:clock.now/1000)})
    service.events=[event()];calendar.refresh()
    try sessionPreparation(for:sessions)!.startPrepared(calendar.preparedSession(service.events[0],objective:"Essay"));clock.now += 60000;try sessions.checkpoint();try reconcileSessions(calendar,reading)
    try checks.check("New planned segment leaves original unchanged",service.events.count==2 && service.events[0].title==event().title)
    try checks.check("Live marker separate from planned occurrence",service.events[1].url=="deepwork://session/ledger/1")
    let firstWrites=service.writes;try reconcileSessions(calendar,reading);try checks.check("Repeated sync idempotent",service.writes==firstWrites)
    clock.now += 30000;try sessions.pause();try reconcileSessions(calendar,reading)
    try checks.check("Pause writes effective time not plan",service.events[1].notes.contains("1,5") && service.events[0].start==event().start)
    try sessions.finish();try reconcileSessions(calendar,reading);let finished=sessions.records()[0]
    try sessions.undoFinish(recordID:finished.id);try reconcileSessions(calendar,reading);clock.now += 1000;try sessions.resume();clock.now += 10000;try sessions.pause();try reconcileSessions(calendar,reading)
    try checks.check("Undo finish resumes into distinct segment",service.events.filter{$0.url.hasPrefix("deepwork://session/")}.count==2)
    try sessions.resume();clock.now += 10000;try sessions.pause()
    let elapsed=sessions.snapshot().active!.elapsedMs
    let externalIndex=service.events.count-1
    let written=service.events[externalIndex].title
    service.events[externalIndex].title="External calendar edit";try checks.rejects("External segment edit is a conflict"){try reconcileSessions(calendar,reading)}
    try checks.check("Sync never overwrites external fields",service.events[externalIndex].title=="External calendar edit" && !calendar.syncConflicts.isEmpty)
    let conflict=calendar.syncConflicts.first!;try calendar.resolveSyncConflict(conflict,keepCalendar:true);try reconcileSessions(calendar,reading)
    try checks.check("Keep calendar does not alter effective time",sessions.snapshot().active!.elapsedMs==elapsed && calendar.syncConflicts.isEmpty)
    try sessions.finish();try checks.rejects("What was kept is not written over by the next change"){try reconcileSessions(calendar,reading)}
    try checks.check("It asks again instead",service.events[externalIndex].title=="External calendar edit" && calendar.syncConflicts.count==1)
    try calendar.resolveSyncConflict(calendar.syncConflicts[0],keepCalendar:true)
    service.events[externalIndex].title=written
    try calendar.queueDeletion(sessions.records()[0]);try calendar.queueDeletion(sessions.records()[0])
    try checks.check("Deletion queue deduplicates record",settings.queue.count==1)
    reading.excluded=["ledger"];try reconcileSessions(calendar,reading);try checks.check("Compensation deletes only actual markers",service.events.count==1 && service.events[0].eventID=="essay" && settings.queue.isEmpty)
    reading.excluded=[];try calendar.cancelDeletion(recordID:"ledger");try reconcileSessions(calendar,reading)
    try checks.check("Undo delete restores actual markers",service.events.count==3)
    let recovered=try makeSessions(storage:store,clock:clock)
    let restored=try controller(settings,service,recovered,clock);let count=service.events.count
    try reconcileSessions(restored,recovered);try checks.check("Reconstruction avoids duplicate writes",service.events.count==count)
}

final class VisibleSessions: SessionsReading {
    let source:any SessionsReading
    var excluded:Set<String>=[]
    init(_ source:any SessionsReading){self.source=source}
    func snapshot()->SessionSnapshot{source.snapshot()}
    func records()->[SessionRecord]{source.records().filter{!excluded.contains($0.id)}}
}
