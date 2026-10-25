import Foundation

public struct CalendarSyncConflict: Sendable {
    public let sessionID: String, index: Int?, message: String, event: CalendarEvent?
    public let deleting: Bool
    public let operationID: String?
}
extension CalendarController {
    public var syncConflicts: [CalendarSyncConflict] {
        let records = reading.records() + (reading.snapshot().active.map { [$0] } ?? [])
        let queue = (try? deletions.loadDeletions()) ?? []
        let sources = records.map { ($0, false, Optional<String>.none) } + queue.compactMap { raw in
            (try? deletionRecord(raw)).map { ($0, true, raw.object["calendarOperationID"]?.string) }
        }
        return sources.flatMap { record, deleting, operationID in ledgerItems(record).compactMap { item in
            guard let message = item.fields["calendarConflict"]?.string else { return nil }
            let event = try? findLedgerEvent(item, desired: desiredEvent(item))
            return CalendarSyncConflict(sessionID: record.id, index: item.index, message: message, event: event,
                                        deleting: deleting, operationID: operationID)
        } }
    }

    public func resolveSyncConflict(_ conflict: CalendarSyncConflict, keepCalendar: Bool) throws {
        if conflict.deleting { try resolveDeletionConflict(conflict, keepCalendar: keepCalendar); return }
        guard let record = reading.records().first(where: { $0.id == conflict.sessionID }) ?? reading.snapshot().active,
              record.id == conflict.sessionID, let item = ledgerItems(record).first(where: { $0.index == conflict.index }) else { throw CalendarFailure.conflict("El evento ya no está disponible.") }
        let current=try? findLedgerEvent(item,desired:desiredEvent(item))
        guard current != nil || keepCalendar else {throw CalendarFailure.conflict("El evento ya no está disponible.")}
        var fields = item.fields
        if !keepCalendar, let current, plannedEvent(item) != nil {
            var parent=record.calendarSync?.values ?? [:];parent["plannedEvent"] = try calendarValue(current)
            try metadata.updateCalendarMetadata(sessionID:record.id,segmentIndex:nil,fields:CalendarSyncFields(parent))
            if item.index == nil { fields["plannedEvent"] = parent["plannedEvent"] }
        }
        if let current {fields["calendarEvent"] = reference(current, separate: fields["calendarEvent"]?.object["separate"]?.string == "true")}
        fields["calendarAccepted"] = .bool(keepCalendar); fields["calendarPending"] = .bool(!keepCalendar)
        fields.removeValue(forKey: "calendarConflict")
        if keepCalendar { fields["calendarAttempt"] = try calendarValue(desiredEvent(item)) }
        else { fields.removeValue(forKey: "calendarAttempt") }
        try writeMetadata(item, fields: fields)
    }
}
