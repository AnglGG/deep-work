import Foundation

public struct CalendarEditConflict: Sendable {
    public let message: String, expected: CalendarEvent, fields: CalendarEvent?
    public let deleting: Bool
}
extension Result {
    var failure: Failure? { if case .failure(let error) = self { error } else { nil } }
}
struct CalendarUndo {
    let before: CalendarEvent?, after: CalendarEvent?
    /// A deleted event to create again (a deleted occurrence comes back as a single event).
    var restore: CalendarEvent? = nil
}
/// How to take back one change of the calendar, kept by whoever offers its «Deshacer»: the controller only remembers the last.
public struct CalendarUndoTicket {
    let receipt: CalendarUndo?
    /// False when that change has no way back (a series).
    public var isUseful: Bool { receipt != nil }
}
extension CalendarController {
    /// Of the change just made.
    public var undoTicket: CalendarUndoTicket { CalendarUndoTicket(receipt: undoReceipt) }
    /// Takes back that change and no other. It throws, and nothing is written, if the event is no longer as that change left it.
    /// `refused`: the service said no later.
    public func undo(_ ticket: CalendarUndoTicket, refused: @escaping (Error) -> Void = { _ in }) throws {
        var receipt = ticket.receipt
        if let before = receipt?.before { receipt?.before = renewed(before) }
        if let after = receipt?.after { receipt?.after = renewed(after) }
        if let after = receipt?.after, let seen = schedule.events.first(where: { $0.eventID == after.eventID }),
           seen.title != after.title || CalendarDates.parse(seen.start) != CalendarDates.parse(after.start) || CalendarDates.parse(seen.end) != CalendarDates.parse(after.end) {
            throw CalendarFailure.conflict("El bloque ha cambiado después.")
        }
        let last = undoReceipt
        undoReceipt = receipt; undoRefused = refused
        do { try undo() } catch { undoReceipt = last; undoRefused = nil; throw error }
    }
    /// The id an event reads with now, after being deleted and taken back.
    public func currentID(_ id: String) -> String {
        var id = id
        while let next = restoredAs[id] { id = next }
        return id
    }
    private func renewed(_ event: CalendarEvent) -> CalendarEvent {
        let id = currentID(event.eventID)
        guard id != event.eventID, let shown = schedule.events.first(where: { $0.eventID == id }) else { return event }
        var fields = shown
        fields.title = event.title; fields.start = event.start; fields.end = event.end; fields.allDay = event.allDay
        fields.notes = event.notes; fields.url = event.url; fields.location = event.location; fields.colorID = event.colorID
        return fields
    }
    /// `url` links the block to its task (Google keeps it in `extendedProperties.private`).
    @discardableResult public func create(title: String, start: String, end: String, kind: String = "deep", url: String = "") throws -> CalendarEvent {
        var event = CalendarEvent(calendarID: settings.destination, title: title, start: start, end: end)
        event.url = url
        try validateFields(event)
        guard settings.enabled, permission == .fullAccess else { throw CalendarFailure.permission }
        guard ["deep", "shallow", "personal"].contains(kind) else { throw CalendarFailure.invalid("Tipo de bloque no válido.") }
        let saved = try service.save(event, replacing: nil)
        do { try storeKind(kind, event: saved) } catch { try service.delete(saved); throw error }
        undoReceipt = CalendarUndo(before: nil, after: saved); refreshSchedule(); return saved
    }
    /// The organizer's create (BloqueEditor, BloqueGestos 3): every field of `fields`, in its calendar or the destination.
    @discardableResult public func create(_ fields: CalendarEvent, kind: String = "deep") throws -> CalendarEvent {
        var event = fields
        if event.calendarID.isEmpty { event.calendarID = settings.destination }
        event.eventID = ""
        try validateFields(event)
        guard settings.enabled, permission == .fullAccess else { throw CalendarFailure.permission }
        guard ["deep", "shallow", "personal"].contains(kind) else { throw CalendarFailure.invalid("Tipo de bloque no válido.") }
        let saved = try service.save(event, replacing: nil)
        do { try storeKind(kind, event: saved) } catch { try service.delete(saved); throw error }
        undoReceipt = CalendarUndo(before: nil, after: saved); refreshSchedule(); return saved
    }
    /// `create(_:kind:)` without waiting for Google (a new block): on return the block reads with its final id, its kind
    /// and its undo; `done` runs on the main thread with Google's answer (a refusal takes the block away). Nil: the
    /// service only creates synchronously, so the caller uses `create`.
    public func createInBackground(_ fields: CalendarEvent, kind: String = "deep", done: @escaping (Error?) -> Void) throws -> CalendarEvent? {
        var event = fields
        if event.calendarID.isEmpty { event.calendarID = settings.destination }
        event.eventID = ""
        try validateFields(event)
        guard settings.enabled, permission == .fullAccess || (service.signsIn && !event.calendarID.isEmpty) else { throw CalendarFailure.permission }
        guard ["deep", "shallow", "personal"].contains(kind) else { throw CalendarFailure.invalid("Tipo de bloque no válido.") }
        var shownID = ""
        guard let shown = try service.createInBackground(event, completion: { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let saved):
                // The undo deletes the version Google keeps now, not the one shown while it answered.
                if undoReceipt?.after?.eventID == saved.eventID, undoReceipt?.before == nil { undoReceipt = CalendarUndo(before: nil, after: saved) }
                refreshSchedule(); done(nil)
            case .failure(let error):
                if undoReceipt?.after?.eventID == shownID { undoReceipt = nil }
                refreshSchedule(); done(error)
            }
        }) else { return nil }
        shownID = shown.eventID
        undoReceipt = CalendarUndo(before: nil, after: shown); refreshSchedule()
        try storeKind(kind, event: shown)
        return shown
    }
    /// `remove` of one occurrence or block without waiting for Google: on return it no longer reads and «Deshacer» is ready;
    /// `done` brings Google's answer (a refusal puts it back). False: the service deletes only synchronously, use `remove`.
    public func removeInBackground(_ expected: CalendarEvent, done: @escaping (Error?) -> Void) throws -> Bool {
        try validateOwned(expected)
        guard !expected.recurrent || service.editsOccurrences else { throw CalendarFailure.invalid("Los eventos recurrentes se eliminan en Calendario de macOS.") }
        guard try service.deleteInBackground(expected, completion: { [weak self] error in
            guard let self else { return }
            if error != nil, undoReceipt?.restore?.eventID == expected.eventID { undoReceipt = nil }
            refreshSchedule(); done(error)
        }) else { return false }
        var restore = expected; restore.recurrence = []; restore.addMeet = !expected.meetURL.isEmpty; restore.meetURL = ""
        undoReceipt = CalendarUndo(before: nil, after: nil, restore: restore); conflict = nil; refreshSchedule()
        return true
    }
    /// The organizer's edit: own events, with guests or not. One occurrence keeps its undo; a series change has none.
    @discardableResult public func update(_ expected: CalendarEvent, to fields: CalendarEvent, scope: CalendarScope = .this) throws -> CalendarEvent {
        try validateOwned(expected); try validateFields(fields)
        if fields.start != expected.start || fields.end != expected.end { try updatePlan(expected) }
        do {
            if scope != .this, expected.recurrent {
                let saved = try service.saveSeries(fields, occurrence: expected, scope: scope)
                undoReceipt = nil; conflict = nil; refreshSchedule(); return saved
            }
            guard !expected.recurrent || service.editsOccurrences else { throw CalendarFailure.invalid("Los cambios de serie se hacen en Calendario de macOS.") }
            let saved = try service.save(fields, replacing: expected)
            // An event that became a series has no undo, like any series change.
            undoReceipt = saved.recurrent && !expected.recurrent ? nil : CalendarUndo(before: expected, after: saved)
            conflict = nil; refreshSchedule(); return saved
        } catch let error as CalendarFailure {
            if case .conflict = error { conflict = CalendarEditConflict(message: error.localizedDescription, expected: expected, fields: fields, deleting: false) }
            throw error
        }
    }
    /// `update` of one occurrence without waiting for the store (a dragged block): on return the event reads with
    /// its new fields and undo is already live (even while Google answers); `done` runs on the main thread when the
    /// store answers, updating undo to Google's confirmed version or reporting the error (with the old fields back).
    /// False: the store writes only synchronously, so the caller uses `update`.
    public func updateInBackground(_ expected: CalendarEvent, to fields: CalendarEvent,
                                   done: @escaping (Error?) -> Void) throws -> Bool {
        try validateOwned(expected); try validateFields(fields)
        guard service.savesInBackground, !expected.recurrent || service.editsOccurrences else { return false }
        if fields.start != expected.start || fields.end != expected.end { try updatePlan(expected) }
        let startsSeries = !expected.recurrent && !fields.recurrence.isEmpty
        var optimistic = fields
        optimistic.eventID = expected.eventID; optimistic.seriesID = expected.seriesID; optimistic.originalStart = expected.originalStart
        service.saveInBackground(fields, replacing: expected) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let saved):
                if !startsSeries && !(saved.recurrent && !expected.recurrent) {
                    undoReceipt = CalendarUndo(before: expected, after: saved)
                } else { undoReceipt = nil }
                conflict = nil; refreshSchedule(); done(nil)
            case .failure(let error):
                if undoReceipt?.after?.eventID == expected.eventID { undoReceipt = nil }
                if case CalendarFailure.conflict = error {
                    conflict = CalendarEditConflict(message: error.localizedDescription, expected: expected, fields: fields, deleting: false)
                }
                refreshSchedule(); done(error)
            }
        }
        undoReceipt = startsSeries ? nil : CalendarUndo(before: expected, after: optimistic)
        refreshSchedule()
        return true
    }
    /// Series update (`.following` or `.all`) without waiting for Google: never blocks the main thread.
    public func updateSeriesInBackground(_ expected: CalendarEvent, to fields: CalendarEvent, scope: CalendarScope,
                                         done: @escaping (Error?) -> Void) throws -> Bool {
        try validateOwned(expected); try validateFields(fields)
        guard service.savesInBackground else { return false }
        if scope == .this || !expected.recurrent {
            return try updateInBackground(expected, to: fields, done: done)
        }
        if fields.start != expected.start || fields.end != expected.end { try updatePlan(expected) }
        guard try service.saveSeriesInBackground(fields, occurrence: expected, scope: scope, completion: { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                undoReceipt = nil; conflict = nil; refreshSchedule(); done(nil)
            case .failure(let error):
                if case CalendarFailure.conflict = error {
                    conflict = CalendarEditConflict(message: error.localizedDescription, expected: expected, fields: fields, deleting: false)
                }
                refreshSchedule(); done(error)
            }
        }) else { return false }
        undoReceipt = nil; refreshSchedule()
        return true
    }
    /// Series delete (`.following` or `.all`) without waiting for Google: never blocks the main thread.
    public func removeSeriesInBackground(_ expected: CalendarEvent, scope: CalendarScope,
                                         done: @escaping (Error?) -> Void) throws -> Bool {
        try validateOwned(expected)
        guard service.savesInBackground else { return false }
        if scope == .this || !expected.recurrent {
            return try removeInBackground(expected, done: done)
        }
        guard try service.deleteSeriesInBackground(expected, scope: scope, completion: { [weak self] error in
            guard let self else { return }
            refreshSchedule(); done(error)
        }) else { return false }
        undoReceipt = nil; conflict = nil; refreshSchedule()
        return true
    }
    /// The organizer's delete («Deshacer» recreates one occurrence or block; a series has no undo).
    public func remove(_ expected: CalendarEvent, scope: CalendarScope = .this) throws {
        try validateOwned(expected)
        if scope != .this, expected.recurrent {
            try service.deleteSeries(expected, scope: scope); undoReceipt = nil; conflict = nil; refreshSchedule(); return
        }
        guard !expected.recurrent || service.editsOccurrences else { throw CalendarFailure.invalid("Los eventos recurrentes se eliminan en Calendario de macOS.") }
        try service.delete(expected)
        var restore = expected; restore.recurrence = []; restore.addMeet = !expected.meetURL.isEmpty; restore.meetURL = ""
        undoReceipt = CalendarUndo(before: nil, after: nil, restore: restore); conflict = nil; refreshSchedule()
    }
    func validateOwned(_ event: CalendarEvent) throws {
        guard settings.enabled, permission == .fullAccess else { throw CalendarFailure.permission }
        guard event.ownedEditable, !event.isSegment else { throw CalendarFailure.invalid("Solo lectura: evento ajeno o tramo de sesión.") }
    }
    public func undo() throws {
        guard let receipt = undoReceipt else { throw CalendarFailure.invalid("No hay una edición que deshacer.") }
        restoredEventID = nil
        if service.savesInBackground { try applyUndoInBackground(receipt) }
        else { try applyUndo(receipt) }
        if let old = receipt.restore?.eventID, let new = restoredEventID, old != new { restoredAs[old] = new }
        undoReceipt = nil; refreshSchedule()
    }
    /// «Deshacer» without waiting for Google: the block reads as before at once, queued behind the write it undoes; a
    /// refusal comes back through `onFailure` with the block as Google keeps it.
    func applyUndoInBackground(_ receipt: CalendarUndo) throws {
        let refused = undoRefused; undoRefused = nil
        let answered: (Error?) -> Void = { [weak self] error in
            guard let self else { return }
            refreshSchedule()
            if let error { syncError = error.localizedDescription; onFailure(error); refused?(error) }
            onChange(.storeChanged)
        }
        let current = { (event: CalendarEvent) in self.schedule.events.first { $0.eventID == event.eventID } ?? event }
        if let restore = receipt.restore {
            var fields = restore; fields.eventID = ""; fields.seriesID = ""; fields.originalStart = ""; fields.recurrent = false
            if let shown = try service.createInBackground(fields, completion: { answered($0.failure) }) { restoredEventID = shown.eventID }
            else { restoredEventID = try service.save(fields, replacing: nil).eventID }
        } else if let before = receipt.before, let after = receipt.after {
            service.saveInBackground(before, replacing: current(after)) { answered($0.failure) }
        } else if let after = receipt.after {
            if try !service.deleteInBackground(current(after), completion: answered) { try service.delete(current(after)) }
        }
    }
    func applyUndo(_ receipt: CalendarUndo) throws {
        if let restore = receipt.restore {
            var fields = restore; fields.eventID = ""; fields.seriesID = ""; fields.originalStart = ""; fields.recurrent = false
            restoredEventID = try service.save(fields, replacing: nil).eventID
        } else if let before = receipt.before {
            _ = try service.save(before, replacing: receipt.after)
        } else if let after = receipt.after { try service.delete(after) }
    }
    func validateFields(_ event: CalendarEvent) throws {
        guard !event.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, event.title.count <= 180,
              let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > start,
              end.timeIntervalSince(start) <= 7 * 86400 else { throw CalendarFailure.invalid("Escribe un título de hasta 180 caracteres y un intervalo válido de hasta siete días.") }
    }
}
