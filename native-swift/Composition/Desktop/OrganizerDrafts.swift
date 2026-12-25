import CalendarDomain
import Foundation
import PlannerUI

/// What he is writing in the block's editor, as it goes to disk (`Organizer/editor.json`) while it is open: the app may be closed, or die, before he saves.
struct EditorDraft: Codable, Equatable {
    struct Task: Codable, Equatable { var id: String, title: String, subtitle: String }
    var id: String, title: String, start: Date, end: Date, allDay: Bool, recurrence: [String], calendarID: String, meetURL: String, addMeet: Bool
    var task: Task?, tasks: [Task]?, notes: String, deep: Bool, reminderMinutes: Int?, destination: String
    /// The event as it was when he began to change it; of a new one Google refused, what it carried and the editor does not show (`unmade`).
    var seen: CalendarEvent?

    init(_ draft: PlannerBlockDraft, of seen: CalendarEvent?) {
        id = draft.id; title = draft.title; start = draft.start; end = draft.end; allDay = draft.allDay; recurrence = draft.recurrence
        calendarID = draft.calendarID; meetURL = draft.meetURL; addMeet = draft.addMeet; notes = draft.notes; deep = draft.deep
        let list = draft.tasks.isEmpty ? (draft.task.map { [$0] } ?? []) : draft.tasks
        task = list.first.map { Task(id: $0.id, title: $0.title, subtitle: $0.subtitle) }
        tasks = list.isEmpty ? nil : list.map { Task(id: $0.id, title: $0.title, subtitle: $0.subtitle) }
        reminderMinutes = draft.reminderMinutes; destination = draft.destination; self.seen = seen
    }
}

/// The editor's file: whether it has been looked at since the app opened, how the editor was on opening, and that its failure has been said.
struct EditorFile { var looked = false, opened: EditorDraft?, failed = false }

extension DesktopOrganizer {
    private var editorURL: URL { services.directory.appendingPathComponent("editor.json") }

    /// Each change of the open editor. As it was opened there is nothing of his to keep.
    func keepDraft(_ draft: PlannerBlockDraft, of seen: CalendarEvent?) {
        let kept = EditorDraft(draft, of: seen)
        guard kept != editorFile.opened else { forgetDraft(); return }
        do {
            try FileManager.default.createDirectory(at: services.directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(kept).write(to: editorURL, options: .atomic); editorFile.failed = false
        } catch {
            guard !editorFile.failed else { return }
            editorFile.failed = true; shell?.notify("Lo que escribes aquí no se está guardando en el disco: \(error.localizedDescription) Guarda el bloque antes de cerrar la app.")
        }
    }
    /// Saved, or left by him.
    func forgetDraft() { try? FileManager.default.removeItem(at: editorURL) }

    /// The app was closed with the editor open: it opens again with what he had written, once he is here. `opening`: he is opening another block,
    /// that would write over it.
    func takeUpDraft(opening: Bool = false) {
        guard !editorFile.looked, let shell, opening || shell.windowVisible && shell.applicationActive, screen.blockEditor == nil else { return }
        editorFile.looked = true
        guard let data = try? Data(contentsOf: editorURL) else { return }
        guard let kept = try? JSONDecoder().decode(EditorDraft.self, from: data) else {
            try? FileManager.default.moveItem(at: editorURL, to: services.directory.appendingPathComponent("editor-ilegible-\(Int(Date().timeIntervalSince1970)).json")); return
        }
        // Saved in the very instant the app died: it is there already.
        if kept.id.isEmpty, kept.destination == "google", made(kept.title, kept.notes, start: kept.start, end: kept.end) { forgetDraft(); return }
        let taskList = (kept.tasks ?? (kept.task.map { [$0] } ?? [])).map {
            linkedTask($0.id) ?? PlannerBlockDetail.Task(id: $0.id, title: $0.title, subtitle: $0.subtitle, logo: nil)
        }
        openEditor(PlannerBlockDraft(id: kept.id, title: kept.title, start: kept.start, end: kept.end, allDay: kept.allDay, recurrence: kept.recurrence, calendarID: kept.calendarID,
            calendars: calendarChoices, meetURL: kept.meetURL, addMeet: kept.addMeet, task: taskList.first, tasks: taskList, notes: kept.notes, deep: kept.deep, reminderMinutes: kept.reminderMinutes,
            destination: kept.destination), of: kept.seen, written: true)
        shell.notify("La app se cerró sin guardar este bloque: aquí está lo que habías escrito.", expiresAfter: 10)
    }

    // MARK: Refused

    /// What he wrote and Google did not take, for the editor: hours alone are not writing (`retry`), unless they were changed in it.
    func rewritten(_ refusal: CalendarRefusal) -> PlannerBlockDraft? {
        guard !refusal.event.isSegment, var draft = draft(refusal.event) else { return nil }
        let event = refusal.event
        switch refusal.change {
        case .remove: return nil
        case .create:
            guard refusal.copies.isEmpty else { return nil }
            draft.id = ""
        case .change:
            guard let before = refusal.before else { return nil }
            let words = event.title != before.title || event.notes != before.notes || event.recurrence != before.recurrence || event.reminderMinutes != before.reminderMinutes
                || event.calendarID != before.calendarID || event.addMeet != before.addMeet || event.meetURL != before.meetURL || event.url != before.url || event.allDay != before.allDay
            guard words || written.contains(refusal.id) else { return nil }
        }
        return draft
    }
    /// A new one Google did not make, to make it again over it: its guests, place and colour go with it, and nothing of the event that never was.
    private func unmade(_ event: CalendarEvent) -> CalendarEvent {
        var base = event
        base.eventID = ""; base.externalID = ""; base.seriesID = ""; base.originalStart = ""; base.recurrent = false; base.hasRoom = false; base.hasOtherAttendees = false
        return base
    }
    /// Google has just said no to what was saved from the editor, or to a new block: it is told as any refusal, and what he wrote waits on disk until he takes it.
    func givenBack(_ id: String) -> Bool {
        guard let refusal = runtime.calendar.refusals.first(where: { $0.event.eventID == id && $0.live && $0.steps == [""] && !written.contains($0.id) }) else {
            // Two changes that went as one get one answer each, and it is the same no.
            return runtime.calendar.refusals.contains { $0.event.eventID == id && written.contains($0.id) }
        }
        written.insert(refusal.id)
        if rewritten(refusal) != nil { return true }
        written.remove(refusal.id); return false
    }
    /// One of his with that name and those notes at those hours. `settled`: not one still on its way. `asked`: with its guests, place and colour too.
    private func made(_ title: String, _ notes: String, start: Date, end: Date, settled: Bool = false, as asked: CalendarEvent? = nil) -> Bool {
        func whole(_ event: CalendarEvent) -> Bool { asked.map { event.location == $0.location && event.colorID == $0.colorID && !$0.newcomers(since: event) } ?? true }
        return read(visibleRange(mode: .day, anchor: start)).events.contains { whole($0) && $0.title == title && (notes.isEmpty || $0.notes == notes) && CalendarDates.parse($0.start) == start && CalendarDates.parse($0.end) == end && $0.ownedEditable && !(settled && runtime.calendar.waits($0.eventID)) }
    }
    /// All that was asked for is in Google by now, done again by hand: there is nothing to tell.
    func done(_ refusal: CalendarRefusal) -> Bool {
        let event = refusal.event
        guard rewritten(refusal) != nil else { return false }
        if refusal.change == .create {
            guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return false }
            return made(event.title, event.notes, start: start, end: end, settled: true, as: unmade(event))
        }
        guard let before = refusal.before, let now = known(event.eventID), !runtime.calendar.waits(event.eventID) else { return false }
        func there<T: Equatable>(_ field: KeyPath<CalendarEvent, T>) -> Bool { event[keyPath: field] == before[keyPath: field] || now[keyPath: field] == event[keyPath: field] }
        func hour(_ field: KeyPath<CalendarEvent, String>) -> Bool { let asked = CalendarDates.parse(event[keyPath: field]); return asked == CalendarDates.parse(before[keyPath: field]) || asked == CalendarDates.parse(now[keyPath: field]) }
        return there(\.title) && there(\.notes) && there(\.recurrence) && there(\.reminderMinutes) && there(\.calendarID) && there(\.meetURL) && there(\.url) && there(\.allDay)
            && (event.addMeet == before.addMeet || now.addMeet || !now.meetURL.isEmpty) && hour(\.start) && hour(\.end)
    }
    /// «Volver a lo que escribí»: from here on it is the editor's.
    func takeBack(_ refusal: CalendarRefusal) {
        guard screen.blockEditor == nil, let draft = rewritten(refusal) else { return }
        openEditor(draft, of: refusal.change == .create ? unmade(refusal.event) : refusal.before, written: true)
        runtime.calendar.keepRefusal(refusal.id, for: [])
    }
}
