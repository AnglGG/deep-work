import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
@testable import TasksUI
@testable import CaptureUI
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
    planner.onCreateBlock(fixture.at(15), fixture.at(16), "Repasar danza", false)
    try check("Inline title creates a Google block in the destination calendar", find("Repasar danza").map {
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
    draft.notes = "Capítulo 3"; draft.addMeet = true
    draft.recurrence = ["RRULE:FREQ=WEEKLY;BYDAY=MO"]
    editor!.onSave(draft)
    let saved = find("Leer artículo")
    try check("Saving a new block writes description, Meet and rule, with no guests, place or colour", saved.map {
        $0.colorID.isEmpty && $0.location.isEmpty && $0.attendees.isEmpty && $0.notes == "Capítulo 3" && $0.addMeet
            && $0.recurrence == ["RRULE:FREQ=WEEKLY;BYDAY=MO"]
    } ?? false)
    try check("Saving closes the editor", organizer.screen.blockEditor == nil)

    // Editores relajados: the reminder goes to Google; a new block can be saved in Todoist as a task on its day and time.
    planner.onCreateBlock(fixture.at(18), fixture.at(19, 30), "Examen Danza", true)
    try check("A new block offers Google and the connected task origin", organizer.screen.blockEditor?.destinations == ["google", "todoist"])
    var placed = organizer.screen.blockEditor!.draft
    placed.reminderMinutes = 1440
    organizer.screen.blockEditor!.onSave(placed)
    try check("Saving writes the reminder to Google", find("Examen Danza")?.reminderMinutes == 1440)
    planner.onCreateBlock(fixture.at(20), fixture.at(21), "Repasar apuntes", true)
    var asTask = organizer.screen.blockEditor!.draft
    asTask.destination = "todoist"
    organizer.screen.blockEditor!.onSave(asTask)
    try check("Saved in Todoist, the block becomes a task on its day at its time, with its length; nothing is written to Google",
              spin { fixture.source.items.values.contains { $0.title == "Repasar apuntes" && $0.estimateMinutes == 60 && $0.due == TaskDue(date: OrganizerFixture.day(fixture.today), time: "20:00") } }
              && find("Repasar apuntes") == nil && organizer.screen.blockEditor == nil)

    // BloquePopover: what the card reads.
    let own = find("Repasar danza")!
    organizer.render()
    try check("The card of an own block is editable, worded in Spanish, with its calendar", organizer.blockDetail(own.eventID).map {
        $0.editable && $0.when.contains("15:00 – 16:00") && $0.calendar == "Google · Trabajo" && $0.repeats == nil
    } ?? false)
    var foreign = fixture.event("Comité", fixture.at(12), fixture.at(13), account: "Tienda", guests: true, foreign: true)
    foreign.attendees = [CalendarAttendee(email: "marta@example.com", name: "Marta Gris", status: "accepted", organizer: true),
                         CalendarAttendee(email: "leo@example.com", name: "Leo", status: "needsAction")]
    foreign.meetURL = "https://meet.google.com/abc-defg-hij"
    service.events.append(foreign); organizer.render()
    let card = organizer.blockDetail(foreign.eventID)
    try check("Someone else's event is read-only with Meet and answers", card.map {
        !$0.editable && $0.meetURL == foreign.meetURL && $0.guestsTitle == "2 invitados" && $0.guestsSummary == "1 sí · 1 pendiente"
            && $0.guests.first?.role == "· organizador" && $0.guests.first?.mark == "✓" && $0.guests.last?.mark == "?"
    } ?? false)
    try check("The planner keeps someone else's event read-only and marks Meet", planner.state.items.contains {
        $0.id == foreign.eventID && !$0.editable && $0.account == "Tienda · Meet"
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
    try check("⌘E opens the editor on the block", edit.id == own.eventID && edit.title == "Repasar danza")
    edit.title = "Repasar danza (tema 4)"
    organizer.screen.blockEditor!.onSave(edit)
    try check("Saving an edit updates the same Google event", service.events.contains { $0.eventID == own.eventID && $0.title == "Repasar danza (tema 4)" })

    // Creating and editing a multi-task block with custom duration keeps all tasks in the block and in the list.
    let taskA = fixture.taskID("t1"), taskB = fixture.taskID("t2")
    planner.onCreateBlock(fixture.at(16), fixture.at(17), "Sesión combinada", true)
    let multiEditor = organizer.screen.blockEditor!
    multiEditor.durationPills[3].performClick(nil) // 2 h
    if let first = multiEditor.taskChoices.first(where: { $0.id == taskA }), let second = multiEditor.taskChoices.first(where: { $0.id == taskB }) {
        multiEditor.toggleTask(first); multiEditor.toggleTask(second)
    }
    multiEditor.save.performClick(nil)
    let combo = find("Sesión combinada")
    organizer.render()
    let listedIDs = organizer.screen.column.listing.sections.flatMap(\.items).map(\.id)
    try check("Multi-task block saves custom 2 h duration, both tasks in blockTasks, and keeps both tasks visible in the list",
        combo.map { CalendarDates.parse($0.start) == fixture.at(16) && CalendarDates.parse($0.end) == fixture.at(18) } == true
            && combo.flatMap { organizer.state.blockTasks[$0.eventID]?.map(\.taskID) } == [taskA, taskB]
            && combo.flatMap { organizer.blockDetail($0.eventID)?.blockTasks.map(\.id) } == [taskA, taskB]
            && listedIDs.contains(taskA) && listedIDs.contains(taskB))

    // Guests, place and colour put from Google: nothing here edits them and every write carries them as they were.
    var dressed = fixture.event("Comida con Ana", fixture.at(13), fixture.at(14))
    dressed.location = "Calle Mayor 3, Avalon"; dressed.colorID = "6"; dressed.hasOtherAttendees = true
    dressed.attendees = [CalendarAttendee(email: "leo@example.com", name: "Leo", status: "tentative"),
                         CalendarAttendee(email: "yo@example.com", name: "Yo", status: "accepted", organizer: true, isSelf: true), CalendarAttendee(email: "ana@example.com", name: "Ana", status: "accepted")]
    service.events.append(dressed); organizer.render()
    func kept(_ title: String, _ start: Date) -> Bool {
        find(title).map { CalendarDates.parse($0.start) == start && $0.location == dressed.location && $0.colorID == "6" && $0.attendees == dressed.attendees } ?? false
    }
    try check("The card of a block tells its place and who goes", organizer.blockDetail(dressed.eventID).map { $0.place == dressed.location && $0.guests.count == 3 } ?? false)
    // Leo and Ana hear of the name and the hour: each step asks first.
    func agree() -> Bool { let asks = planner.scopeDialog?.alert.informativeText == "Se avisará a 2 invitados."; planner.scopeDialog?.answer(.alertFirstButtonReturn); return asks }
    planner.onEdit(dressed.eventID)
    var renamed = organizer.screen.blockEditor!.draft
    renamed.title = "Comida con Ana y Leo"; renamed.start = fixture.at(13, 15)
    organizer.screen.blockEditor!.onSave(renamed)
    try check("Editing a block keeps its guests with their answers, its place and its colour", agree() && kept("Comida con Ana y Leo", fixture.at(13, 15)))
    shell.undoNotice()
    try check("…and so does undoing the edit", agree() && kept("Comida con Ana", fixture.at(13)))
    planner.onChangeBlock(dressed.eventID, fixture.at(13, 30), fixture.at(14, 30))
    try check("…and moving it", agree() && kept("Comida con Ana", fixture.at(13, 30)))
    try check("The planner draws the block in its Google colour", planner.state.items.first { $0.id == dressed.eventID }?.color == Theme.googleColor("6"))

    // Duplicate, copy/paste.
    let count = service.events.count
    planner.onDuplicate(own.eventID)
    let copy = service.events.last!
    try check("⌘D duplicates right after the original with its length", service.events.count == count + 1 && copy.eventID != own.eventID
        && CalendarDates.parse(copy.start) == fixture.at(16) && CalendarDates.parse(copy.end) == fixture.at(17) && copy.title == "Repasar danza (tema 4)")
    let withGuests = find("Comida con Ana")!
    planner.onCopy(withGuests.eventID)
    try check("⌘C keeps the block for ⌘V", planner.canPaste())
    planner.onPaste(fixture.at(20))
    let pasted = service.events.last!
    try check("⌘V pastes at the pointer with its length, place and colour, without inviting anybody again", pasted.eventID != withGuests.eventID
        && CalendarDates.parse(pasted.start) == fixture.at(20) && CalendarDates.parse(pasted.end) == fixture.at(21)
        && pasted.attendees.isEmpty && !pasted.addMeet && pasted.recurrence.isEmpty && pasted.colorID == "6" && pasted.location == dressed.location)

    planner.onColor(own.eventID, "11")
    try check("Choosing a colour in the block's menu writes the Google colour id", service.events.first { $0.eventID == own.eventID }?.colorID == "11")

    // Delete with «Deshacer».
    // The colour's toast left as the block was deleted; its own is laid out on the next pass, as in the window.
    planner.onDelete(copy.eventID); shell.view.layoutSubtreeIfNeeded()
    try check("⌫ deletes without asking and shows the «Deshacer» toast", !service.events.contains { $0.eventID == copy.eventID }
        && shell.view.notice.stringValue == "«Repasar danza (tema 4)» eliminado" && !shell.view.toast.isHidden)
    shell.view.undoButton.performClick(nil)
    try check("«Deshacer» brings the block back", service.events.contains { $0.title == "Repasar danza (tema 4)" && CalendarDates.parse($0.start) == fixture.at(16) })
    let back = service.events.first { $0.title == "Repasar danza (tema 4)" && CalendarDates.parse($0.start) == fixture.at(16) }!
    planner.onDelete(back.eventID)
    shell.undoNotice(); shell.view.layoutSubtreeIfNeeded()
    try check("⌘Z also undoes the delete and takes its «eliminado» toast away", service.events.contains { $0.title == "Repasar danza (tema 4)" && CalendarDates.parse($0.start) == fixture.at(16) }
        && shell.view.toast.isHidden)

    // Repeating: the scope dialog first.
    var weekly = fixture.event("Reunión Tienda", fixture.at(10), fixture.at(11))
    weekly.recurrent = true; weekly.recurrence = ["RRULE:FREQ=WEEKLY;BYDAY=MO"]
    service.events.append(weekly); organizer.render()
    planner.onChangeBlock(weekly.eventID, fixture.at(10, 30), fixture.at(11, 30))
    try check("Moving a repeating event asks «Mover» with three choices first", planner.scopeDialog?.heading == "Mover «Reunión Tienda»"
        && service.series.isEmpty && CalendarDates.parse(find("Reunión Tienda")!.start) == fixture.at(10))
    planner.scopeDialog?.onCancel()
    // With a change of the series still on its way, what would be refused is said in the question itself, not after it.
    service.holding = [.following, .all]
    planner.onChangeBlock(weekly.eventID, fixture.at(10, 30), fixture.at(11, 30))
    try check("A series on its way to Google offers only this day, and says why", planner.scopeDialog?.alert.buttons.map(\.isEnabled) == [true, false, false, true]
        && planner.scopeDialog?.alert.informativeText.contains("aún no ha llegado a Google") == true)
    planner.scopeDialog?.onCancel(); service.holding = []
    try check("Cancelar leaves the series as it was", planner.scopeDialog == nil && CalendarDates.parse(find("Reunión Tienda")!.start) == fixture.at(10))
    planner.onChangeBlock(weekly.eventID, fixture.at(10, 30), fixture.at(11, 30))
    planner.scopeDialog?.onChoose(.following)
    try check("«Este y los siguientes» writes the series from this one", service.series.last.map { $0.eventID == weekly.eventID && $0.scope == .following && !$0.deleted } ?? false
        && CalendarDates.parse(find("Reunión Tienda")!.start) == fixture.at(10, 30))
    planner.onDelete(weekly.eventID)
    try check("Deleting a repeating event asks «Eliminar»", planner.scopeDialog?.heading == "Eliminar «Reunión Tienda»")
    planner.scopeDialog?.onChoose(.all)
    try check("«Todos» deletes the whole series", service.series.last.map { $0.scope == .all && $0.deleted } ?? false && find("Reunión Tienda") == nil)

    // Keys: the shell hands them to the editor first, then to the planner.
    planner.onEdit(own.eventID)
    let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
    try check("esc in the shell closes the open editor", shell.view.keyFirst(esc) && organizer.screen.blockEditor == nil)

    // Global ⌘N opens multi-task composition on the first real free slot without opening the modal editor.
    let cmdN = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
        windowNumber: organizer.screen.window?.windowNumber ?? 0, context: nil,
        characters: "n", charactersIgnoringModifiers: "n", isARepeat: false, keyCode: 45)!
    try check("⌘N opens multi-task composition on a free slot without opening the modal editor",
        shell.view.keyFirst(cmdN) && organizer.composing != nil && planner.composing != nil && organizer.screen.blockEditor == nil)
    organizer.setComposeTitle("Desde ⌘N")
    organizer.commitComposing()
    try check("Confirming the ⌘N composition creates the block immediately", find("Desde ⌘N") != nil)

    // Automatic block name matches shared BlockName rule (single task, shared project, or fallback).
    try check("BlockName matches single task, shared project and mixed fallback",
        BlockName.automatic([("Práctica 4", "Universidad")]) == "Práctica 4"
        && BlockName.automatic([("Práctica 4", "Universidad"), ("Test", "Universidad")]) == "Universidad"
        && BlockName.automatic([("Práctica 4", "Universidad"), ("Llamar", "Personal")]) == "Bloque de trabajo"
        && BlockName.automatic([]) == "Bloque de trabajo")

    // ⌘K «bloque ...» creates a Google Calendar block directly.
    organizer.capture.text = "Demo rápida 18:00-18:45"
    organizer.capture.confirm()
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
