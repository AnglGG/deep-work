import Foundation
import Sessions
import CalendarDomain

/// The organizer's create/update/remove (BloqueEditor, BloqueGestos): every field, own events with guests, series scopes.
func blockEditorChecks(_ checks:Checks)throws{
    let settings=MemorySettings(),service=Service(),clock=Clock(),sessions=try makeSessions(storage:MemorySessions(),clock:Clock())
    let calendar=try controller(settings,service,sessions,clock);calendar.refresh();service.occurrences=true
    var fields=event("Revisión");fields.calendarID="";fields.colorID="5";fields.notes="Notas";fields.attendees=[CalendarAttendee(email:"ana@example.com")]
    let created=try calendar.create(fields)
    try checks.check("Create keeps colour, notes and guests in the destination",created.calendarID=="work" && service.events[0].colorID=="5" && service.events[0].attendees.count==1)
    var invited=service.events[0];invited.hasOtherAttendees=true;service.events[0]=invited
    var renamed=invited;renamed.title="Con Ana"
    _ = try calendar.update(invited,to:renamed)
    try checks.check("Own events with guests can be edited",service.events[0].title=="Con Ana")
    try calendar.undo();try checks.check("Undo restores the edit",service.events[0].title=="Revisión")
    let current=service.events[0];try calendar.remove(current)
    try checks.check("Remove deletes the block",service.events.isEmpty && calendar.canUndo)
    try calendar.undo();try checks.check("«Deshacer» recreates it with its fields",service.events.count==1 && service.events[0].colorID=="5" && service.events[0].title=="Revisión")
    var foreign=service.events[0];foreign.isOwn=false
    try checks.rejects("Foreign events stay read-only"){_ = try calendar.update(foreign,to:foreign)}
    var series=service.events[0];series.recurrent=true;series.seriesID="s";service.events[0]=series
    var moved=series;moved.title="Todas"
    _ = try calendar.update(series,to:moved,scope:.all)
    try checks.check("A series scope goes to the series port, without undo",service.series==[".all:Todas"] && !calendar.canUndo)
    try calendar.remove(service.events[0],scope:.following)
    try checks.check("Deleting «Este y los siguientes» goes to the series port",service.series.last==".following:delete")
    var single=service.events[0];single.title="Solo este"
    _ = try calendar.update(service.events[0],to:single,scope:.this)
    try checks.check("«Solo este» saves the occurrence with undo",service.events[0].title=="Solo este" && calendar.canUndo)
    try undoTicketChecks(checks)
    // Reconectar: a revoked Google token asks to sign in again; EventKit keeps its own error.
    service.signedOut=true
    try checks.check("A lost EventKit permission stays an error",calendar.events(in:calendar.range).status=="error")
    service.signsIn=true
    let lost=calendar.events(in:calendar.range)
    try checks.check("A revoked Google sign-in reads as «signin», not an error",lost.status=="signin" && lost.events.isEmpty
        && calendar.queryText(lost)=="Sin actualizar: Google necesita volver a entrar")
    var signedIn:Bool?
    calendar.reconnect{signedIn=$0}
    try checks.check("«Reconectar» runs the service sign-in and reads again",signedIn==true && calendar.events(in:calendar.range).status=="ready")
}

/// The «Deshacer» of one change: only what it touched goes back, over the event as it is now, and never over what changed since.
private func undoTicketChecks(_ checks:Checks)throws{
    let service=Service(),clock=Clock(),calendar=try controller(MemorySettings(),service,try makeSessions(storage:MemorySessions(),clock:clock),clock)
    calendar.refresh();service.occurrences=true
    func later(_ value:CalendarEvent,_ hours:Double)->CalendarEvent{
        var next=value;next.start=CalendarDates.text(CalendarDates.parse(value.start)!.addingTimeInterval(hours*3600));next.end=CalendarDates.text(CalendarDates.parse(value.end)!.addingTimeInterval(hours*3600));return next
    }
    func now(_ id:String)->CalendarEvent{service.events.first{$0.eventID==id}!}
    func outside(_ id:String,_ change:(inout CalendarEvent)->Void){change(&service.events[service.events.firstIndex{$0.eventID==id}!]);calendar.refresh()}
    let made=try calendar.create(event("Informe")),creation=calendar.undoTicket,id=made.eventID
    _=try calendar.update(now(id),to:later(now(id),1));let move=calendar.undoTicket
    outside(id){$0.notes="Llevar el contrato"}
    try calendar.undo(move)
    try checks.check("Undoing a move keeps the note written since in another place",now(id).notes=="Llevar el contrato" && CalendarDates.parse(now(id).start)==CalendarDates.parse(made.start))
    try checks.rejects("Undoing a create never deletes what was added since"){try calendar.undo(creation)}
    try checks.check("…and the block stays",service.events.contains{$0.eventID==id})
    var noted=now(id);noted.notes="Mío";_=try calendar.update(now(id),to:noted);let note=calendar.undoTicket
    outside(id){$0.notes="De otro sitio"}
    try checks.rejects("Undoing a note never writes over a newer one"){try calendar.undo(note)}
    try checks.check("…which stays",now(id).notes=="De otro sitio")
    outside(id){$0.notes="Mío";$0.start=later($0,2).start;$0.end=later($0,2).end}
    try calendar.undo(note)
    try checks.check("Undoing a note leaves the hour changed since",now(id).notes=="Llevar el contrato" && CalendarDates.parse(now(id).start)==CalendarDates.parse(made.start)!.addingTimeInterval(7200))
    // A block of another day: `schedule` only keeps one.
    let far=try calendar.create(later(event("Mañana"),24)),there=far.eventID
    _=try calendar.update(now(there),to:later(now(there),1));let away=calendar.undoTicket
    try checks.check("The block of tomorrow is out of the kept day",!calendar.schedule.events.contains{$0.eventID==there})
    outside(there){$0=later($0,2)}
    try checks.rejects("Moved elsewhere since, a block of any day is left alone"){try calendar.undo(away)}
    try checks.check("…where it is",CalendarDates.parse(now(there).start)==CalendarDates.parse(far.start)!.addingTimeInterval(3*3600))
    outside(there){$0=later($0,-2)}
    try calendar.undo(away)
    try checks.check("Untouched since, it goes back",CalendarDates.parse(now(there).start)==CalendarDates.parse(far.start))
    // Deleted and brought back, it is a new event: the step before still finds it, on any day.
    _=try calendar.update(now(there),to:later(now(there),1));let before=calendar.undoTicket
    try calendar.remove(now(there));try calendar.undo();let back=calendar.restoredEventID!
    try calendar.undo(before)
    try checks.check("A block deleted and brought back still goes back a step",back != there && CalendarDates.parse(now(back).start)==CalendarDates.parse(far.start) && calendar.currentID(there)==back)
    // A video call Google has said nothing of: whoever takes it back asks for none, and another change leaves it alone.
    let quick=try calendar.create(event("Llamada")).eventID
    outside(quick){$0.attendees=[CalendarAttendee(email:"ana@example.com")];$0.hasOtherAttendees=true}
    var video=now(quick);video.addMeet=true;video.tellsGuests=true;_=try calendar.update(now(quick),to:video);let called=calendar.undoTicket
    outside(quick){$0.addMeet=false}
    try checks.check("A video call asked for and not seen yet is still somebody's news to take back",calendar.telling(called).guests==1)
    var named=now(quick);named.title="Llamada con Ana";_=try calendar.update(now(quick),to:named);let naming=calendar.undoTicket
    outside(quick){$0.meetURL="https://meet.google.com/abc-defg-hij"}
    try calendar.undo(naming,tellingGuests:true)
    try checks.check("Taking back a name leaves the video call that came meanwhile",now(quick).title=="Llamada" && now(quick).meetURL.hasSuffix("abc-defg-hij"))
    try calendar.undo(called,tellingGuests:true)
    try checks.check("Taken back with its link, it goes",now(quick).meetURL.isEmpty && !now(quick).addMeet)
    video=now(quick);video.addMeet=true;_=try calendar.update(now(quick),to:video);let again=calendar.undoTicket
    outside(quick){$0.addMeet=false};try calendar.undo(again,tellingGuests:true)
    try checks.check("…and without it too: it says that there was one asked for",service.replaced?.addMeet==true && !now(quick).addMeet)
    // Taken away and wanted back: another one, and it is known that its link is not the same.
    outside(quick){$0.meetURL="https://meet.google.com/abc-defg-hij"}
    var bare=now(quick);bare.meetURL="";_=try calendar.update(now(quick),to:bare);let gone=calendar.undoTicket
    try checks.check("A video call taken away comes back as another",calendar.telling(gone).newMeet && calendar.telling(gone).guests==1)
    try calendar.undo(gone,tellingGuests:true)
    try checks.check("…asked for again",now(quick).addMeet && now(quick).meetURL.isEmpty)
}
