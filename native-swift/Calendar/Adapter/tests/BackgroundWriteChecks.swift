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
    try checks.check("Starting a session does not wait for a slow Google (\(Int(startTime*1000)) ms)",inTime(startTime,under:0.2))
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
    try checks.check("Pause, resume and finish do not wait for Google either (\(Int(flow*1000)) ms)",inTime(flow,under:0.3) && pending())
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

/// Blocks (BloqueGestos): create, move, delete and «Deshacer» read at once and reach Google in the background, in order.
func backgroundBlockChecks(_ root:URL,_ checks:Checks)throws{
    let directory=root.appendingPathComponent("background-blocks"),document=CompatibleDocument.open(directory:directory)
    try document.calendarSettings().apply(SettingsPatch(["calendarEnabled":.bool(true),"calendarID":.string("cal")]))
    let clock=Clock(),sessions=try makeSessions(storage:document.sessions(),clock:clock)
    let google=FakeGoogle(),slow=SlowTransport(google,delay:0.4)
    let service=makeGoogleCalendarService(store:MemoryCredentials(),transport:slow,local:{nil},pollInterval:nil,background:true)
    let calendar=try makeCalendarController(directory:directory,service:service,reading:sessions,metadata:sessions,clock:{Date(timeIntervalSince1970:clock.now/1000)})
    let around=Date(timeIntervalSince1970:clock.now/1000)
    calendar.setRange(around)
    settle{(try? service.calendars()) != nil}
    settle{(try? service.read(start:around.addingTimeInterval(-86400),end:around.addingTimeInterval(86400),calendarIDs:["cal"])) != nil}
    calendar.refreshSchedule()
    func shown(_ id:String)->CalendarEvent?{calendar.schedule.events.first{$0.eventID==id}}
    var answers=0,errors=0
    let done:(Error?)->Void={answers += 1;if $0 != nil{errors += 1}}

    let fields=CalendarEvent(calendarID:"cal",title:"Bloque rápido",start:CalendarDates.text(around),end:CalendarDates.text(around.addingTimeInterval(3600)))
    var created:CalendarEvent?
    let createTime=try timed{created=try calendar.createInBackground(fields,kind:"shallow",done:done)}
    let id=created?.eventID ?? ""
    try checks.check("A new block reads at once, with its kind and undo, before Google answers (\(Int(createTime*1000)) ms)",
        inTime(createTime,under:0.2) && shown(id) != nil && google.events.isEmpty && created.map{calendar.workKind($0)}=="shallow" && calendar.canUndo)

    // Moved before the insert answers: the PATCH queues behind it and sends the version the insert got back.
    var moved=shown(id)!;moved.start=CalendarDates.text(around.addingTimeInterval(1800));moved.end=CalendarDates.text(around.addingTimeInterval(5400))
    try checks.check("A block still on its way can be moved at once",try calendar.updateInBackground(shown(id)!,to:moved,done:done)
        && shown(id)?.start==moved.start)
    settle{answers==2}
    try checks.check("Both writes reach Google in order and the block keeps its new time",errors==0 && google.events.count==1
        && shown(id)?.start==moved.start && slow.peak==1)

    // ⌫: gone at once; Google deletes it in the background.
    let deleteTime=try timed{_=try calendar.removeInBackground(shown(id)!,done:done)}
    try checks.check("A deleted block leaves at once (\(Int(deleteTime*1000)) ms) and keeps «Deshacer»",
        inTime(deleteTime,under:0.2) && shown(id)==nil && calendar.canUndo)
    settle{answers==3}
    try checks.check("Google deletes it and it stays gone",errors==0 && google.events.isEmpty && shown(id)==nil)

    // «Deshacer» brings it back at once (a new event) and Google gets it in the background.
    let undoTime=try timed{try calendar.undo()}
    try checks.check("«Deshacer» of a delete reads at once (\(Int(undoTime*1000)) ms)",inTime(undoTime,under:0.2)
        && calendar.schedule.events.contains{$0.title=="Bloque rápido"})
    settle{google.events.count==1}
    try checks.check("…and reaches Google",google.events.count==1)

    // Tomorrow's block, out of the kept day, once Google has answered with its own version.
    let later=around.addingTimeInterval(86400),before=google.events.count
    let next=try calendar.createInBackground(CalendarEvent(calendarID:"cal",title:"Mañana",start:CalendarDates.text(later),end:CalendarDates.text(later.addingTimeInterval(3600))),done:done)!
    settle{answers==4 && google.events.count==before+1}
    func tomorrow()->CalendarEvent?{try? service.read(start:later.addingTimeInterval(-43200),end:later.addingTimeInterval(43200),calendarIDs:["cal"]).first{$0.eventID==next.eventID}}
    let creation=calendar.undoTicket
    var pushed=tomorrow()!;pushed.start=CalendarDates.text(later.addingTimeInterval(3600));pushed.end=CalendarDates.text(later.addingTimeInterval(7200))
    _=try calendar.updateInBackground(tomorrow()!,to:pushed,done:done);let shift=calendar.undoTicket
    settle{answers==5}
    var undoErrors=0
    try calendar.undo(shift){_ in undoErrors += 1}
    settle(2){false}
    try checks.check("A block of tomorrow goes back after Google answered",errors==0 && undoErrors==0 && tomorrow().flatMap{CalendarDates.parse($0.start)}==CalendarDates.parse(CalendarDates.text(later)))
    try calendar.undo(creation){_ in undoErrors += 1}
    settle(5){google.events.count==before}
    try checks.check("…and so does making it",undoErrors==0 && tomorrow()==nil && google.events.count==before)

    // Google refuses an insert: the block goes away again and the caller hears why.
    slow.failWrites=true
    let refused=try calendar.createInBackground(CalendarEvent(calendarID:"cal",title:"Sin red",start:fields.start,end:fields.end),done:done)
    try checks.check("A refused insert shows first",refused.flatMap{shown($0.eventID)} != nil)
    settle(20){answers==6}
    slow.failWrites=false
    try checks.check("…and leaves with the error",errors==1 && refused.flatMap{shown($0.eventID)}==nil)
}

/// Deleting and undoing in a row, faster than Google answers, leaves one block (here and in Google).
func backgroundUndoChainChecks(_ root:URL,_ checks:Checks)throws{
    let directory=root.appendingPathComponent("background-undo-chain"),document=CompatibleDocument.open(directory:directory)
    try document.calendarSettings().apply(SettingsPatch(["calendarEnabled":.bool(true),"calendarID":.string("cal")]))
    let clock=Clock(),sessions=try makeSessions(storage:document.sessions(),clock:clock)
    let google=FakeGoogle(),slow=SlowTransport(google,delay:0.3)
    let service=makeGoogleCalendarService(store:MemoryCredentials(),transport:slow,local:{nil},pollInterval:nil,background:true)
    let calendar=try makeCalendarController(directory:directory,service:service,reading:sessions,metadata:sessions,clock:{Date(timeIntervalSince1970:clock.now/1000)})
    let around=Date(timeIntervalSince1970:clock.now/1000)
    calendar.setRange(around)
    settle{(try? service.calendars()) != nil}
    settle{(try? service.read(start:around.addingTimeInterval(-86400),end:around.addingTimeInterval(86400),calendarIDs:["cal"])) != nil}
    calendar.refreshSchedule()
    func blocks()->[CalendarEvent]{calendar.schedule.events.filter{$0.title=="Cadena"}}
    var errors:[String]=[]
    let done:(Error?)->Void={if let e=$0{errors.append(e.localizedDescription)}}
    calendar.onFailure={errors.append($0.localizedDescription)}
    let fields=CalendarEvent(calendarID:"cal",title:"Cadena",start:CalendarDates.text(around),end:CalendarDates.text(around.addingTimeInterval(3600)))
    _=try calendar.createInBackground(fields,done:done)
    settle{google.events.count==1}
    // Papelera → Deshacer → ⌫ → ⌘Z, each before Google answered the one before.
    _=try calendar.removeInBackground(blocks()[0],done:done); try calendar.undo()
    _=try calendar.removeInBackground(blocks()[0],done:done); try calendar.undo()
    let quick=blocks().count
    // Until nothing has been sent for five answers' time: queued writes are joined, so their number is not fixed.
    var sent=slow.writes,quiet=Date()
    settle(12){if slow.writes != sent{sent=slow.writes;quiet=Date()};return Date().timeIntervalSince(quiet)>1.5}
    calendar.refreshSchedule()
    try checks.check("Delete, undo, delete, undo in a row: one block at once (\(quick)), one after Google answers (\(blocks().count) here, \(google.events.count) in Google; \(errors))",
        quick==1 && blocks().count==1 && google.events.count==1 && errors.isEmpty)
}

/// «Deshacer» of a video call all the way, from the controller to Google, that has answered and shows no link yet.
func meetUndoneChecks(_ root:URL,_ checks:Checks)throws{
    let directory=root.appendingPathComponent("meet-undone"),document=CompatibleDocument.open(directory:directory)
    try document.calendarSettings().apply(SettingsPatch(["calendarEnabled":.bool(true),"calendarID":.string("cal")]))
    let clock=Clock(),sessions=try makeSessions(storage:document.sessions(),clock:clock)
    let google=FakeGoogle(),around=Date(timeIntervalSince1970:clock.now/1000);google.slowMeet=true
    google.store("cita",["summary":"Cita","start":["dateTime":CalendarDates.text(around)],"end":["dateTime":CalendarDates.text(around.addingTimeInterval(3600))],"attendees":[["email":"ana@example.com"]]])
    let service=makeGoogleCalendarService(store:MemoryCredentials(),transport:google,local:{nil},pollInterval:nil,background:true)
    let calendar=try makeCalendarController(directory:directory,service:service,reading:sessions,metadata:sessions,clock:{Date(timeIntervalSince1970:clock.now/1000)})
    calendar.setRange(around)
    settle{(try? service.calendars()) != nil}
    func block()->CalendarEvent?{calendar.refreshSchedule();return calendar.schedule.events.first{$0.eventID=="cita"}}
    settle{block() != nil}
    guard let event=block() else{throw NSError(domain:"unread cita",code:1)}
    func call()->[String:Any]?{google.events["cita"]?["conferenceData"] as? [String:Any]}
    var errors:[String]=[],answers=0
    let done:(Error?)->Void={answers+=1;if let e=$0{errors.append(e.localizedDescription)}}
    var video=event;video.addMeet=true;video.tellsGuests=true
    _=try calendar.updateInBackground(event,to:video,done:done);let asked=calendar.undoTicket
    settle{answers==1 && call() != nil && !service.unsent}
    let silent=block().map{!$0.addMeet && $0.meetURL.isEmpty}==true,who=calendar.telling(asked).guests
    try calendar.undo(asked,tellingGuests:true){errors.append($0.localizedDescription)}
    settle{!service.unsent && call()==nil}
    try checks.check("A video call Google has made and not shown yet is taken away (\(errors))",silent && who==1 && call()==nil && google.events["cita"] != nil && errors.isEmpty)
    // One that was there, taken away and wanted back.
    google.slowMeet=false;google.store("cita",google.events["cita"]!.merging(["conferenceData":["createRequest":["requestId":"1"]]]){$1})
    service.syncNow(force:true);settle{block()?.meetURL.isEmpty==false}
    guard let linked=block() else{throw NSError(domain:"unread link",code:1)}
    google.slowMeet=true;var bare=linked;bare.meetURL="";bare.tellsGuests=true
    _=try calendar.updateInBackground(linked,to:bare,done:done);let gone=calendar.undoTicket
    settle{answers==2 && call()==nil && !service.unsent}
    let another=calendar.telling(gone).newMeet;try calendar.undo(gone,tellingGuests:true){errors.append($0.localizedDescription)}
    settle{!service.unsent && call() != nil}
    try checks.check("…and one he had taken away is asked for again (\(errors))",another && call()?["createRequest"] != nil && errors.isEmpty)
}
