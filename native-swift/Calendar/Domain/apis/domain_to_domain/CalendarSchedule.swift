import Foundation

public struct CalendarEditConflict: Sendable {
    public let message: String, expected: CalendarEvent, fields: CalendarEvent?
    public let deleting: Bool
}
struct CalendarUndo {
    let before: CalendarEvent?, after: CalendarEvent?
    var segment = false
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
    public func undo() throws {
        guard let receipt = undoReceipt else { throw CalendarFailure.invalid("No hay una edición que deshacer.") }
        if receipt.segment { try segmentEditing?.undo() }
        else { try applyUndo(receipt) }
        undoReceipt = nil; refreshSchedule()
    }
    func applyUndo(_ receipt: CalendarUndo) throws {
        if let before = receipt.before {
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
