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
                      let refusal = late.first(where: { $0.event.eventID == id && matchesWritten($0.event, reference: written) }) else { continue }
                var fields = item.fields
                let separate = written["separate"]?.string == "true"
                fields["calendarEvent"] = refusal.before.map { reference($0, separate: separate) } ?? .object(["separate": .string(separate ? "true" : "false")])
                fields["calendarPending"] = .bool(true); fields["calendarConflict"] = .string(refusal.reason)
                fields.removeValue(forKey: "calendarAttempt")
                do { try writeMetadata(item, fields: fields); try updateRecordPending(record.id) } catch { onFailure(error) }
            }
        }
    }
    /// He has answered for that session: what was refused of it has nothing more to say, and what is written now is not taken for it.
    func forgetRefusals(of session: String) {
        for refusal in service.refusals where refusal.steps == [""] {
            let url = "deepwork://session/" + session, event = refusal.event
            if event.url == url || event.url.hasPrefix(url + "/") || event.notes.contains("deepwork-session:" + session) { service.keepRefusal(refusal.id, for: []) }
        }
    }
}
