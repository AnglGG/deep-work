import Foundation
import CalendarAdapter
import CalendarDomain

/// BloqueEditor through the Google connector: colour, guests, Meet, reminders and the three series scopes.
func googleBlockChecks(_ checks:Checks)throws{
    let google=FakeGoogle(),credentials=MemoryCredentials()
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
    google.store("ser_\(Int(start.timeIntervalSince1970))",occurrence(start))
    var draft=CalendarEvent(calendarID:"cal",title:"Revisión",start:CalendarDates.text(start),end:CalendarDates.text(start.addingTimeInterval(3600)))
    draft.colorID="7";draft.notes="Notas";draft.attendees=[CalendarAttendee(email:"ana@example.com",name:"Ana")];draft.addMeet=true;draft.reminderMinutes=10
    let created=try service.save(draft,replacing:nil)
    let request=google.requests.last!,query=URLComponents(url:request.url!,resolvingAgainstBaseURL:false)?.queryItems ?? []
    let sent=google.events[created.eventID] ?? [:]
    try checks.check("Insert sends colour, description, guests and a Meet request",sent["colorId"] as? String=="7" && sent["description"] as? String=="Notas"
        && (sent["attendees"] as? [[String:Any]])?.first?["email"] as? String=="ana@example.com")
    try checks.check("Meet and guests ask conferenceDataVersion=1 and sendUpdates=all",query.contains{$0.name=="conferenceDataVersion" && $0.value=="1"} && query.contains{$0.name=="sendUpdates" && $0.value=="all"})
    try checks.check("Created event reads back colour, guest, Meet link and reminder",created.colorID=="7" && created.attendees.map(\.name)==["Ana"]
        && created.meetURL=="https://meet.google.com/abc-defg-hij" && created.reminderMinutes==10 && created.hasOtherAttendees)
    var recolored=created;recolored.colorID="";recolored.attendees=[];recolored.meetURL="";recolored.reminderMinutes=nil
    let cleared=try service.save(recolored,replacing:created)
    let patch=sentBody(google.requests.last!)
    try checks.check("Clearing colour, guests and Meet sends nulls and an empty guest list",patch["colorId"] is NSNull && (patch["attendees"] as? [Any])?.isEmpty==true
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
    var next=listed;next.title="Desde hoy"
    let following=try service.saveSeries(next,occurrence:listed,scope:.following)
    let cut=(google.events["ser"]?["recurrence"] as? [String])?.first ?? ""
    try checks.check("«Este y los siguientes» ends the series before this occurrence and drops COUNT",cut.hasPrefix("RRULE:FREQ=WEEKLY;BYDAY=MO;UNTIL=") && !cut.contains("COUNT"))
    try checks.check("…and starts a new series from it",following.recurrent && following.title=="Desde hoy" && google.events[following.eventID]?["recurrence"] as? [String]==["RRULE:FREQ=WEEKLY;BYDAY=MO"])
    let old=try service.read(start:day,end:day.addingTimeInterval(86400),calendarIDs:["cal"]).first{$0.seriesID=="ser"}!
    try service.deleteSeries(old,scope:.all)
    try checks.check("Deleting «Todos» removes the series' first event",google.events["ser"]==nil && following.eventID != "ser")
}
private func sentBody(_ request:URLRequest)->[String:Any]{request.httpBody.flatMap{try? JSONSerialization.jsonObject(with:$0) as? [String:Any]} ?? [:]}
