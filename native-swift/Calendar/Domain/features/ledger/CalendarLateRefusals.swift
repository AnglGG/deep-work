import Foundation

extension CalendarController {
    /// What a session wrote and the calendar refused once the app had been closed: on opening it was found in the queue, as if written. It is owed
    /// again and he is asked, as with the app open. Harmless to repeat: afterwards the ledger no longer says that it is there.
    func settleRefusals() {
        let all = service.refusals.filter { $0.steps == [""] }
        guard !all.isEmpty else { return }
        settleDeletions(all)
        let late = all.filter { $0.change != .remove }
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
    /// The same with a session deleted here: its event was to go, or its block to be again as planned, and by now nothing here remembers it.
    private func settleDeletions(_ late: [CalendarRefusal]) {
        let records = reading.records() + (reading.snapshot().active.map { [$0] } ?? []), mark = "deepwork-session:"
        for refusal in late {
            let event = refusal.event, before = refusal.before ?? event
            let session: String, plan: CalendarEvent?
            if refusal.change == .remove, event.url.hasPrefix(Self.sessionURL) { session = String(event.url.dropFirst(Self.sessionURL.count)); plan = nil }
            else if refusal.change == .change, !event.notes.contains(mark), let found = before.notes.components(separatedBy: mark).dropFirst().last?.split(whereSeparator: \.isWhitespace).first {
                session = String(found); plan = event
            } else { continue }
            // By now it may have the hours of another session.
            guard !records.contains(where: { $0.id != session && ledgerItems($0).contains { $0.fields["calendarEvent"]?.object["eventID"]?.string == event.eventID } }) else { continue }
            // Brought back, it is not deleted any more.
            guard !records.contains(where: { record in plan != nil ? record.id == session : ledgerItems(record).contains { desiredEvent($0).url == event.url } }) else { continue }
            let operation = "late-" + refusal.id, prefix = ["Deep work · ", "Trabajo superficial · "].first { before.title.hasPrefix($0) }
            do {
                var queue = try deletions.loadDeletions()
                // Or not gone from the queue: then it is asked again from there.
                func about(_ entry: [String: StoredValue]) -> Bool { entry["calendarEvent"]?.object["eventID"]?.string == event.eventID }
                guard !queue.contains(where: { entry in
                    if entry.object["calendarOperationID"]?.string == operation || about(entry.object) { return true }
                    if case .array(let segments)? = entry.object["segments"] { return segments.contains { about($0.object) } }
                    return false
                }) else { continue }
                func value<T: Encodable>(_ value: T) throws -> StoredValue { try JSONDecoder().decode(StoredValue.self, from: JSONEncoder().encode(value)) }
                var raw: [String: StoredValue] = ["id": .string(session), "calendarOperationID": .string(operation), "phase": .string("finished"),
                    "objective": .string(prefix.map { String(before.title.dropFirst($0.count)) } ?? before.title), "startedAt": .string(before.start), "endedAt": .string(before.end),
                    "calendarEvent": try value(reference(before, separate: plan == nil)), "calendarConflict": .string(refusal.reason)]
                if let plan { raw["plannedEvent"] = try value(plan) }
                queue.append(.object(raw)); try deletions.saveDeletions(queue)
            } catch { onFailure(error) }
        }
    }
    static let sessionURL = "deepwork://session/"
    /// He has answered for a deletion that came from a refusal.
    func forgetRefusal(ofDeletion operation: String?) {
        guard let operation, operation.hasPrefix("late-") else { return }
        service.keepRefusal(String(operation.dropFirst("late-".count)), for: [])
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
