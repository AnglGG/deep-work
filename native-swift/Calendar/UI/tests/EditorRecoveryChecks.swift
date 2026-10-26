import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

func editorRecoveryChecks(_ checks:Checks) throws {
    let storage = MemorySettings(), service = Service(), clock = Clock(), sessions = try makeSessions(storage:MemorySessions(),clock:clock)
    service.events = [event()]
    let calendar = try controller(storage,service,sessions,clock); calendar.refresh()
    let screen = CalendarScreen(controller:calendar,presentationNow:{ Date(timeIntervalSince1970:clock.now/1000) }), window = NSWindow(contentRect:screen.bounds,styleMask:.borderless,backing:.buffered,defer:false)
    window.isReleasedWhenClosed = false; window.contentView = screen
    screen.openEditor(service.events[0]); let editor = screen.editor!
    editor.title.stringValue = "Confirmado fuera"; editor.expectation.stringValue = "Datos locales pendientes"; storage.fail = true
    editor.save()
    try checks.check("Partial write retains draft and confirmed external reference", screen.editor === editor && editor.externalSaved && editor.event?.title == "Confirmado fuera" && service.writes == 1 && editor.message.contains("Faltan los datos locales"))
    storage.fail = false; editor.save()
    try checks.check("Retry only saves pending local metadata without repeating external edit", screen.editor == nil && service.writes == 1 && calendar.plans()[0].expectation == "Datos locales pendientes")
    screen.openEditor(service.events[0]); let conflict = screen.editor!; conflict.title.stringValue = "Borrador"
    service.events[0].title = "Cambio externo"; conflict.save()
    try checks.check("Conflict retains same native draft without overwriting external data", screen.editor === conflict && conflict.title.stringValue == "Borrador" && service.events[0].title == "Cambio externo" && service.writes == 1)
    screen.closeEditor(); calendar.dismissConflict()
    var guest = service.events[0]; guest.hasOtherAttendees = true; service.events[0] = guest; screen.refresh(); screen.openEditor(guest)
    let readonly = screen.editor!; readonly.priority.state = .on; readonly.save()
    try checks.check("Readonly external fields allow local plan metadata", screen.editor == nil && calendar.plans()[0].priority && service.writes == 1)
    var recurrent = guest; recurrent.hasOtherAttendees = false; recurrent.recurrent = true; screen.openEditor(recurrent)
    try checks.check("Recurrent editor explains occurrence scope and hides delete", screen.editor!.context.contains("Solo esta ocurrencia") && screen.editor!.controls[2].isHidden)
    screen.closeEditor(); screen.openEditor(nil,manual:true); let manual = screen.editor!
    manual.end.dateValue = manual.start.dateValue.addingTimeInterval(3600); manual.intervalChanged()
    try checks.check("Manual minutes follow interval until explicit edit", Double(manual.effective.stringValue) == 60)
    manual.effective.stringValue = "12"; manual.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification,object:manual.effective))
    manual.end.dateValue.addTimeInterval(600); manual.intervalChanged()
    try checks.check("Manual explicit effective minutes remain intact", manual.effective.stringValue == "12")
    screen.closeEditor()
    let upcoming = event("Próximo",offset:7200); service.events = [upcoming]; screen.refresh(); screen.openEditor(upcoming)
    try checks.check("Future plan retains early start context and original event", screen.editor!.context.contains("Inicio anticipado") && screen.editor!.context.contains("plan intacto") && screen.editor!.controls[3].title.contains("90 min"))
    screen.closeEditor()
    try checks.check("Recovery fixture stays hidden and inactive", !window.isVisible && !NSApp.isActive)
}
