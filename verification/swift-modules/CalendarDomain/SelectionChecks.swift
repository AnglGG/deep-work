import Foundation
import Sessions
import CalendarDomain

func selectionChecks(_ checks:Checks)throws{
    let settings=MemorySettings(),service=Service(),clock=Clock()
    let sessions=try makeSessions(storage:MemorySessions(),clock:clock),calendar=try controller(settings,service,sessions,clock)
    service.events=[event()];calendar.refresh()
    try checks.check("Missing visibles migrate to destination",calendar.settings.visibleIDs==["work"])
    try checks.check("Preparation reads selected event",calendar.preparedEvent?.eventID=="essay")
    try checks.check("Objective follows preparation",calendar.preparedObjective("Mine")=="Escribir el ensayo")
    let plan=try calendar.prepareStart(service.events[0]);try checks.check("Normalized duration and kind",plan.minutes==90 && plan.kind=="deep")
    try calendar.setKind("shallow",event:service.events[0]);try checks.check("Series classification persists",calendar.workKind(service.events[0])=="shallow")
    service.events[0].title="External edit"
    try checks.rejects("Start revalidates current event"){_ = try calendar.prepareStart(event())}
    calendar.refreshUpcoming();calendar.detachDuration()
    try checks.check("Detached duration retains free timer",try calendar.prepareStart(service.events[0]).minutes==45)
    calendar.dismissPreparation();try checks.check("Dismissed preparation stays hidden",calendar.preparedEvent==nil)
    try calendar.configure(enabled:true,visibleIDs:[]);calendar.refresh()
    try checks.check("Explicit empty selection reads nothing",calendar.schedule.events.isEmpty && calendar.settings.visibleIDs.isEmpty)
    var shared=event("Shared");shared.calendarID="shared";service.events.append(shared)
    try calendar.configure(enabled:true,destination:"work",visibleIDs:["shared"]);calendar.refresh()
    try checks.check("Visible readonly independent of destination",calendar.schedule.events.first?.calendarID=="shared" && calendar.settings.destination=="work")
    service.fail=true;calendar.refreshUpcoming();try checks.check("Query failures remain independent",calendar.upcoming.status=="error" && calendar.schedule.status=="ready")
    service.fail=false;service.permission = .denied;calendar.refreshAgenda();try checks.check("Permission denied represented",calendar.agenda.status=="error")
    calendar.requestPermission{_ in};calendar.refreshAgenda();try checks.check("Permission retry recovers",calendar.agenda.status=="ready")
    settings.fail=true;try checks.rejects("Settings rollback"){try calendar.configure(enabled:false)}
    try checks.check("Failed settings do not publish",calendar.settings.enabled)
    settings.fail=false;try calendar.configure(enabled:false);calendar.refresh()
    try checks.check("Disconnected queries off",calendar.upcoming.status=="off" && calendar.agenda.status=="off" && calendar.schedule.status=="off")
    let restored=try controller(settings,service,sessions,clock);try checks.check("Settings reconstruct",!restored.settings.enabled && restored.settings.visibleIDs==["shared"])
    let selected=CalendarDates.selection(day:Date(),anchor:600,point:570)!
    try checks.check("Reverse selection keeps five-minute grid",selected.end.timeIntervalSince(selected.start)==1800)
    try checks.check("Invalid selection rejected",CalendarDates.selection(day:Date(),anchor:.nan)==nil)
}
