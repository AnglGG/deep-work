import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
import CaptureDomain
@testable import PlannerUI
@testable import AppShell

/// Blocks like Google Calendar end to end (BloquePopover, BloqueEditor, BloqueGestos): planner gestures and the
/// editor write through the calendar runtime to the fake Google service.
@MainActor func organizerBlockChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer, shell = fixture.app.shell!, planner = organizer.screen.planner, service = fixture.service
    func find(_ title: String) -> CalendarEvent? { service.events.first { $0.title == title } }

    // Inline create: ↵ writes a block with the typed title in the destination calendar.
    planner.onCreateBlock(fixture.at(15), fixture.at(16), "Repasar redes", false)
    try check("Inline title creates a Google block in the destination calendar", find("Repasar redes").map {
        $0.calendarID == "work" && CalendarDates.parse($0.start) == fixture.at(15) && CalendarDates.parse($0.end) == fixture.at(16)
    } ?? false)
    // ⌘↵ typed in the draft's title, as the keyboard sends it (a key equivalent the window offers before the field):
    // the editor opens and nothing is written.
    let grid = planner.grid
    grid.beginDraft(fixture.at(19), fixture.at(20)); grid.draftTitle = "Por teclado"
    let commandReturn = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: grid.window?.windowNumber ?? 0,
        context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
    let handled = grid.window?.performKeyEquivalent(with: commandReturn) == true
    try check("⌘↵ typed in a draft opens the editor without writing (handled \(handled))", handled
        && organizer.screen.blockEditor?.draft.title == "Por teclado" && find("Por teclado") == nil)
    organizer.closeEditor()
    // ⌘↵ opens the full editor with the typed title instead.
    planner.onCreateBlock(fixture.at(17), fixture.at(18), "Leer artículo", true)
    let editor = organizer.screen.blockEditor
    try check("⌘↵ on a draft opens the editor with its title and times, nothing written yet", editor.map {
        $0.draft.title == "Leer artículo" && $0.draft.start == fixture.at(17) && $0.draft.id.isEmpty && $0.superview === organizer.screen
    } ?? false && find("Leer artículo") == nil)
    try check("The editor lists writable calendars only", editor?.draft.calendars.map(\.id) == ["work"])
    var draft = editor!.draft
    draft.colorID = "5"; draft.notes = "Capítulo 3"; draft.guests = [.init(email: "ana@example.com", name: "Ana")]; draft.addMeet = true
    draft.recurrence = ["RRULE:FREQ=WEEKLY;BYDAY=MO"]
    editor!.onSave(draft)
    let saved = find("Leer artículo")
    try check("Saving a new block writes colour, description, guests, Meet and rule", saved.map {
        $0.colorID == "5" && $0.notes == "Capítulo 3" && $0.attendees.map(\.email) == ["ana@example.com"] && $0.addMeet
            && $0.recurrence == ["RRULE:FREQ=WEEKLY;BYDAY=MO"]
    } ?? false)
    try check("Saving closes the editor", organizer.screen.blockEditor == nil)

    // Editores relajados: place and reminder go to Google; a new block can be saved in Todoist as a task on its day and time.
    planner.onCreateBlock(fixture.at(18), fixture.at(19, 30), "Examen Redes", true)
    try check("A new block offers Google and the connected task origin", organizer.screen.blockEditor?.destinations == ["google", "todoist"])
    var placed = organizer.screen.blockEditor!.draft
    placed.location = "Laboratorio AC"; placed.reminderMinutes = 1440
    organizer.screen.blockEditor!.onSave(placed)
    try check("Saving writes the place and the reminder to Google", find("Examen Redes").map {
        $0.location == "Laboratorio AC" && $0.reminderMinutes == 1440 } ?? false)
    planner.onCreateBlock(fixture.at(20), fixture.at(21), "Repasar apuntes", true)
    var asTask = organizer.screen.blockEditor!.draft
    asTask.destination = "todoist"
    organizer.screen.blockEditor!.onSave(asTask)
    try check("Saved in Todoist, the block becomes a task on its day at its time; nothing is written to Google",
              spin { fixture.source.items.values.contains { $0.title == "Repasar apuntes" && $0.due == TaskDue(date: OrganizerFixture.day(fixture.today), time: "20:00") } }
              && find("Repasar apuntes") == nil && organizer.screen.blockEditor == nil)

    // BloquePopover: what the card reads.
    let own = find("Repasar redes")!
    organizer.render()
    try check("The card of an own block is editable, worded in Spanish, with its calendar", organizer.blockDetail(own.eventID).map {
        $0.editable && $0.when.contains("15:00 – 16:00") && $0.calendar == "Google · Trabajo" && $0.repeats == nil
    } ?? false)
    var foreign = fixture.event("Comité", fixture.at(12), fixture.at(13), account: "CutMax", guests: true, foreign: true)
    foreign.attendees = [CalendarAttendee(email: "marta@example.com", name: "Marta Gil", status: "accepted", organizer: true),
                         CalendarAttendee(email: "leo@example.com", name: "Leo", status: "needsAction")]
    foreign.meetURL = "https://meet.google.com/abc-defg-hij"
    service.events.append(foreign); organizer.render()
    let card = organizer.blockDetail(foreign.eventID)
    try check("Someone else's event is read-only with Meet and answers", card.map {
        !$0.editable && $0.meetURL == foreign.meetURL && $0.guestsTitle == "2 invitados" && $0.guestsSummary == "1 sí · 1 pendiente"
            && $0.guests.first?.role == "· organizador" && $0.guests.first?.mark == "✓" && $0.guests.last?.mark == "?"
    } ?? false)
    try check("The planner keeps someone else's event read-only and marks Meet", planner.state.items.contains {
        $0.id == foreign.eventID && !$0.editable && $0.account == "CutMax · Meet"
    })
    organizer.editBlock(foreign.eventID)
    try check("⌘E on someone else's event opens nothing", organizer.screen.blockEditor == nil)
    var opened: [URL] = []
    organizer.openURL = { opened.append($0) }
    planner.onJoinMeet(foreign.meetURL)
    try check("«Unirse con Google Meet» opens the Meet link", opened == [URL(string: foreign.meetURL)!])

    // Edit through the editor.
    planner.onEdit(own.eventID)
    var edit = organizer.screen.blockEditor!.draft
    try check("⌘E opens the editor on the block", edit.id == own.eventID && edit.title == "Repasar redes")
    edit.title = "Repasar redes (tema 4)"
    organizer.screen.blockEditor!.onSave(edit)
    try check("Saving an edit updates the same Google event", service.events.contains { $0.eventID == own.eventID && $0.title == "Repasar redes (tema 4)" })

    // Duplicate, copy/paste, colour.
    let count = service.events.count
    planner.onDuplicate(own.eventID)
    let copy = service.events.last!
    try check("⌘D duplicates right after the original with its length", service.events.count == count + 1 && copy.eventID != own.eventID
        && CalendarDates.parse(copy.start) == fixture.at(16) && CalendarDates.parse(copy.end) == fixture.at(17) && copy.title == "Repasar redes (tema 4)")
    let withGuests = find("Leer artículo")!
    planner.onCopy(withGuests.eventID)
    try check("⌘C keeps the block for ⌘V", planner.canPaste())
    planner.onPaste(fixture.at(20))
    let pasted = service.events.last!
    try check("⌘V pastes at the pointer with its length, without guests, Meet or rule", pasted.eventID != withGuests.eventID
        && CalendarDates.parse(pasted.start) == fixture.at(20) && CalendarDates.parse(pasted.end) == fixture.at(21)
        && pasted.attendees.isEmpty && !pasted.addMeet && pasted.recurrence.isEmpty && pasted.colorID == "5")
    planner.onColor(own.eventID, "11")
    try check("Choosing a colour writes the Google colour id", service.events.first { $0.eventID == own.eventID }?.colorID == "11")
    organizer.render()
    try check("The planner draws the chosen Google colour", planner.state.items.first { $0.id == own.eventID }?.color == Theme.googleColor("11"))

    // Delete with «Deshacer».
    planner.onDelete(copy.eventID)
    try check("⌫ deletes without asking and shows the «Deshacer» toast", !service.events.contains { $0.eventID == copy.eventID }
        && planner.toast?.message == "«Repasar redes (tema 4)» eliminado")
    planner.toast?.onUndo()
    try check("«Deshacer» brings the block back", service.events.contains { $0.title == "Repasar redes (tema 4)" && CalendarDates.parse($0.start) == fixture.at(16) })
    let back = service.events.first { $0.title == "Repasar redes (tema 4)" && CalendarDates.parse($0.start) == fixture.at(16) }!
    planner.onDelete(back.eventID)
    shell.undoNotice()
    try check("⌘Z also undoes the delete and takes its «eliminado» toast away", service.events.contains { $0.title == "Repasar redes (tema 4)" && CalendarDates.parse($0.start) == fixture.at(16) }
        && planner.toast == nil)

    // Repeating: the scope dialog first.
    var weekly = fixture.event("Reunión CutMax", fixture.at(10), fixture.at(11))
    weekly.recurrent = true; weekly.recurrence = ["RRULE:FREQ=WEEKLY;BYDAY=MO"]
    service.events.append(weekly); organizer.render()
    planner.onChangeBlock(weekly.eventID, fixture.at(10, 30), fixture.at(11, 30))
    try check("Moving a repeating event asks «Mover» with three choices first", planner.scopeDialog?.heading == "Mover «Reunión CutMax»"
        && service.series.isEmpty && CalendarDates.parse(find("Reunión CutMax")!.start) == fixture.at(10))
    planner.scopeDialog?.onCancel()
    try check("Cancelar leaves the series as it was", planner.scopeDialog == nil && CalendarDates.parse(find("Reunión CutMax")!.start) == fixture.at(10))
    planner.onChangeBlock(weekly.eventID, fixture.at(10, 30), fixture.at(11, 30))
    planner.scopeDialog?.onChoose(.following)
    try check("«Este y los siguientes» writes the series from this one", service.series.last.map { $0.eventID == weekly.eventID && $0.scope == .following && !$0.deleted } ?? false
        && CalendarDates.parse(find("Reunión CutMax")!.start) == fixture.at(10, 30))
    planner.onDelete(weekly.eventID)
    try check("Deleting a repeating event asks «Eliminar»", planner.scopeDialog?.heading == "Eliminar «Reunión CutMax»")
    planner.scopeDialog?.onChoose(.all)
    try check("«Todos» deletes the whole series", service.series.last.map { $0.scope == .all && $0.deleted } ?? false && find("Reunión CutMax") == nil)

    // Keys: the shell hands them to the editor first, then to the planner.
    planner.onEdit(own.eventID)
    let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
    try check("esc in the shell closes the open editor", shell.view.keyFirst(esc) && organizer.screen.blockEditor == nil)

    // Global ⌘N opens inline quick-create draft on the next real free slot (skipping occupied hours).
    let cmdN = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
        windowNumber: organizer.screen.window?.windowNumber ?? 0, context: nil,
        characters: "n", charactersIgnoringModifiers: "n", isARepeat: false, keyCode: 45)!
    try check("⌘N opens an inline draft on a free slot without opening the modal editor",
        shell.view.keyFirst(cmdN) && planner.grid.draft != nil && organizer.screen.blockEditor == nil)
    planner.grid.draftTitle = "Desde ⌘N"
    planner.grid.commitDraft(more: false)
    try check("Confirming the ⌘N inline draft creates the block immediately", find("Desde ⌘N") != nil)

    // ⌘K «bloque ...» creates a Google Calendar block directly.
    organizer.capture.text = "bloque Demo rápida 18:00-18:45"
    organizer.capture.onCreateBlock(CaptureBlock(title: "Demo rápida", day: OrganizerFixture.day(fixture.today), time: "18:00", durationMinutes: 45, allDay: false))
    try check("⌘K bloque creates a Google Calendar block directly",
        find("Demo rápida").map { CalendarDates.parse($0.start) == fixture.at(18) && CalendarDates.parse($0.end) == fixture.at(18, 45) } ?? false)

    // All-day block created in editor appears in the planner's all-day strip and opens its detail card.
    var allDayEv = CalendarEvent(calendarID: "work", title: "Congreso", start: CalendarDates.text(fixture.today), end: CalendarDates.text(fixture.today.addingTimeInterval(86400)))
    allDayEv.allDay = true
    organizer.createNow(allDayEv, kind: "deep", notice: "Bloque creado en Google Calendar.")
    organizer.render()
    let allDayItem = planner.state.allDay.first { $0.title == "Congreso" }
    try check("All-day blocks remain visible in the planner all-day strip", allDayItem != nil)
    if let allDayItem {
        planner.showDetail(allDayItem.id)
        try check("Clicking an all-day block opens its detail card", planner.card?.detail.title == "Congreso")
        planner.closeDetail()
    }
}
