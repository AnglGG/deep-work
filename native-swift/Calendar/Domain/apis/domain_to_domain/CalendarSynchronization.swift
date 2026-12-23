import Foundation

extension CalendarController: CalendarSessionSync {
    public func synchronize() throws {
        try beforeSynchronization()
        settleRefusals()
        do {
            guard permission == .fullAccess else {
                let pendingDeletions = try deletions.loadDeletions()
                if settings.enabled || !pendingDeletions.isEmpty || (reading.records()+(reading.snapshot().active.map{[$0]} ?? [])).contains(where:{$0.calendarSync?.values["calendarRestore"] == .bool(true)}) { throw CalendarFailure.permission }
                return
            }
            // It says the id each calendar has now: what was noted with the one before is compared by it.
            _ = try? service.calendars()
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
                        // Kept as it is in Google, and nothing of what it would write there has changed since: T3's summary, for one.
                        if item.fields["calendarAccepted"] == .bool(true), item.fields["calendarRestore"] != .bool(true),
                           let kept = item.fields["calendarAttempt"].flatMap({ try? eventValue($0) }), sameContent(kept, desiredEvent(item)) {
                            item.fields["calendarPending"] = .bool(false); try writeMetadata(item, fields: item.fields); continue
                        }
                        try startLedgerSave(&item)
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
    enum LedgerWrite {
        case skip
        /// Calendar already holds the desired content: only the ledger catches up.
        case adopt(CalendarEvent, separate: Bool)
        case send(CalendarEvent, replacing: CalendarEvent?, separate: Bool)
    }
    /// `asked`: what the ledger wanted when the write left, to tell afterwards whether it moved on (the sent event may differ: planned blocks).
    struct SentWrite { let key: String, sessionID: String, index: Int?, separate: Bool, asked: CalendarEvent }
    /// Everything before the service effect: target and attempted fingerprint are persisted for crash recovery.
    func prepareLedgerWrite(_ item: inout CalendarLedgerItem) throws -> LedgerWrite {
        if held(item) { return try prepareApart(&item) }
        var desired = desiredEvent(item)
        let current = try findLedgerEvent(item, desired: desired)
        if let plan = plannedEvent(item) {
            guard let current else { throw CalendarFailure.conflict("El evento previsto ya no existe; no se creará un duplicado.") }
            // A repeating block is never rewritten (one occurrence would leave its series): its stretches go apart.
            // The block keeps everything of its own (colour, Meet, reminder): only its hours and notes become the stretch's.
            if current.ownedWithoutGuests && !current.recurrent { var block = current; block.start = desired.start; block.end = desired.end; block.allDay = false
                block.title = plan.title
                block.notes = (plan.notes.isEmpty ? "" : plan.notes + "\n\n") + "Previsto: " + plan.start + " – " + plan.end + "\n" + desired.notes + "\ndeepwork-session:" + item.record.id
                desired = block }
            else { return try prepareApart(&item) }
        } else if let current {
            // The rest of it is his: colour, place, reminder.
            var own = current; own.calendarID = desired.calendarID; own.url = desired.url
            own.title = desired.title; own.notes = desired.notes; own.start = desired.start; own.end = desired.end; own.allDay = false
            desired = own
        }
        if let current, sameContent(current, desired) && item.fields["calendarPending"] != .bool(true) { return .skip }
        if let current { try validateLedger(current, item: item, desired: desired) }
        item.fields["calendarTarget"] = .string(desired.calendarID)
        item.fields["calendarPending"] = .bool(true)
        let attempt = try calendarValue(desired)
        // It is being written: no longer one that is left as it is.
        item.fields.removeValue(forKey: "calendarAccepted")
        item.fields["calendarAttempt"] = attempt; try writeMetadata(item, fields: item.fields)
        let separate = plannedEvent(item) == nil
        if let current, sameContent(current, desired) { return .adopt(current, separate: separate) }
        return .send(desired, replacing: current, separate: separate)
    }
    /// As a second stretch of a block: an event of its own.
    private func prepareApart(_ item: inout CalendarLedgerItem) throws -> LedgerWrite {
        item.fields["calendarEvent"] = .object(["separate": .string("true")])
        item.fields["calendarTarget"] = .string(settings.destination)
        return try prepareLedgerWrite(&item)
    }
    /// Another session gave this one's block its hours, or is on its way to: the block is there, at those, and holds one.
    func held(_ item: CalendarLedgerItem) -> Bool {
        guard let plan = plannedEvent(item), item.fields["calendarEvent"]?.object["writtenStart"] == nil,
              item.fields["calendarAttempt"] == nil || item.fields["calendarConflict"] != nil else { return false }
        return (reading.records() + (reading.snapshot().active.map { [$0] } ?? [])).contains { other in
            other.id != item.record.id && other.calendarSync?.values["plannedEvent"]?.object["eventID"]?.string == plan.eventID && ledgerItems(other).contains { one in
                // Its attempt counts too: closed before Google answered, only that says so. Not the one of a conflict, left as it is or not.
                let trying = one.fields["calendarAttempt"] != nil && one.fields["calendarAccepted"] != .bool(true) && one.fields["calendarConflict"] == nil
                guard one.fields["calendarEvent"]?.object["writtenStart"] != nil || trying || inFlight.contains(one.key),
                      let its = plannedEvent(one) else { return false }
                return its.eventID == plan.eventID && its.calendarID == plan.calendarID
            }
        }
    }
    func finishLedgerWrite(_ item: inout CalendarLedgerItem, saved: CalendarEvent, separate: Bool) throws {
        item.fields["calendarEvent"] = reference(saved, separate: separate)
        item.fields["calendarPending"] = .bool(false); item.fields.removeValue(forKey: "calendarAttempt")
        item.fields.removeValue(forKey: "calendarRestore"); try writeMetadata(item, fields: item.fields)
    }
    /// Why, when it is no use sending it again. nil: it may still get there.
    static func refusedForGood(_ error: Error) -> String? {
        switch error as? CalendarFailure {
        case .conflict(let text)?, .invalid(let text)?: text
        case .permission?: "Google no deja escribir en ese calendario."
        case .unavailable?, .loading?, nil: nil
        }
    }
    func markConflict(_ item: CalendarLedgerItem, _ error: CalendarFailure) throws {
        guard case .conflict = error else { return }
        var item = item
        item.fields["calendarConflict"] = .string(error.localizedDescription); try writeMetadata(item, fields: item.fields)
    }
    func saveLedgerItem(_ item: inout CalendarLedgerItem) throws {
        do {
            switch try prepareLedgerWrite(&item) {
            case .skip: return
            case .adopt(let current, let separate): try finishLedgerWrite(&item, saved: current, separate: separate)
            case .send(let desired, let current, let separate):
                try finishLedgerWrite(&item, saved: try service.save(desired, replacing: current), separate: separate)
            }
        } catch let error as CalendarFailure { try markConflict(item, error); throw error }
    }
    /// A pass over a pending item. With a background service the write is persisted as pending and sent without waiting;
    /// its answer finishes the ledger in `completeBackgroundWrite`.
    func startLedgerSave(_ item: inout CalendarLedgerItem) throws {
        guard service.savesInBackground else { try saveLedgerItem(&item); return }
        guard !inFlight.contains(item.key) else { resyncAfterFlight.insert(item.key); return }
        do {
            switch try prepareLedgerWrite(&item) {
            case .skip: return
            case .adopt(let current, let separate): try finishLedgerWrite(&item, saved: current, separate: separate)
            case .send(let desired, let current, let separate):
                let sent = SentWrite(key: item.key, sessionID: item.record.id, index: item.index, separate: separate, asked: desiredEvent(item))
                inFlight.insert(sent.key)
                service.saveInBackground(desired, replacing: current) { [weak self] result in self?.completeBackgroundWrite(sent, result) }
            }
        } catch let error as CalendarFailure { try markConflict(item, error); throw error }
    }
    /// Main queue. The ledger is read again: the session may have moved on (pause, finish, edit) or vanished while Google answered.
    func completeBackgroundWrite(_ sent: SentWrite, _ result: Result<CalendarEvent, Error>) {
        inFlight.remove(sent.key)
        var failure: Error?, again = resyncAfterFlight.remove(sent.key) != nil
        do {
            let record = reading.records().first(where: { $0.id == sent.sessionID })
                ?? reading.snapshot().active.flatMap { $0.id == sent.sessionID ? $0 : nil }
            let fresh = record.flatMap { ledgerItems($0).first(where: { $0.index == sent.index }) }
            switch result {
            case .success(let saved):
                try handOverToQueuedDeletions(saved, sent)
                if var item = fresh {
                    forgetRefusals(of: item)
                    // Pending until the ledger asks for nothing more than what was sent.
                    let moved = !sameContent(sent.asked, desiredEvent(item))
                    item.fields["calendarEvent"] = reference(saved, separate: sent.separate)
                    item.fields.removeValue(forKey: "calendarAttempt")
                    if moved { again = true } else { item.fields["calendarPending"] = .bool(false); item.fields.removeValue(forKey: "calendarRestore") }
                    try writeMetadata(item, fields: item.fields); try updateRecordPending(sent.sessionID)
                }
            case .failure(let error):
                failure = error
                // Refused for good, whatever for: sent again by itself it would only be refused again, and nobody would hear of it.
                if let refusal = Self.refusedForGood(error), let item = fresh { try markConflict(item, .conflict(refusal)) }
            }
        } catch { failure = failure ?? error }
        if let failure { syncError = failure.localizedDescription; onFailure(failure) } else { syncError = "" }
        onChange(.synchronized)
        guard failure == nil, again else { return }
        if let requestSynchronization { requestSynchronization() } else { do { try synchronize() } catch { onFailure(error) } }
    }
    /// A deletion queued while the create was in flight cannot know the event it made (the session may even have moved
    /// to other times): it receives the reference, as a settled item would hold it.
    func handOverToQueuedDeletions(_ saved: CalendarEvent, _ sent: SentWrite) throws {
        // Only entries that hold this segment: an older snapshot without it must not take another segment's event.
        let queued = try deletions.loadDeletions().filter { entry in
            guard entry.object["id"]?.string == sent.sessionID else { return false }
            guard let index = sent.index else { return true }
            if case .array(let segments) = entry.object["segments"] { return segments.indices.contains(index) }
            return false
        }
        guard !queued.isEmpty else { return }
        let value = try JSONDecoder().decode(StoredValue.self, from: JSONEncoder().encode(reference(saved, separate: sent.separate)))
        for entry in queued {
            try patchDeletion(recordID: sent.sessionID, operationID: entry.object["calendarOperationID"]?.string, index: sent.index,
                              values: ["calendarEvent": value])
        }
    }
}
