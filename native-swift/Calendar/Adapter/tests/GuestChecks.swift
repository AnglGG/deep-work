import Foundation
@testable import CalendarAdapter
import CalendarDomain

/// Google writes to the guests of an event only when Ángel has seen it: by every way there is of writing, now, queued and after a restart.
func guestChecks(_ root:URL,_ checks:Checks)throws{
    let google=FakeGoogle();google.calendarItems.append(["id":"otro","summary":"Otro","accessRole":"owner"])
    let day=Calendar.current.startOfDay(for:Date()),start=day.addingTimeInterval(10*3600)
    func span(_ from:Date)->[String:Any]{["start":["dateTime":CalendarDates.text(from)],"end":["dateTime":CalendarDates.text(from.addingTimeInterval(3600))],
        "attendees":[["email":"yo@example.com","self":true,"organizer":true],["email":"ana@example.com"],["email":"luis@example.com"],["email":"sala@example.com","resource":true]]]}
    for index in 0..<15{
        google.store("suelto\(index)",span(start).merging(["summary":"Suelto \(index)"]){$1})
        google.store("serie\(index)",span(start.addingTimeInterval(-7*86400)).merging(["summary":"Serie \(index)","recurrence":["RRULE:FREQ=WEEKLY;COUNT=10"]]){$1})
        google.store("serie\(index)x",span(start).merging(["summary":"Serie \(index)","recurringEventId":"serie\(index)","originalStartTime":["dateTime":CalendarDates.text(start)]]){$1})
    }
    func service(_ transport:any GoogleTransport,background:Bool,_ folder:URL?=nil)->EventKitCalendarService{
        makeGoogleCalendarService(store:MemoryCredentials(),transport:transport,local:{nil},pollInterval:nil,background:background,cacheDirectory:folder)
    }
    func read(_ service:EventKitCalendarService)->[CalendarEvent]{
        var events:[CalendarEvent]=[]
        settle{events=(try? service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"])) ?? [];return !events.isEmpty}
        return events
    }
    /// `sendUpdates` of every write of an event since `mark`.
    func mail(_ mark:Int)->[String]{google.requests[mark...].filter{$0.httpMethod != "GET" && $0.url!.host != "oauth2.googleapis.com"}
        .compactMap{URLComponents(url:$0.url!,resolvingAgainstBaseURL:false)?.queryItems?.first{$0.name=="sendUpdates"}?.value}}
    func later(_ event:CalendarEvent,yes:Bool)->CalendarEvent{
        var value=event;value.start=CalendarDates.text(CalendarDates.parse(event.start)!.addingTimeInterval(1800));value.end=CalendarDates.text(CalendarDates.parse(event.end)!.addingTimeInterval(1800));value.tellsGuests=yes;return value
    }
    func answered(_ write:(@escaping (Result<CalendarEvent,Error>)->Void)throws->Void)throws->CalendarEvent{
        var answer:Result<CalendarEvent,Error>?;try write{answer=$0};settle{answer != nil}
        guard let answer else{throw NSError(domain:"no answer",code:1)};return try answer.get()
    }
    /// Refused by the door and for that reason, not because the event had changed.
    func unagreed(_ name:String,_ work:()throws->Void)throws{
        var why="";do{try work()}catch{why=error.localizedDescription};try checks.check("\(name) (\(why))",why.contains("Google les escribiría"))
    }
    let now=service(google,background:false),queued=service(google,background:true)
    settle{(try? queued.calendars()) != nil}
    // `then`: a day cut off from its series is no longer of it, so the second write goes to another one.
    let ways:[(name:String,service:EventKitCalendarService,id:String,then:String,write:(CalendarEvent,CalendarEvent)throws->CalendarEvent)]=[
        ("save",now,"suelto0","suelto0",{try now.save($0,replacing:$1)}),
        ("saveInBackground",queued,"suelto1","suelto1",{fields,old in try answered{queued.saveInBackground(fields,replacing:old,completion:$0)}}),
        ("series, this",now,"serie2x","serie2x",{try now.saveSeries($0,occurrence:$1,scope:.this)}),
        ("series, all",now,"serie3x","serie3x",{try now.saveSeries($0,occurrence:$1,scope:.all)}),
        ("series, following",now,"serie4x","serie11x",{try now.saveSeries($0,occurrence:$1,scope:.following)}),
        ("queued series, all",queued,"serie5x","serie5x",{fields,old in try answered{_ = try queued.saveSeriesInBackground(fields,occurrence:old,scope:.all,completion:$0)}}),
        ("queued series, following",queued,"serie6x","serie12x",{fields,old in try answered{_ = try queued.saveSeriesInBackground(fields,occurrence:old,scope:.following,completion:$0)}}),
    ]
    for way in ways{
        // A series split in two: the old one is cut and the room is asked for apart, both in silence.
        let split=way.name.hasSuffix("following") ? ["none","none"]:[]
        // A queued split shows its own copy until the next reading: asked for again meanwhile.
        func current(_ id:String)throws->CalendarEvent{
            var event:CalendarEvent?;settle{event=read(way.service).first{$0.eventID==id};if event==nil{way.service.syncNow(force:true)};return event != nil}
            guard let event else{throw NSError(domain:"unread \(id)",code:1)};return event
        }
        var event=try current(way.id),mark=google.requests.count
        try checks.check("\(way.name): two people, not him nor the room",later(event,yes:false).guestsTold(over:event)==2)
        try unagreed("\(way.name): an hour nobody agreed to is refused"){_ = try way.write(later(event,yes:false),event)}
        try checks.check("\(way.name): and nothing left",google.requests[mark...].allSatisfy{$0.httpMethod=="GET" || $0.url!.host=="oauth2.googleapis.com"})
        event=try current(way.id);mark=google.requests.count
        var quiet=event;quiet.colorID="5";quiet.notes="Mías";quiet.reminderMinutes=5
        _ = try way.write(quiet,event)
        try checks.check("\(way.name): a colour, a note and a reminder go out in silence \(mail(mark))",mail(mark)==["none"]+split)
        event=try current(way.then);mark=google.requests.count
        let back=try way.write(later(event,yes:true),event)
        try checks.check("\(way.name): agreed, they are told once \(mail(mark))",mail(mark)==["all"]+split)
        try checks.check("\(way.name): the yes stays in no event",!back.tellsGuests && read(way.service).allSatisfy{!$0.tellsGuests})
        mark=google.requests.count
        try unagreed("\(way.name): and is no good for the next change"){let next=try current(way.then);_ = try way.write(later(next,yes:back.tellsGuests),next)}
        try checks.check("\(way.name): of which nobody hears",!mail(mark).contains("all"))
    }
    // Another calendar: told once, by the request that takes it there; with a new hour too, by the one of the hour.
    for (id,service,hour) in [("suelto8",now,false),("suelto9",queued,false),("suelto10",now,true)]{
        guard let event=read(service).first(where:{$0.eventID==id}) else{throw NSError(domain:"unread \(id)",code:1)}
        func write(_ value:CalendarEvent)throws->CalendarEvent{try service===now ? now.save(value,replacing:event):answered{queued.saveInBackground(value,replacing:event,completion:$0)}}
        var away=hour ? later(event,yes:false):event;away.calendarID="otro"
        try unagreed("another calendar (\(id)): refused without his yes"){_ = try write(away)}
        away.tellsGuests=true;let mark=google.requests.count;_ = try write(away)
        try checks.check("another calendar (\(id)): told once \(mail(mark))",mail(mark).filter{$0=="all"}.count==1)
    }
    // A booked room is nobody: with it alone there is nothing to agree to, and nothing is sent.
    google.store("solo",["summary":"Con sala","start":["dateTime":CalendarDates.text(start)],"end":["dateTime":CalendarDates.text(start.addingTimeInterval(3600))],
        "attendees":[["email":"yo@example.com","self":true,"organizer":true],["email":"sala@example.com","resource":true]]])
    let booked=service(google,background:false)
    guard let room=read(booked).first(where:{$0.eventID=="solo"}) else{throw NSError(domain:"unread solo",code:1)}
    let roomMark=google.requests.count
    _ = try booked.save(later(room,yes:false),replacing:room)
    try checks.check("a room alone: no guests, no question, no mail \(mail(roomMark))",room.hasRoom && !room.shared && later(room,yes:false).guestsTold(over:room)==0 && room.guestsTold(over:nil)==0 && !mail(roomMark).contains("all"))
    // A colour «Este y los siguientes» in a series with a video call: the new series has another link.
    for scope in CalendarScope.allCases{
        let id="serie\(8+CalendarScope.allCases.firstIndex(of:scope)!)x"
        google.store(id,google.events[id]!.merging(["hangoutLink":"https://meet.google.com/abc-defg-hij"]){$1})
        let fresh=service(google,background:false)
        guard let event=read(fresh).first(where:{$0.eventID==id}) else{throw NSError(domain:"unread \(id)",code:1)}
        var blue=event;blue.colorID="7";var mark=google.requests.count
        if scope == .following{
            try unagreed("another link: refused without his yes"){_ = try fresh.saveSeries(blue,occurrence:event,scope:scope)}
            blue.tellsGuests=true;mark=google.requests.count
        }
        _ = try fresh.saveSeries(blue,occurrence:event,scope:scope)
        try checks.check("another link (\(scope)): only the split series tells \(mail(mark))",mail(mark)==(scope == .following ? ["all","none","none"]:["none"]))
    }
    // New ones.
    var new=CalendarEvent(calendarID:"cal",title:"Nueva",start:CalendarDates.text(start),end:CalendarDates.text(start.addingTimeInterval(3600)));new.attendees=[CalendarAttendee(email:"ana@example.com")]
    var mark=google.requests.count
    try unagreed("create: invited without agreeing, refused"){_ = try now.save(new,replacing:nil)}
    try unagreed("create, queued: refused too"){_ = try queued.createInBackground(new){_ in}}
    try checks.check("create: and nothing left",mail(mark).isEmpty)
    new.tellsGuests=true
    let shown=try answered{done in let shown=try queued.createInBackground(new,completion:done);if shown?.tellsGuests != false{throw NSError(domain:"kept",code:1)}}
    try checks.check("create: agreed, they are invited",mail(mark)==["all"] && !shown.tellsGuests)

    // With no network it waits on disk, and leaves after a restart as it was agreed.
    let folder=root.appendingPathComponent("guests"),down=SlowTransport(google,delay:0);down.failWrites=true
    let offline=service(down,background:true,folder.appendingPathComponent("a"));settle{(try? offline.calendars()) != nil}
    let moved=read(offline).first{$0.eventID=="suelto6"}!,painted=read(offline).first{$0.eventID=="suelto7"}!
    offline.saveInBackground(later(moved,yes:true),replacing:moved){_ in}
    var blue=painted;blue.colorID="7";offline.saveInBackground(blue,replacing:painted){_ in}
    // A split cut short half way goes on with the series it had made: they are told once.
    let half=service(google,background:true,folder.appendingPathComponent("half"));settle{(try? half.calendars()) != nil}
    guard let whole=read(half).first(where:{$0.eventID=="serie7x"}) else{throw NSError(domain:"unread serie7x",code:1)}
    let halfMark=google.requests.count;google.failPatches=1
    _ = try answered{_ = try half.saveSeriesInBackground(later(whole,yes:true),occurrence:whole,scope:.following,completion:$0)}
    try checks.check("a split tried again tells them once \(mail(halfMark))",google.failPatches==0 && mail(halfMark).filter{$0=="all"}.count==1
        && google.requests[halfMark...].filter{$0.httpMethod=="POST" && $0.url!.path.hasSuffix("/events")}.count==1)
    let file="google-calendar-outbox.json"
    func ops(_ name:String="a")->[[String:Any]]{(try? Data(contentsOf:folder.appendingPathComponent(name+"/"+file))).flatMap{try? JSONSerialization.jsonObject(with:$0) as? [[String:Any]]} ?? []}
    settle{ops().count==2}
    // A series with a change on its way takes no other: refused before the yes is taken, so nothing of the second is kept nor told.
    google.store("serie13y",span(start.addingTimeInterval(3*3600)).merging(["summary":"Serie 13","recurringEventId":"serie13","originalStartTime":["dateTime":CalendarDates.text(start.addingTimeInterval(3*3600))]]){$1})
    let cut=SlowTransport(google,delay:0);cut.failWrites=true
    let busy=service(cut,background:true,folder.appendingPathComponent("busy"));settle{(try? busy.calendars()) != nil}
    let its=read(busy),busyMark=google.requests.count
    guard let one=its.first(where:{$0.eventID=="serie13x"}),let two=its.first(where:{$0.eventID=="serie13y"}) else{throw NSError(domain:"unread serie13",code:1)}
    _ = try busy.saveSeriesInBackground(later(one,yes:true),occurrence:one,scope:.following){_ in}
    settle{ops("busy").count==1};let first=ops("busy").first?["opID"] as? String
    for yes in [true,false]{
        var why="";do{_ = try busy.saveSeriesInBackground(later(two,yes:yes),occurrence:two,scope:.following){_ in}}catch{why=error.localizedDescription}
        try checks.check("a second change of a series on its way is refused, agreed or not (\(yes), \(why))",why.contains("aún no ha llegado a Google") && ops("busy").map{$0["opID"] as? String}==[first] && first != nil)
    }
    cut.failWrites=false;busy.syncNow(force:true);settle(20){ops("busy").isEmpty}
    try checks.check("…and only the first one tells them, once \(mail(busyMark))",ops("busy").isEmpty && mail(busyMark).filter{$0=="all"}.count==1)
    /// The queue as another run of the app finds it.
    func restarted(_ name:String,_ queue:[[String:Any]])throws->[String]{
        let place=folder.appendingPathComponent(name);try FileManager.default.createDirectory(at:place,withIntermediateDirectories:true)
        try JSONSerialization.data(withJSONObject:queue).write(to:place.appendingPathComponent(file))
        let mark=google.requests.count,again=service(google,background:true,place);settle{(try? again.calendars()) != nil};_ = read(again);again.syncNow(force:true)
        settle{mail(mark).count==2};return mail(mark)
    }
    let kept=ops()
    try checks.check("a queued write keeps what was agreed over a restart",try kept.count==2 && restarted("b",kept).sorted()==["all","none"])
    let before=kept.map{op in var op=op;op["tells"]=nil;return op}
    try checks.check("one queued by the version before goes out as it did",try restarted("c",before)==["all","all"])
    // Two changes that leave as one: the hour he agreed to is still told, also with a colour after it.
    let queue=GoogleCalendarOutbox(directory:nil)
    func op(_ id:String,_ event:CalendarEvent,_ tells:Bool)->GoogleOutboxOp{GoogleOutboxOp(opID:id,kind:.patch,calendarID:"cal",eventID:event.eventID,generation:0,event:event,expected:moved,expectedEtag:nil,scope:nil,createdAt:Date(),tells:tells)}
    queue.enqueue(op("1",moved,false));queue.enqueue(op("2",moved,true));queue.enqueue(op("3",moved,false))
    try checks.check("changes that leave together keep the yes",queue.snapshotAll().map(\.tells)==[true])
}
