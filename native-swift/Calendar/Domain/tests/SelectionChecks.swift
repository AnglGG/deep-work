import Foundation
import Sessions
import CalendarDomain

func selectionChecks(_ checks:Checks)throws{
    let settings=MemorySettings(),service=Service(),clock=Clock()
    let sessions=try makeSessions(storage:MemorySessions(),clock:clock),calendar=try controller(settings,service,sessions,clock)
    service.events=[event()];calendar.refresh()
    try checks.check("Missing visibles migrate to destination",calendar.settings.visibleIDs==["work"] && settings.values["calendarVisibleIDs"] == .array([.string("work")]))
    try calendar.configure(enabled:true,destination:"shared")
    try checks.check("Destination change never changes migrated visibility",calendar.settings.visibleIDs==["work"])
    try calendar.configure(enabled:true,destination:"work")
    let plan=try calendar.prepareStart(service.events[0]);try checks.check("Normalized duration and kind",plan.minutes==90 && plan.kind=="deep")
    try calendar.setKind("shallow",event:service.events[0]);try checks.check("Series classification persists",calendar.workKind(service.events[0])=="shallow")
    service.events[0].title="External edit"
    try checks.rejects("Start revalidates current event"){_ = try calendar.prepareStart(event())}
    let later=event("Bloque de otro día",offset:2*86400,minutes:45);service.events.append(later)
    try checks.check("Block outside the schedule day still starts",try calendar.prepareStart(later).minutes==45)
    service.events.removeLast()
    try calendar.configure(enabled:true,visibleIDs:[]);calendar.refresh()
    try checks.check("Explicit empty selection reads nothing",calendar.schedule.events.isEmpty && calendar.settings.visibleIDs.isEmpty)
    var shared=event("Shared");shared.calendarID="shared";service.events.append(shared)
    try calendar.configure(enabled:true,destination:"work",visibleIDs:["shared"]);calendar.refresh()
    try checks.check("Visible readonly independent of destination",calendar.schedule.events.first?.calendarID=="shared" && calendar.settings.destination=="work")
    service.fail=true;calendar.refresh();try checks.check("Query failures are represented",calendar.schedule.status=="error")
    service.fail=false;service.permission = .denied;calendar.refresh();try checks.check("Permission denied represented",calendar.schedule.status=="error")
    calendar.requestPermission{_ in};calendar.refresh();try checks.check("Permission retry recovers",calendar.schedule.status=="ready")
    settings.fail=true;try checks.rejects("Settings rollback"){try calendar.configure(enabled:false)}
    try checks.check("Failed settings do not publish",calendar.settings.enabled)
    settings.fail=false;try calendar.configure(enabled:false);calendar.refresh()
    try checks.check("Disconnected queries off",calendar.schedule.status=="off")
    let restored=try controller(settings,service,sessions,clock);try checks.check("Settings reconstruct",!restored.settings.enabled && restored.settings.visibleIDs==["shared"])
}
