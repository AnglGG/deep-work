import Foundation

public struct CalendarEditConflict: Sendable {
    public let message: String, expected: CalendarEvent, fields: CalendarEvent?
    public let deleting: Bool
}
struct CalendarUndo {
    let before: CalendarEvent?, after: CalendarEvent?
    var segment = false
    /// A deleted event to create again (a deleted occurrence comes back as a single event).
    var restore: CalendarEvent? = nil
}
extension CalendarController {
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
    @discardableResult public func edit(_ expected: CalendarEvent, title: String, start: String, end: String,
                                       scope: String = "thisEvent") throws -> CalendarEvent {
        try validateScope(scope); try validateEditable(expected)
        var fields = expected; fields.title = title; fields.start = start; fields.end = end
        try validateFields(fields)
        if start != expected.start || end != expected.end { try updatePlan(expected) }
        do {
            let saved = try service.save(fields, replacing: expected)
            undoReceipt = CalendarUndo(before: expected, after: saved); conflict = nil; refreshSchedule(); return saved
        } catch let error as CalendarFailure {
            if case .conflict = error { conflict = CalendarEditConflict(message: error.localizedDescription, expected: expected, fields: fields, deleting: false) }
            throw error
        }
    }
    public func delete(_ expected: CalendarEvent, scope: String = "thisEvent") throws {
        try validateScope(scope); try validateEditable(expected)
        guard !expected.recurrent else { throw CalendarFailure.invalid("Los eventos recurrentes se eliminan en Calendario de macOS.") }
        do {
            try service.delete(expected); undoReceipt = CalendarUndo(before: expected, after: nil)
            conflict = nil; refreshSchedule()
        } catch let error as CalendarFailure {
            if case .conflict = error { conflict = CalendarEditConflict(message: error.localizedDescription, expected: expected, fields: nil, deleting: true) }
            throw error
        }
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
    /// its new fields; `done` runs on the main thread when the store answers, with the undo ready or the error
    /// (the old fields are back). False: the store writes only synchronously, so the caller uses `update`.
    public func updateInBackground(_ expected: CalendarEvent, to fields: CalendarEvent,
                                   done: @escaping (Error?) -> Void) throws -> Bool {
        try validateOwned(expected); try validateFields(fields)
        guard service.savesInBackground, !expected.recurrent || service.editsOccurrences else { return false }
        if fields.start != expected.start || fields.end != expected.end { try updatePlan(expected) }
        service.saveInBackground(fields, replacing: expected) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let saved):
                undoReceipt = CalendarUndo(before: expected, after: saved); conflict = nil; refreshSchedule(); done(nil)
            case .failure(let error):
                if case CalendarFailure.conflict = error {
                    conflict = CalendarEditConflict(message: error.localizedDescription, expected: expected, fields: fields, deleting: false)
                }
                refreshSchedule(); done(error)
            }
        }
        undoReceipt = nil; refreshSchedule()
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
        if receipt.segment { try segmentEditing?.undo() }
        else { try applyUndo(receipt) }
        undoReceipt = nil; refreshSchedule()
    }
    func applyUndo(_ receipt: CalendarUndo) throws {
        if let restore = receipt.restore {
            var fields = restore; fields.eventID = ""; fields.seriesID = ""; fields.originalStart = ""; fields.recurrent = false
            _ = try service.save(fields, replacing: nil)
        } else if let before = receipt.before {
            _ = try service.save(before, replacing: receipt.after)
        } else if let after = receipt.after { try service.delete(after) }
    }
    public func dismissConflict() { conflict = nil; refreshSchedule() }
    public func retryConflict() throws {
        guard let conflict else { return }
        refreshSchedule()
        guard let current = schedule.events.first(where: { $0.occurrenceKey == conflict.expected.occurrenceKey }) else {
            throw CalendarFailure.conflict("La ocurrencia ya no está disponible.")
        }
        if conflict.deleting { try delete(current) }
        else if let fields = conflict.fields { _ = try edit(current, title: fields.title, start: fields.start, end: fields.end) }
    }
    func validateEditable(_ event: CalendarEvent) throws {
        guard settings.enabled, permission == .fullAccess else { throw CalendarFailure.permission }
        guard event.ownedWithoutGuests, !event.isSegment else { throw CalendarFailure.invalid("Solo lectura: evento ajeno, con invitados o tramo de sesión.") }
    }
    func validateScope(_ scope: String) throws {
        guard scope == "thisEvent" else { throw CalendarFailure.invalid("Los cambios de serie se hacen en Calendario de macOS.") }
    }
    func validateFields(_ event: CalendarEvent) throws {
        guard !event.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, event.title.count <= 180,
              let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > start,
              end.timeIntervalSince(start) <= 7 * 86400 else { throw CalendarFailure.invalid("Escribe un título de hasta 180 caracteres y un intervalo válido de hasta siete días.") }
    }
}
