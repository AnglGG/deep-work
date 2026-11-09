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
