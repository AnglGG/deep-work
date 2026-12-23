import Foundation

extension CalendarController {
    /// What a session wrote and the calendar refused once the app had been closed: on opening it was found in the queue, as if written. It is owed
    /// again and he is asked, as with the app open. Harmless to repeat: afterwards the ledger no longer says that it is there.
    func settleRefusals() {
        let late = service.refusals.filter { $0.change != .remove }
        guard !late.isEmpty else { return }
        for record in reading.records() + (reading.snapshot().active.map { [$0] } ?? []) {
            for item in ledgerItems(record) where item.fields["calendarPending"] != .bool(true) && item.fields["calendarConflict"] == nil {
                guard let written = item.fields["calendarEvent"]?.object, let id = written["eventID"]?.string,
                      // Of its hours, title or notes: refused another thing (a colour), what it wrote is there.
                      let refusal = late.first(where: { late in late.event.eventID == id && matchesWritten(late.event, reference: written)
                          && late.before.map { !matchesWritten($0, reference: written) } ?? true }) else { continue }
                var fields = item.fields
                let separate = written["separate"]?.string == "true"
                // A block as it was planned has nobody's hours. Noted empty and not taken out: the record keeps a copy, that would come back.
                let planned = plannedEvent(item).flatMap { plan in refusal.before.map { sameContent($0, plan) } } == true
                fields["calendarEvent"] = refusal.before.flatMap { planned ? nil : reference($0, separate: separate) } ?? .object(["separate": .string(separate ? "true" : "false")])
                fields["calendarPending"] = .bool(true); fields["calendarConflict"] = .string(refusal.reason)
                fields.removeValue(forKey: "calendarAttempt")
                do { try writeMetadata(item, fields: fields); try updateRecordPending(record.id) } catch { onFailure(error) }
            }
        }
    }
    /// He has answered for what `item` wrote, or the calendar has it now: that it was refused has nothing more to say, and what is written now is
    /// not taken for it. The refusals of what was deleted stay.
    func forgetRefusals(of item: CalendarLedgerItem) {
        let url = desiredEvent(item).url, block = plannedEvent(item)?.eventID, mark = "deepwork-session:" + item.record.id
        for refusal in service.refusals where refusal.steps == [""] && refusal.change != .remove {
            if refusal.event.url == url || refusal.event.eventID == block && refusal.event.notes.contains(mark) { service.keepRefusal(refusal.id, for: []) }
        }
    }
}
