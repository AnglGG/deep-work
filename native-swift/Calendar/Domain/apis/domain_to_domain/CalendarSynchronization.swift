import Foundation

extension CalendarController: CalendarSessionSync {
    public func synchronize() throws {
        try beforeSynchronization()
        do {
            guard permission == .fullAccess else {
                let pendingDeletions = try deletions.loadDeletions()
                if settings.enabled || !pendingDeletions.isEmpty || (reading.records()+(reading.snapshot().active.map{[$0]} ?? [])).contains(where:{$0.calendarSync?.values["calendarRestore"] == .bool(true)}) { throw CalendarFailure.permission }
                return
            }
            // Each deletion and each session item is isolated: a failure is kept on its own
            // record and reported after the whole pass instead of stopping the rest.
            var failures = try drainDeletions()
            let records = reading.records() + (reading.snapshot().active.map { [$0] } ?? [])
            for record in records {
                guard settings.enabled || record.calendarSync?.values["calendarRestore"] == .bool(true) else { continue }
                for var item in ledgerItems(record) {
                    guard item.elapsed > 0 || item.open else { continue }
                    do {
                        if item.fields["calendarPending"] != .bool(true) && item.fields["calendarRestore"] != .bool(true) {
                            try repairShallowTitle(item); continue
                        }
                        if item.fields["calendarConflict"] != nil { continue }
                        if item.fields["calendarAccepted"] == .bool(true), item.fields["calendarPending"] != .bool(true) { continue }
                        try saveLedgerItem(&item)
                    } catch { failures.append(error) }
                }
                if record.segments?.isEmpty == false {
                    do { try updateRecordPending(record.id) } catch { failures.append(error) }
                }
            }
            if let failure = failures.first { throw failure }
            syncError = ""; onChange(.synchronized)
        } catch { syncError = error.localizedDescription; throw error }
    }
    func saveLedgerItem(_ item: inout CalendarLedgerItem) throws {
        var desired = desiredEvent(item)
        // Persist target and attempted fingerprint before the service effect for crash recovery.
        do {
        let current = try findLedgerEvent(item, desired: desired)
        if let plan = plannedEvent(item) {
            guard let current else { throw CalendarFailure.conflict("El evento previsto ya no existe; no se creará un duplicado.") }
            if current.ownedWithoutGuests { desired.title = plan.title; desired.url = current.url
                desired.notes = (plan.notes.isEmpty ? "" : plan.notes + "\n\n") + "Previsto: " + plan.start + " – " + plan.end + "\n" + desired.notes + "\ndeepwork-session:" + item.record.id }
            else {
                item.fields["calendarEvent"] = .object(["separate": .string("true")])
                item.fields["calendarTarget"] = .string(settings.destination)
                try saveLedgerItem(&item); return
            }
        }
        if let current, sameContent(current, desired) && item.fields["calendarPending"] != .bool(true) { return }
            if let current { try validateLedger(current, item: item, desired: desired) }
            item.fields["calendarTarget"] = .string(desired.calendarID)
            item.fields["calendarPending"] = .bool(true)
            let attempt = try calendarValue(desired)
            item.fields["calendarAttempt"] = attempt; try writeMetadata(item, fields: item.fields)
            let saved: CalendarEvent
            if let current, sameContent(current, desired) { saved = current }
            else { saved = try service.save(desired, replacing: current) }
            item.fields["calendarEvent"] = reference(saved, separate: plannedEvent(item) == nil)
            item.fields["calendarPending"] = .bool(false); item.fields.removeValue(forKey: "calendarAttempt")
            item.fields.removeValue(forKey: "calendarRestore"); try writeMetadata(item, fields: item.fields)
        } catch let error as CalendarFailure {
            if case .conflict = error {
                item.fields["calendarConflict"] = .string(error.localizedDescription); try writeMetadata(item, fields: item.fields)
            }
            throw error
        }
    }
}
