import Foundation
import Infrastructure
import Contracts
import Sessions
import CalendarDomain
import CalendarAdapter

func durableReplayChecks(_ root:URL,_ checks:Checks)throws{
    let directory=root.appendingPathComponent("durable-replay"),document=CompatibleDocument.open(directory:root.appendingPathComponent("durable-replay"))
    try document.calendarSettings().apply(SettingsPatch(["calendarEnabled":.bool(true),"calendarID":.string("work")]))
    let store=document.sessions(),clock=Clock(),sessions=try makeSessions(storage:store,clock:clock,identify:{"durable-ledger"})
    let backend=Backend(),service=EventKitCalendarService(authorization:{.fullAccess},request:{_ in},makeBackend:{backend})
    let calendar=try makeCalendarController(directory:directory,service:service,reading:sessions,metadata:sessions,clock:{Date(timeIntervalSince1970:clock.now/1000)})
    try sessions.start(objective:"Durable ledger");clock.now += 60000;try sessions.finish()
    let record=sessions.records()[0],segment=record.segments![0]
    try calendar.reconcile([CalendarSessionIntent(sessionID:record.id,segmentIndex:0,objective:record.objective,start:segment.start,end:segment.end,elapsedMs:segment.elapsedMs)])
    let before=sessions.records()[0],mutation=SessionHistoryMutation(id:"durable-delete",operation:.delete,before:before,after:nil)
    let archive=try store.load()
    try store.commitHistory(SessionsArchive(configuration:archive.configuration,active:nil,records:[]),mutation:mutation,expectedBefore:before)
    let journal=document.historyJournal(),pending=try journal.pendingHistoryMutations()
    try checks.check("History commit retains durable full before record",pending.count==1 && pending[0].before?.segments?.first?.calendarSync != nil)
    try calendar.reconcileHistoryMutation(pending[0])
    try JSONEncoder().encode(backend.events).write(to:root.appendingPathComponent("service-events.json"))
    let child=Process();child.executableURL=URL(fileURLWithPath:CommandLine.arguments[0]);child.arguments=[root.path,"--replay"]
    try child.run();child.waitUntilExit()
    try checks.check("New process safely replays reconcile-before-ack and drains compensation",child.terminationStatus==0)
}
func restoredReplay(_ root:URL,_ checks:Checks)throws{
    let directory=root.appendingPathComponent("durable-replay"),document=CompatibleDocument.open(directory:root.appendingPathComponent("durable-replay"))
    let sessions=try makeSessions(storage:document.sessions(),clock:Clock()),journal=document.historyJournal()
    let backend=Backend();backend.events=try JSONDecoder().decode([CalendarDomain.CalendarEvent].self,from:Data(contentsOf:root.appendingPathComponent("service-events.json")))
    let service=EventKitCalendarService(authorization:{.fullAccess},request:{_ in},makeBackend:{backend})
    let calendar=try makeCalendarController(directory:directory,service:service,reading:sessions,metadata:sessions)
    let pending=try journal.pendingHistoryMutations();try calendar.reconcileHistoryMutation(pending[0])
    try checks.check("Replayed durable compensation remains unique",try document.calendarDeletions().loadDeletions().count==1)
    try journal.acknowledgeHistoryMutation(id:pending[0].id)
    try checks.check("Ack follows durable compensation",try journal.pendingHistoryMutations().isEmpty && document.calendarDeletions().loadDeletions().count==1)
    try calendar.synchronize();try calendar.synchronize()
    try checks.check("Compensation retry removes only one marker",backend.events.isEmpty && (try document.calendarDeletions().loadDeletions()).isEmpty)
}
