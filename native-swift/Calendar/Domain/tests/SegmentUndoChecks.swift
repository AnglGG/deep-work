import Foundation
import Sessions
import CalendarDomain

func segmentUndoChecks(_ checks:Checks)throws{
    let settings=MemorySettings(),service=Service(),clock=Clock(),store=MemorySessions()
    let sessions=try makeSessions(storage:store,clock:clock,identify:{"segment-undo"})
    let calendar=try controller(settings,service,sessions,clock)
    try sessions.start(objective:"Two segments");clock.now += 60000;try sessions.pause()
    clock.now += 120000;try sessions.resume();clock.now += 60000;try sessions.finish()
    try reconcileSessions(calendar,sessions)
    let record=sessions.records()[0]
    try calendar.reconcileHistoryMutation(id:"remove-a",operation:"deleteSegment",before:record,after:nil,segmentIndex:0)
    try calendar.reconcileHistoryMutation(id:"remove-b",operation:"deleteSegment",before:record,after:nil,segmentIndex:1)
    try checks.check("Distinct segment operations retain independent compensations",settings.queue.count==2)
    try calendar.cancelDeletion(recordID:record.id,segmentIndex:1)
    let removed=VisibleSessions(sessions);removed.excluded=[record.id]
    let drainer=try CalendarController(storage:settings,deletions:settings,service:service,reading:removed,metadata:sessions)
    try drainer.synchronize()
    try checks.check("Undo second segment preserves first segment compensation",service.events.count==1 && service.events[0].url.hasSuffix("/2") && settings.queue.isEmpty)
    try checks.rejects("Segment deletion requires valid index"){try calendar.reconcileHistoryMutation(id:"invalid",operation:"deleteSegment",before:record,after:nil,segmentIndex:nil)}
}
