import Foundation
import CalendarAdapter
import CalendarDomain

/// BloqueEditor through the Google connector: colour, guests, Meet, reminders and the three series scopes.
func googleBlockChecks(_ checks:Checks)throws{
    let google=FakeGoogle(),credentials=MemoryCredentials()
    google.calendarItems.append(["id":"otro","summary":"Otro","accessRole":"owner"])
    let service=makeGoogleCalendarService(store:credentials,transport:google,local:{nil},pollInterval:nil)
    _ = try service.calendars()
    let day=Calendar.current.startOfDay(for:Date()),start=day.addingTimeInterval(10*3600)
    // A weekly series: its first event and two listed occurrences.
    let rule=["RRULE:FREQ=WEEKLY;BYDAY=MO;COUNT=10"],first=start.addingTimeInterval(-7*86400)
    func occurrence(_ date:Date)->[String:Any]{
        ["id":"ser_\(Int(date.timeIntervalSince1970))","recurringEventId":"ser","summary":"Semanal","start":["dateTime":CalendarDates.text(date)],
         "end":["dateTime":CalendarDates.text(date.addingTimeInterval(1800))],"originalStartTime":["dateTime":CalendarDates.text(date)]]
    }
    google.store("ser",["summary":"Semanal","start":["dateTime":CalendarDates.text(first)],"end":["dateTime":CalendarDates.text(first.addingTimeInterval(1800))],"recurrence":rule])
    google.store("ser_\(Int(first.timeIntervalSince1970))",occurrence(first))
    google.store("ser_\(Int(start.timeIntervalSince1970))",occurrence(start))
    var draft=CalendarEvent(calendarID:"cal",title:"Revisión",start:CalendarDates.text(start),end:CalendarDates.text(start.addingTimeInterval(3600)))
    draft.colorID="7";draft.notes="Notas";draft.attendees=[CalendarAttendee(email:"ana@example.com",name:"Ana")];draft.addMeet=true;draft.reminderMinutes=10;draft.location="Laboratorio AC";draft.tellsGuests=true
    let created=try service.save(draft,replacing:nil)
    let request=google.requests.last!,query=URLComponents(url:request.url!,resolvingAgainstBaseURL:false)?.queryItems ?? []
    let sent=google.events[created.eventID] ?? [:]
    try checks.check("Insert sends colour, description, place, guests and a Meet request",sent["colorId"] as? String=="7" && sent["description"] as? String=="Notas"
        && sent["location"] as? String=="Laboratorio AC"
        && (sent["attendees"] as? [[String:Any]])?.first?["email"] as? String=="ana@example.com")
    try checks.check("Meet and guests ask conferenceDataVersion=1 and sendUpdates=all",query.contains{$0.name=="conferenceDataVersion" && $0.value=="1"} && query.contains{$0.name=="sendUpdates" && $0.value=="all"})
    try checks.check("Created event reads back colour, guest, Meet link and reminder",created.colorID=="7" && created.attendees.map(\.name)==["Ana"]
        && created.meetURL=="https://meet.google.com/abc-defg-hij" && created.reminderMinutes==10 && created.hasOtherAttendees)
    var recolored=created;recolored.colorID="";recolored.attendees=[];recolored.meetURL="";recolored.reminderMinutes=nil;recolored.location="";recolored.tellsGuests=true
    let cleared=try service.save(recolored,replacing:created)
    let patch=sentBody(google.requests.last!)
    try checks.check("Clearing colour, place, guests and Meet sends nulls, an empty place and an empty guest list",patch["colorId"] is NSNull
        && patch["location"] as? String=="" && (patch["attendees"] as? [Any])?.isEmpty==true
        && patch["conferenceData"] is NSNull && ((patch["reminders"] as? [String:Any])?["overrides"] as? [Any])?.isEmpty==true && cleared.colorID.isEmpty)

    let read=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"])
    guard let weekly=read.first(where:{$0.seriesID=="ser"}) else{throw NSError(domain:"Recurring occurrence read",code:1)}
    try checks.check("Occurrences carry the series rule read from its first event",weekly.recurrent && weekly.recurrence==rule)
    var this=weekly;this.title="Solo hoy"
    _ = try service.saveSeries(this,occurrence:weekly,scope:.this)
    try checks.check("«Solo este» patches only the occurrence",google.events[weekly.eventID]?["summary"] as? String=="Solo hoy" && google.events["ser"]?["summary"] as? String=="Semanal")
    let current=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.seriesID=="ser"}!
    var all=current;all.title="Todas";all.start=CalendarDates.text(start.addingTimeInterval(1800));all.end=CalendarDates.text(start.addingTimeInterval(3600))
    _ = try service.saveSeries(all,occurrence:current,scope:.all)
    let master=google.events["ser"] ?? [:]
    try checks.check("«Todos» patches the first event shifted by the same delta, with its rule and time zone",master["summary"] as? String=="Todas"
        && (master["start"] as? [String:Any])?["dateTime"] as? String==CalendarDates.text(first.addingTimeInterval(1800))
        && (master["start"] as? [String:Any])?["timeZone"] as? String==TimeZone.current.identifier && master["recurrence"] as? [String]==rule)
    let listed=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.seriesID=="ser"}!
    var failing=listed;failing.title="Fallo"
    google.failPatches=1
    try checks.rejects("«Este y los siguientes» fails when the series cannot be cut"){_ = try service.saveSeries(failing,occurrence:listed,scope:.following)}
    try checks.check("…and keeps the whole series, with no continuation left",google.events["ser"]?["recurrence"] as? [String]==rule
        && !google.events.values.contains{$0["summary"] as? String=="Fallo"})
    let again=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.seriesID=="ser"}!
    var next=again;next.title="Desde hoy"
    let mark=google.requests.count
    let following=try service.saveSeries(next,occurrence:again,scope:.following)
    let cut=(google.events["ser"]?["recurrence"] as? [String])?.first ?? ""
    let writes=google.requests[mark...].filter{$0.httpMethod=="POST" || $0.httpMethod=="PATCH"}.map{$0.httpMethod!}
    try checks.check("«Este y los siguientes» inserts the continuation before it cuts the series \(writes)",writes==["POST","PATCH"])
    try checks.check("«Este y los siguientes» ends the series before this occurrence (UNTIL replaces COUNT)",cut.hasPrefix("RRULE:FREQ=WEEKLY;BYDAY=MO;UNTIL=") && !cut.contains("COUNT"))
    try checks.check("…and starts a new series from it with the occurrences left (10 − 1 before)",following.recurrent && following.title=="Desde hoy"
        && google.events[following.eventID]?["recurrence"] as? [String]==["RRULE:FREQ=WEEKLY;BYDAY=MO;COUNT=9"])
    let old=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.seriesID=="ser"}!
    try service.deleteSeries(old,scope:.all)
    try checks.check("Deleting «Todos» removes the series' first event",google.events["ser"]==nil && following.eventID != "ser")

    // Repetition added or removed, the task link removed, another calendar.
    for series in ["dos","tres"]{
        google.store(series,["summary":series,"start":["dateTime":CalendarDates.text(first)],"end":["dateTime":CalendarDates.text(first.addingTimeInterval(1800))],"recurrence":["RRULE:FREQ=DAILY;COUNT=20"]])
        var instance=occurrence(start);instance["recurringEventId"]=series;instance["summary"]=series;google.store("\(series)_\(Int(start.timeIntervalSince1970))",instance)
    }
    var single=CalendarEvent(calendarID:"cal",title:"Suelto",start:CalendarDates.text(start.addingTimeInterval(7200)),end:CalendarDates.text(start.addingTimeInterval(9000)))
    single.url="deepwork://block/todoist:1"
    let plain=try service.save(single,replacing:nil)
    var repeated=plain;repeated.recurrence=["RRULE:FREQ=DAILY;COUNT=3"];repeated.url=""
    let series=try service.save(repeated,replacing:plain)
    let sentRule=sentBody(google.requests.last!)
    try checks.check("A single event given a rule becomes a series",sentRule["recurrence"] as? [String]==["RRULE:FREQ=DAILY;COUNT=3"]
        && google.events[plain.eventID]?["recurrence"] as? [String]==["RRULE:FREQ=DAILY;COUNT=3"] && series.recurrent)
    try checks.check("Removing the linked task clears Google's link",((sentRule["extendedProperties"] as? [String:Any])?["private"] as? [String:Any])?["deepworkURL"] is NSNull
        && series.url.isEmpty)
    let other=try service.save(CalendarEvent(calendarID:"cal",title:"Mover",start:CalendarDates.text(start.addingTimeInterval(10800)),end:CalendarDates.text(start.addingTimeInterval(12600))),replacing:nil)
    var elsewhere=other;elsewhere.calendarID="otro";elsewhere.title="Movido"
    let moved=try service.save(elsewhere,replacing:other)
    let move=google.requests.last!
    try checks.check("Another calendar moves the event there after the patch",move.httpMethod=="POST" && move.url!.path.hasSuffix("/calendars/cal/events/\(other.eventID)/move")
        && move.url!.query?.contains("destination=otro")==true && google.events[other.eventID]?["calendar"] as? String=="otro" && moved.calendarID=="otro" && moved.title=="Movido")
    let listedSeries=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"])
    let dos=listedSeries.first{$0.seriesID=="dos"}!,tres=listedSeries.first{$0.seriesID=="tres"}!
    var lone=dos;lone.calendarID="otro"
    try checks.rejects("A lone occurrence does not change calendar"){_ = try service.saveSeries(lone,occurrence:dos,scope:.this)}
    var unrepeated=dos;unrepeated.recurrence=[]
    let rest=try service.saveSeries(unrepeated,occurrence:dos,scope:.following)
    try checks.check("«No se repite» from this one on: the series is cut and the rest is one event",!rest.recurrent && google.events[rest.eventID]?["recurrence"]==nil
        && ((google.events["dos"]?["recurrence"] as? [String])?.first ?? "").contains("UNTIL="))
    var none=tres;none.recurrence=[]
    _ = try service.saveSeries(none,occurrence:tres,scope:.all)
    try checks.check("«No se repite» for «Todos» removes the rule",(sentBody(google.requests.last!)["recurrence"] as? [Any])?.isEmpty==true
        && (google.events["tres"]?["recurrence"] as? [Any])?.isEmpty==true)

    // A cut whose answer is lost and cannot be read back keeps the continuation: nothing ahead is lost.
    google.store("cuatro",["summary":"cuatro","start":["dateTime":CalendarDates.text(first)],"end":["dateTime":CalendarDates.text(first.addingTimeInterval(1800))],"recurrence":["RRULE:FREQ=DAILY;COUNT=20"]])
    var fourth=occurrence(start);fourth["recurringEventId"]="cuatro";fourth["summary"]="cuatro";google.store("cuatro_\(Int(start.timeIntervalSince1970))",fourth)
    let cuatro=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.seriesID=="cuatro"}!
    var onward=cuatro;onward.title="Sigue"
    google.losePatchAndRead=true
    let kept=try service.saveSeries(onward,occurrence:cuatro,scope:.following)
    try checks.check("A lost cut that cannot be read back keeps the continuation",google.events[kept.eventID]?["summary"] as? String=="Sigue"
        && ((google.events["cuatro"]?["recurrence"] as? [String])?.first ?? "").contains("UNTIL="))

    // A new series moved to a calendar already read is read again there.
    _ = try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["otro"])
    let loose=try service.save(CalendarEvent(calendarID:"cal",title:"Serie nueva",start:CalendarDates.text(start.addingTimeInterval(14400)),end:CalendarDates.text(start.addingTimeInterval(16200))),replacing:nil)
    var repeatedElsewhere=loose;repeatedElsewhere.calendarID="otro";repeatedElsewhere.recurrence=["RRULE:FREQ=DAILY;COUNT=3"]
    _ = try service.save(repeatedElsewhere,replacing:loose)
    let reread=google.requests.count
    _ = try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["otro"])
    try checks.check("A series moved to a cached calendar is read again there",google.requests[reread...].contains{$0.httpMethod=="GET" && $0.url!.path.hasSuffix("/calendars/otro/events")})

    // A dragged block: the window keeps answering while Google takes its time, and a refusal puts the block back.
    let block=try service.save(CalendarEvent(calendarID:"cal",title:"Arrastrado",start:CalendarDates.text(start.addingTimeInterval(18000)),end:CalendarDates.text(start.addingTimeInterval(21600))),replacing:nil)
    func later(_ event:CalendarEvent,_ seconds:Double)->CalendarEvent{
        var value=event;value.start=CalendarDates.text(CalendarDates.parse(event.start)!.addingTimeInterval(seconds));value.end=CalendarDates.text(CalendarDates.parse(event.end)!.addingTimeInterval(seconds));return value
    }
    func shown()throws->CalendarEvent?{try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.eventID==block.eventID}}
    func wait(_ condition:()->Bool){let limit=Date().addingTimeInterval(3);while !condition() && Date()<limit{RunLoop.main.run(until:Date().addingTimeInterval(0.005))}}
    google.patchDelay=0.3
    var answer:Result<CalendarEvent,Error>?
    let dragged=later(block,3600),clock=Date()
    service.saveInBackground(dragged,replacing:block){answer=$0}
    let returned=Date().timeIntervalSince(clock)
    try checks.check("A block's move returns before Google answers",inTime(returned,under:0.1) && answer==nil)
    try checks.check("The moved block reads at its new hours at once",try shown()?.start==dragged.start)
    wait{answer != nil}
    let confirmed=try shown()
    try checks.check("Google's answer arrives on the main thread with the saved block",(try? answer?.get())?.start==dragged.start
        && (google.events[block.eventID]?["start"] as? [String:Any])?["dateTime"] as? String==dragged.start && confirmed?.start==dragged.start)
    // Two quick moves go out in order, each with the etag the one before left.
    answer=nil;var second:Result<CalendarEvent,Error>?
    let twice=later(confirmed!,1800)
    service.saveInBackground(twice,replacing:confirmed!){answer=$0}
    let third=later(try shown()!,900)
    service.saveInBackground(third,replacing:try shown()!){second=$0}
    wait{answer != nil && second != nil}
    try checks.check("Moves in a row reach Google in order",(try? second?.get()) != nil && (google.events[block.eventID]?["start"] as? [String:Any])?["dateTime"] as? String==third.start)
    google.patchDelay=0;google.failPatches=1;answer=nil
    let before=try shown()!,refused=later(before,3600)
    service.saveInBackground(refused,replacing:before){answer=$0}
    wait{answer != nil}
    try checks.check("A refused move puts the block back and reports why",(try? answer?.get())==nil && (try shown())?.start==before.start)

    // Two moves in a row, the second refused: the first answer keeps the newest place on screen, and the refusal
    // goes back to what Google confirmed (the first move), not to a place Google never had.
    google.patchDelay=0.2;answer=nil;second=nil
    let base=try shown()!,firstMove=later(base,3600),gone=google.patchesLeft
    service.saveInBackground(firstMove,replacing:base){answer=$0}
    wait{google.patchesLeft>gone}
    let secondMove=later(try shown()!,1800)
    google.refusedStart=secondMove.start
    service.saveInBackground(secondMove,replacing:try shown()!){second=$0}
    wait{answer != nil}
    try checks.check("The first answer keeps the second move on screen",(try shown())?.start==secondMove.start)
    google.refuse.signal()
    wait{second != nil}
    try checks.check("A refused second move goes back to the first, which Google confirmed",(try? second?.get())==nil
        && (try shown())?.start==firstMove.start && (google.events[block.eventID]?["start"] as? [String:Any])?["dateTime"] as? String==firstMove.start && google.refusals==1)
    google.patchDelay=0;google.refusedStart=nil

    // A change made elsewhere while a move is on its way is never overwritten, even when a poll brings its etag first.
    let polled=makeGoogleCalendarService(store:credentials,transport:google,local:{nil},pollInterval:0.05)
    _ = try polled.calendars()
    func seen()throws->CalendarEvent?{try polled.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.eventID==block.eventID}}
    let original=try seen()!
    google.patchDelay=0.3;answer=nil;second=nil
    polled.saveInBackground(later(original,600),replacing:original){answer=$0}
    polled.saveInBackground(later(try seen()!,600),replacing:try seen()!){second=$0}
    var external=google.events[block.eventID]!;external["summary"]="Cambiado en el móvil";google.store(block.eventID,external)
    wait{answer != nil && second != nil}
    google.patchDelay=0
    wait{(try? seen())??.title=="Cambiado en el móvil"}
    try checks.check("A move never overwrites a change made elsewhere meanwhile",(try? second?.get())==nil
        && google.events[block.eventID]?["summary"] as? String=="Cambiado en el móvil" && (try seen())?.start==original.start)
}

/// A booked room is not a guest here, so it is never sent: neither may it be taken away, nor anything else that the app does not read.
func googleRoomChecks(_ checks:Checks)throws{
    let google=FakeGoogle(),service=makeGoogleCalendarService(store:MemoryCredentials(),transport:google,local:{nil},pollInterval:nil)
    _ = try service.calendars()
    let day=Calendar.current.startOfDay(for:Date()),start=day.addingTimeInterval(10*3600),rule=["RRULE:FREQ=WEEKLY;BYDAY=MO;COUNT=10"],first=start.addingTimeInterval(-7*86400)
    let guest:[String:Any]=["email":"ana@example.com","displayName":"Ana","responseStatus":"accepted"],room:[String:Any]=["email":"sala@resource.calendar.google.com","displayName":"Sala 2","resource":true]
    func rooms(_ id:String)->[String]{(google.events[id]?["attendees"] as? [[String:Any]] ?? []).filter{$0["resource"] as? Bool==true}.compactMap{$0["email"] as? String}}
    // All there before the first reading.
    google.store("sala",["summary":"Con sala","start":["dateTime":CalendarDates.text(start)],"end":["dateTime":CalendarDates.text(start.addingTimeInterval(3600))],"attendees":[guest,room]])
    google.store("serie",["summary":"Serie con sala","visibility":"private","transparency":"transparent","attachments":[["fileUrl":"https://example.com/acta"]],"reminders":["useDefault":false,"overrides":[["method":"email","minutes":60],["method":"popup","minutes":10]]],"start":["dateTime":CalendarDates.text(first)],"end":["dateTime":CalendarDates.text(first.addingTimeInterval(1800))],"recurrence":rule,"attendees":[guest,room]])
    var one=google.events["serie"]!;one["recurrence"]=nil;one["recurringEventId"]="serie";one["start"]=["dateTime":CalendarDates.text(start)];one["end"]=["dateTime":CalendarDates.text(start.addingTimeInterval(1800))];one["originalStartTime"]=["dateTime":CalendarDates.text(start)];one["attendees"]=[guest,room];google.store("serie_\(Int(start.timeIntervalSince1970))",one)
    let booked=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.eventID=="sala"}!
    var putOff=booked;putOff.start=CalendarDates.text(start.addingTimeInterval(1800));putOff.end=CalendarDates.text(start.addingTimeInterval(5400));putOff.tellsGuests=true
    let put=try service.save(putOff,replacing:booked),asked=google.requests.last!
    try checks.check("Moving an event keeps its room and its guests' answers, and Google still tells them",rooms("sala").count==1 && sentBody(asked)["attendees"]==nil
        && put.attendees.first?.status=="accepted" && asked.url!.query!.contains("sendUpdates=all"))
    var named=put;named.title="Otro nombre";named.tellsGuests=true
    let renamed=try service.save(named,replacing:put)
    try checks.check("An edit sends only what it changes",Set(sentBody(asked).keys)==["start","end"] && Set(sentBody(google.requests.last!).keys)==["summary"])
    var coloured=renamed;coloured.colorID="3";coloured.reminderMinutes=5
    _=try service.save(coloured,replacing:renamed)
    try checks.check("…also a colour and a reminder",Set(sentBody(google.requests.last!).keys)==["colorId","reminders"] && rooms("sala").count==1)
    var fewer=coloured;fewer.attendees=[];fewer.tellsGuests=true
    _=try service.save(fewer,replacing:try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.eventID=="sala"}!)
    try checks.check("Guests that do change leave the room",rooms("sala").count==1 && (google.events["sala"]?["attendees"] as? [Any])?.count==1)
    // Two on screen and one by mail: «Sin aviso» leaves only the mail.
    google.events["sala"]!["reminders"]=["useDefault":false,"overrides":[["method":"popup","minutes":10],["method":"email","minutes":60],["method":"popup","minutes":30]]]
    func reminders(_ id:String)->[String]{((google.events[id]?["reminders"] as? [String:Any])?["overrides"] as? [[String:Any]] ?? []).map{"\($0["method"]!) \($0["minutes"]!)"}.sorted()}
    var silent=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.eventID=="sala"}!
    silent.reminderMinutes=10
    var none=silent;none.reminderMinutes=nil
    let quiet=try service.save(none,replacing:silent)
    try checks.check("«Sin aviso» takes every reminder on screen and keeps the mail (\(reminders("sala")))",reminders("sala")==["email 60"] && quiet.reminderMinutes==nil)
    let inSeries=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.seriesID=="serie"}!
    var onwards=inSeries;onwards.title="Con sala desde hoy";onwards.reminderMinutes=5;onwards.tellsGuests=true
    let mark=google.requests.count
    let continued=try service.saveSeries(onwards,occurrence:inSeries,scope:.following)
    let writes=google.requests[mark...].filter{$0.httpMethod=="POST" || $0.httpMethod=="PATCH"}
    try checks.check("The new series asks for the room once the old one has let it go",writes.map{$0.httpMethod!}==["POST","PATCH","PATCH"]
        && (sentBody(writes[0])["attendees"] as? [Any])?.count==1 && sentBody(writes[1])["recurrence"] != nil && (sentBody(writes[2])["attendees"] as? [Any])?.count==2 && continued.hasRoom)
    let new=google.events[continued.eventID] ?? [:]
    try checks.check("…and what else the series had",new["visibility"] as? String=="private" && new["transparency"] as? String=="transparent" && (new["attachments"] as? [Any])?.count==1
        && reminders(continued.eventID)==["email 60","popup 5"])
    try checks.check("«Este y los siguientes» keeps the room in both halves",rooms("serie").count==1 && rooms(continued.eventID).count==1
        && (google.events[continued.eventID]?["attendees"] as? [[String:Any]])?.count==2)
}
private func sentBody(_ request:URLRequest)->[String:Any]{request.httpBody.flatMap{try? JSONSerialization.jsonObject(with:$0) as? [String:Any]} ?? [:]}
