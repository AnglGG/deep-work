import Foundation
import Security
@testable import CalendarAdapter
import CalendarDomain

final class MemoryCredentials:GoogleCredentialStore{
    var value:GoogleCredentials?=GoogleCredentials(client:GoogleClient(clientID:"id",clientSecret:"secret"),refreshToken:"refresh",account:"me@example.com")
    /// A keychain that does not answer.
    var locked=false
    func read()->GoogleAccess{locked ? .unreadable:value.map{.granted($0)} ?? .absent}
    func save(_ value:GoogleCredentials)throws{self.value=value}
    func remove(){value=nil}
}
/// Minimal Google Calendar API double: one writable calendar, etags bumped on every write.
final class FakeGoogle:GoogleTransport{
    var events:[String:[String:Any]]=[:],requests:[URLRequest]=[],deleted:Set<String>=[],tokenError=false,failNextInsert=false,deleteLostInsert=false,dropInserts=0
    /// Series' first events: read by id, never listed (`singleEvents=true` lists only the occurrences).
    var masters:Set<String>=[]
    var calendarItems:[[String:Any]]=[["id":"cal","summary":"Deep Work pruebas","accessRole":"owner","primary":true]],failPatches=0
    /// The next PATCH applies but its answer is lost, and the GET right after it fails too.
    var losePatchAndRead=false,failNextGet=false
    /// It answers before making the video call it was asked for: there is no link yet.
    var slowMeet=false
    /// Polls (`updatedMin`) find nothing new, as Google with an idle calendar.
    var quiet=false
    /// A PATCH that starts then is refused, once `refuse` lets it: whoever checks what there is before does not race with it.
    var refusedStart:String?,refusals=0
    let refuse=DispatchSemaphore(value:0)
    private func start(_ request:URLRequest)->String?{
        let body=request.httpBody.flatMap{try? JSONSerialization.jsonObject(with:$0) as? [String:Any]};return (body?["start"] as? [String:Any])?["dateTime"] as? String
    }
    /// Seconds each PATCH takes to answer, as a slow connection.
    var patchDelay:TimeInterval=0
    func reply(_ status:Int,_ json:Any)->GoogleResponse{GoogleResponse(status:status,body:try! JSONSerialization.data(withJSONObject:json))}
    /// Calendars whose event list fails, and ones that answer late; requests may come from two threads at once.
    var brokenCalendars:Set<String>=[],lateCalendars:Set<String>=[]
    private let lock=NSLock()
    /// PATCHes that have left, answered or not: a change made before is folded into the one that has not.
    private var left=0
    var patchesLeft:Int{lock.withLock{left}}
    func send(_ request:URLRequest)throws->GoogleResponse{
        let listed=request.url!.path.components(separatedBy:"/calendars/").last?.components(separatedBy:"/events").first ?? ""
        if lateCalendars.contains(listed){Thread.sleep(forTimeInterval:0.3)}
        if request.httpMethod=="PATCH"{lock.withLock{left+=1}}
        if request.httpMethod=="PATCH",patchDelay>0{Thread.sleep(forTimeInterval:patchDelay)}
        if request.httpMethod=="PATCH",let refusedStart,start(request)==refusedStart{_ = refuse.wait(timeout:.now()+20)}
        return try lock.withLock{try answer(request)}
    }
    func answer(_ request:URLRequest)throws->GoogleResponse{
        requests.append(request)
        let url=request.url!,path=url.path,method=request.httpMethod ?? "GET"
        if method=="GET",path.hasSuffix("/events"),brokenCalendars.contains(where:{path.contains("/calendars/\($0)/")}){return reply(503,[:])}
        if url.host=="oauth2.googleapis.com"{return tokenError ? reply(400,["error":"invalid_grant"]):reply(200,["access_token":"token","expires_in":3600])}
        if path.hasSuffix("/users/me/calendarList"){return reply(200,["items":calendarItems])}
        let body=request.httpBody.flatMap{try? JSONSerialization.jsonObject(with:$0) as? [String:Any]} ?? [:]
        let parts=path.components(separatedBy:"/events"),id=parts.count>1 ? String(parts[1].dropFirst()):""
        switch(method,id.isEmpty){
        case("GET",true):
            let query=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
            if query.contains(where:{$0.name=="updatedMin"}){return reply(200,["items":events.isEmpty || quiet ? []:[["id":"x"]]])}
            return reply(200,["items":events.filter{!masters.contains($0.key)}.map(\.value)])
        case("GET",false) where id.hasSuffix("/instances"):
            let series=String(id.dropLast(10));return reply(200,["items":events.values.filter{$0["recurringEventId"] as? String==series}])
        case("POST",false) where id.hasSuffix("/move"):
            let moved=String(id.dropLast(5))
            guard var current=events[moved],let destination=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name=="destination"})?.value else{return reply(404,[:])}
            current["calendar"]=destination;return reply(200,store(moved,current))
        case("GET",false):
            if failNextGet{failNextGet=false;return reply(503,[:])}
            if deleted.contains(id){return reply(200,["id":id,"status":"cancelled"])}
            return events[id].map{reply(200,$0)} ?? reply(404,[:])
        case("POST",_):
            let new=body["id"] as! String
            if new.range(of:"^[0-9a-v]{5,1024}$",options:.regularExpression)==nil{return reply(400,["error":["message":"Invalid resource id value."]])}
            if dropInserts>0{dropInserts-=1;throw CalendarFailure.unavailable("down")}
            if failNextInsert{failNextInsert=false;store(new,body);if deleteLostInsert{events[new]=nil;deleted.insert(new)};throw CalendarFailure.unavailable("lost")}
            if events[new] != nil || deleted.contains(new){return reply(409,[:])}
            return reply(200,store(new,body))
        case("PATCH",_),("DELETE",_):
            guard let current=events[id] else{return reply(410,[:])}
            if method=="PATCH",failPatches>0{failPatches-=1;return reply(503,[:])}
            if method=="PATCH",let refusedStart,(body["start"] as? [String:Any])?["dateTime"] as? String==refusedStart{refusals+=1;return reply(503,[:])}
            if request.value(forHTTPHeaderField:"If-Match") != current["etag"] as? String{return reply(412,[:])}
            if method=="DELETE"{events[id]=nil;deleted.insert(id);return GoogleResponse(status:204,body:Data())}
            var merged=current;body.forEach{merged[$0.key]=$0.value}
            // Without its video call there is no link either.
            if body["conferenceData"] is NSNull{merged["hangoutLink"]=nil}
            if method=="PATCH",losePatchAndRead{losePatchAndRead=false;failNextGet=true;store(id,merged);return reply(503,[:])}
            return reply(200,store(id,merged))
        default:return reply(400,[:])
        }
    }
    @discardableResult func store(_ id:String,_ body:[String:Any])->[String:Any]{
        var value=body;value["id"]=id;value["iCalUID"]=id+"@google.com";value["status"]="confirmed"
        if !slowMeet,let conference=value["conferenceData"] as? [String:Any],conference["createRequest"] != nil{
            value["conferenceData"]=["entryPoints":[["entryPointType":"video","uri":"https://meet.google.com/abc-defg-hij"]]];value["hangoutLink"]="https://meet.google.com/abc-defg-hij"
        }
        if value["recurrence"] != nil{masters.insert(id)}
        value["organizer"]=["self":true];value["etag"]="\"\(Int.random(in:1...1_000_000_000))\"";events[id]=value;return value
    }
    func edit(_ id:String,_ title:String){var value=events[id]!;value["summary"]=title;store(id,value)}
}

func googleChecks(_ checks:Checks)throws{
    let google=FakeGoogle(),credentials=MemoryCredentials()
    let service=makeGoogleCalendarService(store:credentials,transport:google,local:{nil},pollInterval:nil)
    try checks.check("Google connected means full access",service.permission == .fullAccess)
    let calendars=try service.calendars()
    try checks.check("Google calendar list mapped",calendars.count==1 && calendars[0].writable && calendars[0].isDefault && calendars[0].source.contains("me@example.com"))
    let day=Calendar.current.startOfDay(for:Date()),start=day.addingTimeInterval(9*3600)
    let draft=CalendarEvent(calendarID:"cal",title:"Bloque",start:CalendarDates.text(start),end:CalendarDates.text(start.addingTimeInterval(3600)))
    var marked=draft;marked.url="deepwork://session/s1"
    let created=try service.save(marked,replacing:nil)
    let sent=google.events[created.eventID] ?? [:]
    try checks.check("Insert uses base32hex client id without reminders",created.eventID.range(of:"^[0-9a-v]{26}$",options:.regularExpression) != nil
        && (sent["reminders"] as? [String:Any])?["useDefault"] as? Bool==false)
    try checks.check("Deep Work marker round-trips through private properties",created.url=="deepwork://session/s1" && created.externalID==created.eventID+"@google.com" && created.isOwn && created.editable)
    let read=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"])
    try checks.check("Read returns the written event from the window",read.count==1 && read[0].eventID==created.eventID)
    var moved=created;moved.title="Bloque movido"
    let saved=try service.save(moved,replacing:created)
    try checks.check("Update sends If-Match and keeps identity",saved.eventID==created.eventID && google.requests.last?.value(forHTTPHeaderField:"If-Match") != nil)
    google.edit(created.eventID,"Cambio externo")
    var stale=saved;stale.title="Pisaría"
    try checks.rejects("Changed etag in Google is a conflict, never overwritten"){_ = try service.save(stale,replacing:saved)}
    try checks.check("External edit preserved",google.events[created.eventID]?["summary"] as? String=="Cambio externo")

    google.failNextInsert=true
    let retried=try service.save(draft,replacing:nil)
    try checks.check("Lost insert response retried with same id resolves to existing event",google.events.count==2 && google.events[retried.eventID] != nil)
    let deletedID=retried.eventID
    let fresh=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.eventID==deletedID}!
    try service.delete(fresh)
    try checks.check("Delete removes event in Google",google.events[deletedID]==nil)
    let before=google.events.count
    google.failNextInsert=true;google.dropInserts=1
    var later=draft;later.title="Sesión perdida"
    try checks.rejects("Insert with lost response and failed retry stays pending"){_ = try service.save(later,replacing:nil)}
    let recovered=try service.save(later,replacing:nil)
    try checks.check("Next attempt reuses the pending id: no duplicate",google.events.count==before+1 && google.events[recovered.eventID] != nil)
    google.failNextInsert=true;google.deleteLostInsert=true
    try checks.rejects("Retry of an insert deleted meanwhile is a conflict, not a re-creation"){_ = try service.save(draft,replacing:nil)}
    try checks.check("Deleted event not re-created",google.events.count==before+1)

    final class Local:CalendarBackend,CalendarSourceIdentifying{
        func sourceIdentifier(calendarID:String)->String?{calendarID.hasPrefix("ek2") ? "account-2":calendarID=="ek-other" ? "icloud":"account-1"}
        var onChange:()->Void={}
        func calendars()throws->[CalendarOption]{[CalendarOption(id:"ek-cal",title:"Deep Work pruebas",source:"Google"),CalendarOption(id:"ek-primary",title:"me@example.com",source:"Google"),CalendarOption(id:"ek2-cal",title:"Deep Work pruebas",source:"Google"),CalendarOption(id:"ek-other",title:"Universidad",source:"iCloud")]}
        func read(start:Date,end:Date,calendarIDs:[String])throws->[CalendarEvent]{calendarIDs.contains("ek-other") ? [CalendarEvent(eventID:"u1",calendarID:"ek-other",title:"Clase",start:CalendarDates.text(start),end:CalendarDates.text(start.addingTimeInterval(60)))]:[]}
        func save(_ value:CalendarEvent,replacing expected:CalendarEvent?)throws->CalendarEvent{throw CalendarFailure.permission}
        func delete(_ value:CalendarEvent)throws{throw CalendarFailure.permission}
    }
    let combined=makeGoogleCalendarService(store:credentials,transport:google,local:{Local()},pollInterval:nil)
    let options=try combined.calendars()
    try checks.check("EventKit copy keeps its saved id; another account with the same source title stays visible, read-only",options.map(\.id)==["ek-cal","ek2-cal","ek-other"] && options[0].writable && !options[1].writable && !options[2].writable)
    let both=try combined.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["ek-cal","ek-other"])
    try checks.check("Aliased reads come from Google, others from EventKit read-only",both.contains{$0.calendarID=="ek-cal" && $0.eventID==saved.eventID} && both.contains{$0.calendarID=="ek-other" && !$0.editable})
    let aliased=try combined.save(CalendarEvent(calendarID:"ek-cal",title:"Vía alias",start:CalendarDates.text(start),end:CalendarDates.text(start.addingTimeInterval(600))),replacing:nil)
    try checks.check("Writes to the saved id go to Google",aliased.calendarID=="ek-cal" && google.events[aliased.eventID] != nil)
    try checks.rejects("Other accounts never written"){_ = try combined.save(CalendarEvent(calendarID:"ek-other",title:"x",start:CalendarDates.text(start),end:CalendarDates.text(start.addingTimeInterval(60))),replacing:nil)}

    // Production reads the first time off the main thread: the window paints first and the events arrive with a notice.
    let slow=FakeGoogle();slow.events=google.events
    let lazy=makeGoogleCalendarService(store:credentials,transport:slow,local:{nil},pollInterval:nil,background:true)
    var notices=0;lazy.onChange={_ in notices+=1}
    func loading(_ work:()throws->Void)->Bool{do{try work();return false}catch CalendarFailure.loading{return true}catch{return false}}
    func arrive(){let seen=notices,limit=Date().addingTimeInterval(5);while notices==seen && Date()<limit{RunLoop.current.run(until:Date().addingTimeInterval(0.01))}}
    try checks.check("The first calendar list after launch does not block: it is loading and nothing was asked on this thread",loading{_ = try lazy.calendars()} && loading{_ = try lazy.calendars()})
    arrive()
    try checks.check("The calendar list arrives with one notice and was asked once",notices==1 && (try lazy.calendars()).count==1 && slow.requests.filter{$0.url!.path.hasSuffix("/calendarList")}.count==1)
    try checks.check("The first events of a calendar load the same way",loading{_ = try lazy.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"])})
    arrive()
    let arrived=try lazy.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"])
    try checks.check("The events arrive with a notice",notices==2 && !arrived.isEmpty)
    let sentSoFar=slow.requests.count
    var edited=arrived[0];edited.title="Cambiado"
    let rewritten=try lazy.save(edited,replacing:arrived[0])
    try checks.check("After the first load a write and the read after it answer at once",rewritten.title=="Cambiado" && (try lazy.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"])).contains{$0.title=="Cambiado"} && slow.requests.count>sentSoFar)
    // Two calendars read for the first time: one fails first, the other arrives later and must not make the first be asked again.
    let pair=FakeGoogle();pair.events=google.events
    pair.calendarItems.append(["id":"roto","summary":"Roto","accessRole":"owner"]);pair.brokenCalendars=["roto"];pair.lateCalendars=["cal"]
    let twoCalendars=makeGoogleCalendarService(store:credentials,transport:pair,local:{nil},pollInterval:nil,background:true)
    var told=0;twoCalendars.onChange={_ in told+=1}
    func settle(_ count:Int){let limit=Date().addingTimeInterval(5);while told<count && Date()<limit{RunLoop.current.run(until:Date().addingTimeInterval(0.01))}}
    _ = loading{_ = try twoCalendars.calendars()};settle(1)
    func readBoth()throws{_ = try twoCalendars.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["roto","cal"])}
    _ = loading{try readBoth()}
    // Wait for the late calendar itself: the service merges notices less than 0.3 s apart, so counting them races.
    func calArrived()->Bool{(try? twoCalendars.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"])) != nil}
    let arrival=Date().addingTimeInterval(5);while !calArrived() && Date()<arrival{RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
    settle(2)
    func asks()->Int{pair.requests.filter{$0.url!.path.contains("/calendars/roto/")}.count}
    let asksBefore=asks()
    var refused=false;do{try readBoth()}catch CalendarFailure.loading{}catch{refused=true}
    try checks.check("A calendar that arrives does not forget another calendar's failure: it is not asked again at once (told \(told), refused \(refused), asks \(asksBefore)→\(asks()))",calArrived() && told>=2 && refused && asks()==asksBefore)

    slow.tokenError=true
    let expired=makeGoogleCalendarService(store:MemoryCredentials(),transport:slow,local:{nil},pollInterval:nil,background:true)
    var failed=0;expired.onChange={_ in failed+=1}
    _ = loading{_ = try expired.calendars()}
    let limit=Date().addingTimeInterval(5);while failed==0 && Date()<limit{RunLoop.current.run(until:Date().addingTimeInterval(0.01))}
    let tokens=slow.requests.count
    var permission=false;do{_ = try expired.calendars()}catch CalendarFailure.permission{permission=true}catch{}
    try checks.check("A first load that fails tells why on the next read, without asking Google again at once",failed==1 && permission && slow.requests.count==tokens)

    // Saved calendars (stale-while-revalidate): a launch paints the last list and events at once and says it is
    // syncing; the background read then replaces them. The copy is the user's alone and tied to the account.
    let cacheDirectory=FileManager.default.temporaryDirectory.appendingPathComponent("dw-calendar-cache-\(UUID().uuidString)")
    defer{try? FileManager.default.removeItem(at:cacheDirectory)}
    let cacheFile=cacheDirectory.appendingPathComponent("google-calendar-cache.json")
    func wait(_ done:()->Bool){let limit=Date().addingTimeInterval(5);while !done() && Date()<limit{RunLoop.current.run(until:Date().addingTimeInterval(0.01))}}
    let original=FakeGoogle();original.events=google.events
    let warm=makeGoogleCalendarService(store:credentials,transport:original,local:{nil},pollInterval:nil,background:true,cacheDirectory:cacheDirectory)
    let window={(service:EventKitCalendarService)in try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"])}
    try checks.check("Without a saved copy the first launch loads as before",loading{_ = try warm.calendars()})
    wait{(try? warm.calendars()) != nil};_ = loading{_ = try window(warm)};wait{(try? window(warm)) != nil}
    let shown=try window(warm)
    wait{FileManager.default.fileExists(atPath:cacheFile.path)}
    let mode=(try? FileManager.default.attributesOfItem(atPath:cacheFile.path)[.posixPermissions] as? Int) ?? 0
    try checks.check("The last list and events are saved on disk, readable only by the user",!shown.isEmpty && mode==0o600)
    let after=FakeGoogle();after.events=original.events;after.edit(shown[0].eventID,"Cambiado en Google")
    let relaunch=makeGoogleCalendarService(store:credentials,transport:after,local:{nil},pollInterval:nil,background:true,cacheDirectory:cacheDirectory)
    var relaunchNotices=0;relaunch.onChange={_ in relaunchNotices+=1}
    let instantList=try relaunch.calendars(),instant=try window(relaunch)
    try checks.check("A relaunch shows the saved list and events at once, marked as syncing",instantList.count==1 && instant.map{$0.title}==shown.map{$0.title} && relaunch.refreshing)
    wait{!relaunch.refreshing && relaunchNotices>0}
    try checks.check("The background read replaces the saved copy and the syncing mark ends",!relaunch.refreshing && (try window(relaunch)).contains{$0.title=="Cambiado en Google"})
    // Idle: polls that find nothing new leave the saved copy alone (no 1 MB re-encode every 15 s); a real change still saves.
    do{
    let idleGoogle=FakeGoogle();idleGoogle.events=after.events;idleGoogle.quiet=true
    let idle=makeGoogleCalendarService(store:credentials,transport:idleGoogle,local:{nil},pollInterval:0.7,background:true,cacheDirectory:cacheDirectory)
    var idleNotices=0;idle.onChange={_ in idleNotices+=1}
    _ = try idle.calendars();_ = try? window(idle);wait{!idle.refreshing && idleNotices>0}
    func stamp()->String{let a=try? FileManager.default.attributesOfItem(atPath:cacheFile.path);return "\(a?[.systemFileNumber] ?? 0) \(a?[.modificationDate] ?? 0)"}
    RunLoop.current.run(until:Date().addingTimeInterval(1));let settled=stamp(),polls=idleGoogle.requests.count
    // Polls slower than the 0.5 s save, so a rewrite per poll would show.
    RunLoop.current.run(until:Date().addingTimeInterval(3))
    try checks.check("Idle polls do not rewrite the saved copy",idleGoogle.requests.count>=polls+3 && stamp()==settled)
    // One poll finds the change and reads the window again; then Google is quiet again.
    let sent=idleGoogle.requests.count;idleGoogle.edit(shown[0].eventID,"Cambiado en reposo");idleGoogle.quiet=false
    wait{idleGoogle.requests.count>sent && idleGoogle.requests[sent...].contains{$0.url!.path.hasSuffix("/events") && !($0.url!.query ?? "").contains("updatedMin")}}
    idleGoogle.quiet=true
    wait{(try? String(contentsOf:cacheFile,encoding:.utf8))?.contains("Cambiado en reposo")==true}
    try checks.check("A change found by a poll is saved",stamp() != settled && (try String(contentsOf:cacheFile,encoding:.utf8)).contains("Cambiado en reposo"))
    RunLoop.current.run(until:Date().addingTimeInterval(0.6))
    }
    // Access revoked while the saved copy is shown: the background read loses the token, so the next read asks to reconnect.
    let revokedCredentials=MemoryCredentials()
    let revokedGoogle=FakeGoogle();revokedGoogle.events=after.events;revokedGoogle.tokenError=true
    let revokedLaunch=makeGoogleCalendarService(store:revokedCredentials,transport:revokedGoogle,local:{nil},pollInterval:nil,background:true,cacheDirectory:cacheDirectory)
    let savedList=try revokedLaunch.calendars();_ = try? window(revokedLaunch)
    wait{!revokedLaunch.refreshing && revokedLaunch.permission != .fullAccess}
    var asksReconnect=false;do{_ = try revokedLaunch.calendars()}catch CalendarFailure.permission{asksReconnect=true}catch{}
    try checks.check("A revoked token during revalidation ends the saved copy's syncing and asks to reconnect",savedList.count==1 && asksReconnect && revokedLaunch.permission != .fullAccess)
    // The Mac just turned on: the keychain does not answer yet. That is not «no account».
    try checks.check("Only the keychain saying it has nothing is «no account»",KeychainGoogleCredentialStore.access(errSecItemNotFound,nil) == .absent
        && [errSecInteractionNotAllowed,errSecAuthFailed,errSecUserCanceled,errSecNotAvailable].allSatisfy{KeychainGoogleCredentialStore.access($0,nil) == .unreadable})
    let lockedCredentials=MemoryCredentials();lockedCredentials.locked=true
    let lockedGoogle=FakeGoogle();lockedGoogle.events=after.events
    var lockedNow=Date(),lockedAsked=0
    let lockedLaunch=makeGoogleCalendarService(store:lockedCredentials,transport:lockedGoogle,local:{nil},signIn:{lockedAsked+=1;lockedCredentials.locked=false;$0(.fullAccess)},
        pollInterval:nil,background:true,cacheDirectory:cacheDirectory,clock:{lockedNow})
    let kept=try lockedLaunch.calendars(),day1=try window(lockedLaunch)
    try checks.check("With the keychain locked the saved day is shown and nobody asks to sign in",kept.count==1 && !day1.isEmpty && lockedLaunch.permission == .fullAccess)
    wait{!lockedLaunch.refreshing}
    RunLoop.current.run(until:Date().addingTimeInterval(0.7))
    try checks.check("…nothing goes to Google, and the saved copy stays under its account",lockedGoogle.requests.isEmpty
        && (try String(contentsOf:cacheFile,encoding:.utf8)).contains("me@example.com") && (try window(lockedLaunch)).count==day1.count)
    lockedGoogle.edit(day1[0].eventID,"Cambiado con el llavero cerrado");lockedCredentials.locked=false;lockedLaunch.syncNow(force:true)
    wait{(try? window(lockedLaunch))?.contains{$0.title=="Cambiado con el llavero cerrado"}==true}
    try checks.check("Once it answers, the day follows Google again",(try window(lockedLaunch)).contains{$0.title=="Cambiado con el llavero cerrado"})
    // Silent for good (access denied each time): it is not «connected» with the day stopped, and he can sign in again.
    lockedCredentials.locked=true;lockedNow+=1000
    let justNow=lockedLaunch.permission;lockedNow+=59;let still=lockedLaunch.permission;lockedNow+=2
    try checks.check("A minute of silence is waited for; past it, it asks to sign in",justNow == .fullAccess && still == .fullAccess && lockedLaunch.permission == .unknown)
    let heldEvent=CalendarEvent(calendarID:day1[0].calendarID,title:"Escrito con el llavero mudo",start:day1[0].start,end:day1[0].end)
    let heldBefore=lockedGoogle.requests.count;_ = try lockedLaunch.createInBackground(heldEvent){_ in}
    RunLoop.current.run(until:Date().addingTimeInterval(0.2))
    try checks.check("…what is written meanwhile waits, and nothing goes out",lockedGoogle.requests.count==heldBefore)
    var answered:CalendarPermission?;lockedLaunch.requestPermission{answered=$0}
    try checks.check("…and signing in is offered, not answered with «already granted»",lockedAsked==1 && answered == .fullAccess && lockedLaunch.permission == .fullAccess)
    lockedLaunch.syncNow(force:true);wait{lockedGoogle.events.values.contains{$0["summary"] as? String=="Escrito con el llavero mudo"}}
    try checks.check("…and then what waited goes out",lockedGoogle.events.values.contains{$0["summary"] as? String=="Escrito con el llavero mudo"})
    let stranger=MemoryCredentials();stranger.value?.account="otro@example.com"
    let other=makeGoogleCalendarService(store:stranger,transport:after,local:{nil},pollInterval:nil,background:true,cacheDirectory:cacheDirectory)
    try checks.check("Another account never sees the saved copy, which is deleted",loading{_ = try other.calendars()})
    wait{!FileManager.default.fileExists(atPath:cacheFile.path)}
    try checks.check("The other account's copy is gone from disk",!FileManager.default.fileExists(atPath:cacheFile.path))

    google.tokenError=true
    let revoked=makeGoogleCalendarService(store:credentials,transport:google,local:{nil},pollInterval:nil)
    try checks.rejects("Revoked refresh token is a permission failure"){_ = try revoked.calendars()}
    try checks.check("Revoked credentials are forgotten",credentials.value==nil && revoked.permission != .fullAccess)
    try checks.check("Google access is a sign-in («Reconectar Google»); plain EventKit is not",revoked.signsIn && !EventKitCalendarService().signsIn)
    var asked=0
    let again=makeGoogleCalendarService(store:credentials,transport:google,local:{nil},signIn:{asked+=1;$0(.fullAccess)},pollInterval:nil)
    var answer:CalendarPermission?
    again.requestPermission{answer=$0}
    try checks.check("Reconnecting without a stored token runs the OAuth sign-in",asked==1 && answer == .fullAccess)
}
