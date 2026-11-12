import Foundation
import Infrastructure
import Contracts
import Sessions
import CalendarDomain
import CalendarAdapter

/// Google that answers writes late: the main thread must never wait for it.
final class SlowTransport:GoogleTransport{
    let inner:FakeGoogle,delay:TimeInterval
    var failWrites=false
    private let lock=NSLock()
    private var running=0
    private(set) var writes=0,peak=0
    init(_ inner:FakeGoogle,delay:TimeInterval){self.inner=inner;self.delay=delay}
    func send(_ request:URLRequest)throws->GoogleResponse{
        guard request.url?.host != "oauth2.googleapis.com",request.httpMethod != "GET" else{return try inner.send(request)}
        lock.withLock{running += 1;writes += 1;peak=max(peak,running)}
        defer{lock.withLock{running -= 1}}
        Thread.sleep(forTimeInterval:delay)
        if failWrites{throw CalendarFailure.unavailable("down")}
        return try inner.send(request)
    }
}
func settle(_ timeout:TimeInterval=8,until done:()->Bool){
    let limit=Date().addingTimeInterval(timeout)
    while !done() && Date()<limit{RunLoop.current.run(until:Date().addingTimeInterval(0.02))}
}
func sessionIntents(_ reading:any SessionsReading)->[CalendarSessionIntent]{
    let records=reading.records()+(reading.snapshot().active.map{[$0]} ?? [])
    return records.flatMap{record in (record.segments ?? []).enumerated().compactMap{index,segment -> CalendarSessionIntent? in
        guard segment.removed != true else{return nil}
        return CalendarSessionIntent(sessionID:record.id,segmentIndex:index,objective:record.objective,start:segment.start,end:segment.end,elapsedMs:segment.elapsedMs)
    }}
}
func timed(_ work:()throws->Void)rethrows->TimeInterval{
    let start=ProcessInfo.processInfo.systemUptime;try work();return ProcessInfo.processInfo.systemUptime-start
}

/// Starting, pausing, resuming and finishing a session write to Google off the main thread.
func backgroundWriteChecks(_ root:URL,_ checks:Checks)throws{
    let directory=root.appendingPathComponent("background-writes"),document=CompatibleDocument.open(directory:directory)
    try document.calendarSettings().apply(SettingsPatch(["calendarEnabled":.bool(true),"calendarID":.string("cal")]))
    let clock=Clock(),sessions=try makeSessions(storage:document.sessions(),clock:clock)
    let google=FakeGoogle(),slow=SlowTransport(google,delay:0.5)
    let service=makeGoogleCalendarService(store:MemoryCredentials(),transport:slow,local:{nil},pollInterval:nil,background:true)
    let calendar=try makeCalendarController(directory:directory,service:service,reading:sessions,metadata:sessions,clock:{Date(timeIntervalSince1970:clock.now/1000)})
    func pending()->Bool{
        let records=sessions.records()+(sessions.snapshot().active.map{[$0]} ?? [])
        return records.contains{($0.segments ?? []).contains{$0.calendarSync?.values["calendarPending"] == .bool(true)}}
    }

    // Production starts with the list and the window saved on disk: warm them before measuring.
    let around=Date(timeIntervalSince1970:clock.now/1000)
    settle{(try? service.calendars()) != nil}
    settle{(try? service.read(start:around.addingTimeInterval(-3600),end:around.addingTimeInterval(7200),calendarIDs:["cal"])) != nil}

    try sessions.start(objective:"Bloque lento")
    let startTime=try timed{try calendar.reconcile(sessionIntents(sessions))}
    try checks.check("Starting a session does not wait for a slow Google (\(Int(startTime*1000)) ms)",startTime<0.2)
    try checks.check("The block is saved locally as pending before Google answers",pending())
    settle{!pending()}
    try checks.check("The pending block reaches Google once, in the background",!pending() && google.events.count==1
        && google.events.values.first?["summary"] as? String=="Deep work · Bloque lento")

    // Pause, resume and finish while the first requests are still on their way: quick to return, one request at a time, no duplicates.
    clock.now += 60000
    let flow=try timed{
        try sessions.pause();try calendar.reconcile(sessionIntents(sessions))
        clock.now += 5000;try sessions.resume();try calendar.reconcile(sessionIntents(sessions))
        clock.now += 30000;try sessions.finish();try calendar.reconcile(sessionIntents(sessions))
    }
    try checks.check("Pause, resume and finish do not wait for Google either (\(Int(flow*1000)) ms)",flow<0.3)
    settle{!pending() && slow.writes>=3}
    let segments=sessions.records().first?.segments ?? []
    let notes=google.events.values.compactMap{$0["description"] as? String}
    try checks.check("Every segment ends as one finished event, with no duplicates",!segments.isEmpty && google.events.count==segments.count
        && notes.count==segments.count && notes.allSatisfy{$0.contains("Minutos efectivos") && !$0.contains("En curso")})
    try checks.check("Google never receives two writes at once",slow.peak==1)

    // Google refuses: reported, still pending, nothing lost; the next pass writes it.
    var failures=0
    calendar.onFailure={_ in failures += 1}
    slow.failWrites=true
    try sessions.start(objective:"Sin red")
    try calendar.reconcile(sessionIntents(sessions))
    settle(20){failures>0}
    try checks.check("A refused write is reported and the block stays pending",failures==1 && pending() && google.events.count==1)
    slow.failWrites=false
    try calendar.synchronize()
    settle{!pending()}
    try checks.check("The next pass writes the pending block once",!pending() && google.events.count==2)
}
