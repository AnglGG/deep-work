import Foundation

extension CalendarController {
    /// Drains every queued deletion item independently: a conflict or failure stays on its
    /// own record and is returned, so the remaining deletions and session writes continue.
    func drainDeletions() throws -> [Error] {
        var failures: [Error] = []
        for raw in try deletions.loadDeletions() {
            let record: SessionRecord, operationID = raw.object["calendarOperationID"]?.string
            do { record = try deletionRecord(raw) } catch { failures.append(error); continue }
            var blocked = false
            for item in ledgerItems(record) {
                guard item.fields["calendarDeleted"] != .bool(true), item.fields["calendarEvent"] != nil || item.fields["calendarPending"] == .bool(true) else { continue }
                // Its create is on the way: deleting now would miss it. The answer asks for another pass.
                if inFlight.contains(item.key) { resyncAfterFlight.insert(item.key); blocked = true; continue }
                if let conflict = item.fields["calendarConflict"]?.string { failures.append(CalendarFailure.conflict(conflict)); blocked = true; continue }
                let desired = desiredEvent(item)
                do {
                    if let current = try findLedgerEvent(item, desired: desired) {
                        try validateLedger(current, item: item, desired: desired)
                        if var plan = plannedEvent(item) {
                            plan.eventID = current.eventID; plan.externalID = current.externalID
                            if service.savesInBackground {
                                inFlight.insert(item.key)
                                service.saveInBackground(plan, replacing: current) { [weak self] result in
                                    guard let self else { return }
                                    inFlight.remove(item.key)
                                    switch result {
                                    case .success:
                                        try? patchDeletion(recordID: record.id, operationID: operationID, index: item.index, values: ["calendarDeleted": .bool(true)])
                                    case .failure(let error):
                                        if let refusal = Self.refusedForGood(error) {
                                            try? patchDeletion(recordID: record.id, operationID: operationID, index: item.index, values: ["calendarConflict": .string(refusal)])
                                        }
                                        syncError = error.localizedDescription; onFailure(error)
                                    }
                                    onChange(.synchronized)
                                    // Refused, another pass now would only ask the same again: unless somebody waited for the answer.
                                    let asked = resyncAfterFlight.remove(item.key) != nil
                                    if case .failure = result, !asked { return }
                                    if let requestSynchronization { requestSynchronization() } else { _ = try? synchronize() }
                                }
                                blocked = true; continue
                            } else {
                                _ = try service.save(plan, replacing: current)
                            }
                        } else {
                            guard !current.recurrent else {
                                throw CalendarFailure.conflict("No se eliminará el evento recurrente. Mantén lo del Calendario para continuar sincronizando las sesiones.")
                            }
                            if service.savesInBackground, try service.deleteInBackground(current, completion: { [weak self] error in
                                guard let self else { return }
                                inFlight.remove(item.key)
                                if let error {
                                    if let refusal = Self.refusedForGood(error) {
                                        try? patchDeletion(recordID: record.id, operationID: operationID, index: item.index, values: ["calendarConflict": .string(refusal)])
                                    }
                                    syncError = error.localizedDescription; onFailure(error)
                                } else {
                                    try? patchDeletion(recordID: record.id, operationID: operationID, index: item.index, values: ["calendarDeleted": .bool(true)])
                                }
                                onChange(.synchronized)
                                let asked = resyncAfterFlight.remove(item.key) != nil
                                guard error == nil || asked else { return }
                                if let requestSynchronization { requestSynchronization() } else { _ = try? synchronize() }
                            }) {
                                inFlight.insert(item.key)
                                blocked = true; continue
                            } else {
                                try service.delete(current)
                            }
                        }
                    }
                    try patchDeletion(recordID: record.id, operationID: operationID, index: item.index, values: ["calendarDeleted": .bool(true)])
                } catch {
                    if case CalendarFailure.conflict = error { try patchDeletion(recordID: record.id, operationID: operationID, index: item.index, values: ["calendarConflict": .string(error.localizedDescription)]) }
                    failures.append(error); blocked = true
                }
            }
            guard !blocked else { continue }
            try deletions.saveDeletions(deletions.loadDeletions().filter { value in
                operationID.map { value.object["calendarOperationID"]?.string != $0 } ?? (value.object["id"]?.string != record.id)
            })
        }
        return failures
    }
    func patchDeletion(recordID: String, operationID: String? = nil, index: Int?, values: [String: StoredValue], removing: Set<String> = []) throws {
        var queue = try deletions.loadDeletions()
        guard let offset = queue.firstIndex(where: { $0.object["id"]?.string == recordID && (operationID == nil || $0.object["calendarOperationID"]?.string == operationID) }) else { return }
        var record = queue[offset].object
        if let index, case .array(var segments) = record["segments"], segments.indices.contains(index) {
            var segment = segments[index].object
            for key in removing { segment.removeValue(forKey:key) }; segment.merge(values) { _,new in new }
            segments[index] = .object(segment); record["segments"] = .array(segments)
        } else {
            for key in removing { record.removeValue(forKey:key) }; record.merge(values) { _,new in new }
        }
        queue[offset] = .object(record); try deletions.saveDeletions(queue)
    }
    func resolveDeletionConflict(_ conflict: CalendarSyncConflict, keepCalendar: Bool) throws {
        if keepCalendar {
            try patchDeletion(recordID:conflict.sessionID,operationID:conflict.operationID,index:conflict.index,
                values:["calendarDeleted":.bool(true)],removing:["calendarConflict","calendarAttempt"])
            return
        }
        guard let raw = try deletions.loadDeletions().first(where: { $0.object["id"]?.string == conflict.sessionID && (conflict.operationID == nil || $0.object["calendarOperationID"]?.string == conflict.operationID) }),
              let item = ledgerItems(try deletionRecord(raw)).first(where: { $0.index == conflict.index }),
              let event = try findLedgerEvent(item, desired: desiredEvent(item)) else { throw CalendarFailure.conflict("El evento ya no está disponible.") }
        let ref = reference(event, separate: item.fields["calendarEvent"]?.object["separate"]?.string == "true")
        let value = try JSONDecoder().decode(StoredValue.self, from: JSONEncoder().encode(ref))
        try patchDeletion(recordID: conflict.sessionID, operationID: conflict.operationID, index: conflict.index,
            values: ["calendarEvent": value, "calendarDeleted": .bool(keepCalendar)], removing: ["calendarConflict", "calendarAttempt"])
    }
}
