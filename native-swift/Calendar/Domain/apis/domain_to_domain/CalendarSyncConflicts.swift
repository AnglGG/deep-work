import Foundation

public struct CalendarSyncConflict: Sendable {
    public let sessionID: String, index: Int?, message: String, event: CalendarEvent?
    public let deleting: Bool
    public let operationID: String?
    /// What there is of it in the calendar now, not when it was marked.
    public enum Finding: Sendable {
        case there, guests, gone, unread
        /// It was refused on being made: it has never been there.
        case never
        /// The block is there, with the hours of another session.
        case taken
    }
    /// `replace`: the event is again as Deep Work writes it; `apart`: one of its own; `remove` and `restore` (as it was planned) finish
    /// what deleting the session left undone.
    public enum Choice: Sendable { case leave, replace, apart, remove, restore }
    /// What is different in the calendar from what Deep Work last wrote there: what `replace` would undo.
    public struct Changes: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let hours = Changes(rawValue: 1), title = Changes(rawValue: 2), notes = Changes(rawValue: 4)
    }
    public let finding: Finding, choices: [Choice], changes: Changes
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
            // The other stretches of a session go with the deleted one in its entry, as already done: they are not his to delete.
            guard let message = item.fields["calendarConflict"]?.string, !deleting || item.fields["calendarDeleted"] != .bool(true) else { return nil }
            var event: CalendarEvent?, finding = CalendarSyncConflict.Finding.unread
            do {
                event = try findLedgerEvent(item, desired: desiredEvent(item))
                // First whose hours it has: it may be found, and with another session's.
                finding = held(item) ? .taken : event.map { $0.ownedWithoutGuests ? .there : .guests }
                    ?? (!deleting && plannedEvent(item) == nil && item.fields["calendarEvent"]?.object["eventID"] == nil ? .never : .gone)
            } catch {}
            return CalendarSyncConflict(sessionID: record.id, index: item.index, message: message, event: event,
                deleting: deleting, operationID: operationID, finding: finding,
                choices: [.leave] + choices(finding, event, item, deleting: deleting), changes: event.map { changes($0, item) } ?? [],
                title: record.objective, start: item.start, end: item.end)
        } }
    }
    /// Besides leaving it as it is, which is always possible.
    private func choices(_ finding: CalendarSyncConflict.Finding, _ event: CalendarEvent?, _ item: CalendarLedgerItem, deleting: Bool) -> [CalendarSyncConflict.Choice] {
        if deleting { return finding != .there || event?.recurrent != false ? [] : plannedEvent(item) != nil ? [.restore] : [.remove] }
        guard settings.enabled, !settings.destination.isEmpty, finding != .unread else { return [] }
        // An occurrence is never rewritten: it would leave its series.
        if finding == .there, event?.recurrent == false { return [.replace] }
        // The session's own event, now with guests or a series: another one would carry the same mark.
        return event != nil && event?.url == desiredEvent(item).url ? [] : [.apart]
    }
    private func changes(_ event: CalendarEvent, _ item: CalendarLedgerItem) -> CalendarSyncConflict.Changes {
        let reference = item.fields["calendarEvent"]?.object ?? [:], base = plannedEvent(item) ?? desiredEvent(item)
        func written(_ key: String, _ other: String) -> String { reference["written" + key]?.string ?? other }
        var changes: CalendarSyncConflict.Changes = []
        if !CalendarDates.same(event.start, written("Start", base.start)) || !CalendarDates.same(event.end, written("End", base.end)) { changes.insert(.hours) }
        if event.title != written("Title", base.title) { changes.insert(.title) }
        if event.notes != written("Notes", base.notes) { changes.insert(.notes) }
        return changes
    }
    /// One, as he chose it. Nothing is done if what he was looking at is no longer what there is.
    public func resolveSyncConflict(_ seen: CalendarSyncConflict, _ choice: CalendarSyncConflict.Choice) throws {
        guard let now = syncConflicts.first(where: { $0.id == seen.id }) else { throw CalendarFailure.conflict("Ya no está por resolver.") }
        let answered = now.deleting ? nil : (reading.records().first { $0.id == now.sessionID } ?? reading.snapshot().active)
            .flatMap { $0.id == now.sessionID ? ledgerItems($0).first { $0.index == now.index } : nil }
        defer { if now.deleting { forgetRefusal(ofDeletion: now.operationID) } }
        if choice == .leave { try resolveSyncConflict(now, keepCalendar: true); answered.map(forgetRefusals); return }
        let same = now.event.map { event in seen.event.map { $0.eventID == event.eventID && sameContent($0, event) } == true } ?? (seen.event == nil)
        guard now.finding == seen.finding, now.choices.contains(choice), same else { throw CalendarFailure.conflict("Ha cambiado mientras lo mirabas. No se ha tocado nada.") }
        defer { answered.map(forgetRefusals) }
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
        // Kept, what is there is not noted as written by Deep Work: the next change of the session would go over it.
        if !keepCalendar, let current {fields["calendarEvent"] = reference(current, separate: fields["calendarEvent"]?.object["separate"]?.string == "true")}
        fields["calendarAccepted"] = .bool(keepCalendar); fields["calendarPending"] = .bool(!keepCalendar)
        fields.removeValue(forKey: "calendarConflict")
        if keepCalendar { fields["calendarAttempt"] = try calendarValue(desiredEvent(item)); fields.removeValue(forKey: "calendarRestore") }
        else { fields.removeValue(forKey: "calendarAttempt") }
        try writeMetadata(item, fields: fields)
    }
}
