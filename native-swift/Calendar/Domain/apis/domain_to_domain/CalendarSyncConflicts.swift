import Foundation

public struct CalendarSyncConflict: Sendable {
    public let sessionID: String, index: Int?, message: String, event: CalendarEvent?
    public let deleting: Bool
    public let operationID: String?
    /// What there is of it in the calendar now, not when it was marked.
    public enum Finding: Sendable {
        case there, guests, gone, unread
        /// The block is there, with the hours of another session.
        case taken
    }
    /// `hours`: the event takes the session's; `apart`: an event of its own; `remove` and `restore` finish what deleting the session left undone.
    public enum Choice: Sendable { case leave, hours, apart, remove, restore }
    public let finding: Finding, choices: [Choice]
    /// The session's, as Deep Work has them.
    public let title: String, start: String, end: String
    public var id: String { [sessionID, operationID ?? "", index.map(String.init) ?? "", deleting ? "-" : ""].joined(separator: "/") }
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
            var event: CalendarEvent?, finding = CalendarSyncConflict.Finding.unread
            do {
                event = try findLedgerEvent(item, desired: desiredEvent(item))
                finding = event.map { $0.ownedWithoutGuests ? .there : .guests } ?? (!deleting && held(item) ? .taken : .gone)
            } catch {}
            return CalendarSyncConflict(sessionID: record.id, index: item.index, message: message, event: event,
                deleting: deleting, operationID: operationID, finding: finding,
                choices: [.leave] + choices(finding, event, planned: plannedEvent(item) != nil, deleting: deleting),
                title: record.objective, start: item.start, end: item.end)
        } }
    }
    /// Besides leaving it as it is, which is always possible.
    private func choices(_ finding: CalendarSyncConflict.Finding, _ event: CalendarEvent?, planned: Bool, deleting: Bool) -> [CalendarSyncConflict.Choice] {
        if deleting { return finding != .there || event?.recurrent != false ? [] : planned ? [.restore] : [.remove] }
        guard settings.enabled, !settings.destination.isEmpty, finding != .unread else { return [] }
        // An occurrence is never rewritten: it would leave its series.
        return finding == .there && event?.recurrent == false ? [.hours] : [.apart]
    }
    /// One, as he chose it. Nothing is done if what he was looking at is no longer what there is.
    public func resolveSyncConflict(_ seen: CalendarSyncConflict, _ choice: CalendarSyncConflict.Choice) throws {
        guard let now = syncConflicts.first(where: { $0.id == seen.id }) else { throw CalendarFailure.conflict("Ya no está por resolver.") }
        if choice == .leave { try resolveSyncConflict(now, keepCalendar: true); return }
        let same = now.event.map { event in seen.event.map { $0.eventID == event.eventID && sameContent($0, event) } == true } ?? (seen.event == nil)
        guard now.finding == seen.finding, now.choices.contains(choice), same else { throw CalendarFailure.conflict("Ha cambiado mientras lo mirabas. No se ha tocado nada.") }
        guard choice == .apart else { try resolveSyncConflict(now, keepCalendar: false); return }
        guard let record = reading.records().first(where: { $0.id == now.sessionID }) ?? reading.snapshot().active,
              record.id == now.sessionID, let item = ledgerItems(record).first(where: { $0.index == now.index }) else { throw CalendarFailure.conflict("La sesión ya no está.") }
        var fields = item.fields
        for key in ["calendarConflict", "calendarAttempt", "calendarAccepted"] { fields.removeValue(forKey: key) }
        fields["calendarEvent"] = .object(["separate": .string("true")])
        fields["calendarTarget"] = .string(settings.destination); fields["calendarPending"] = .bool(true)
        try writeMetadata(item, fields: fields)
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
