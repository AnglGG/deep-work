import Foundation

extension CalendarController {
    // Queue before Sessions commits removal; cancel on failed removal/undo, then synchronize.
    public func queueDeletion(_ record: SessionRecord) throws {
        var queue = try deletions.loadDeletions()
        guard !queue.contains(where: { $0.object["id"]?.string == record.id }) else { return }
        queue.append(try deletionValue(record)); try deletions.saveDeletions(queue)
    }
    /// The hours of a session taken away are still in that event: it is on its way to be as it was. Not once it waits for Ángel.
    public func releasing(_ eventID: String) -> Bool {
        func about(_ entry: [String: StoredValue]) -> Bool {
            entry["calendarConflict"] == nil && [entry["plannedEvent"], entry["calendarEvent"]].contains { $0?.object["eventID"]?.string == eventID }
        }
        return ((try? deletions.loadDeletions()) ?? []).contains { entry in
            if case .array(let segments)? = entry.object["segments"], segments.contains(where: { $0.object["calendarConflict"] != nil }) { return false }
            return about(entry.object)
        }
    }
    func deletionValue(_ record: SessionRecord) throws -> StoredValue {
        var raw = try stored(record).object
        if let sync = raw.removeValue(forKey: "calendarSync") { raw.merge(sync.object["values"]?.object ?? [:]) { _, new in new } }
        if case .array(let segments) = raw["segments"] {
            raw["segments"] = .array(segments.map { value in
                var segment = value.object
                if let sync = segment.removeValue(forKey: "calendarSync") { segment.merge(sync.object["values"]?.object ?? [:]) { _,new in new } }
                return .object(segment)
            })
        }
        return .object(raw)
    }
    public func cancelDeletion(recordID: String, segmentIndex: Int? = nil) throws {
        let queue=try deletions.loadDeletions()
        if let segmentIndex {
            let next=queue.map { raw -> StoredValue in
                var value=raw.object
                guard value["id"]?.string==recordID, case .array(var segments)=value["segments"],segments.indices.contains(segmentIndex) else {return raw}
                var segment=segments[segmentIndex].object;segment["calendarDeleted"] = .bool(true)
                segments[segmentIndex] = .object(segment);value["segments"] = .array(segments);return .object(value)
            }
            try deletions.saveDeletions(next)
        } else {try deletions.saveDeletions(queue.filter{$0.object["id"]?.string != recordID})}
        // A delete may already have reached Calendar. Restored records must reconcile even when disabled.
        guard let record = reading.records().first(where: { $0.id == recordID }) ?? reading.snapshot().active.flatMap({ $0.id == recordID ? $0 : nil }) else { return }
        guard ledgerItems(record).contains(where:{$0.fields["calendarEvent"] != nil || $0.fields["calendarPending"] == .bool(true)}) else {return}
        for item in ledgerItems(record) {
            if let segmentIndex,item.index != segmentIndex {continue}
            var fields = item.fields; fields["calendarPending"] = .bool(true); fields["calendarRestore"] = .bool(true)
            fields.removeValue(forKey: "calendarConflict"); try writeMetadata(item, fields: fields)
        }
        var parent = record.calendarSync?.values ?? [:]; parent["calendarRestore"] = .bool(true)
        try metadata.updateCalendarMetadata(sessionID: recordID, segmentIndex: nil, fields: CalendarSyncFields(parent))
    }
    func deletionRecord(_ raw: StoredValue) throws -> SessionRecord {
        var value = raw.object
        let keys = CalendarSyncFields.keys
        let sync = value.filter { keys.contains($0.key) }; value["calendarSync"] = .object(["values": .object(sync)])
        if case .array(let segments) = value["segments"] {
            value["segments"] = .array(segments.map { raw in
                var segment = raw.object; segment["calendarSync"] = .object(["values": .object(segment.filter { keys.contains($0.key) })])
                return .object(segment)
            })
        }
        value["kind"] = value["kind"] ?? .string("deep"); value["mode"] = value["mode"] ?? .string("timer")
        value["targetMs"] = value["targetMs"] ?? .number(0); value["elapsedMs"] = value["elapsedMs"] ?? .number(0)
        value["objective"] = value["objective"] ?? .string(""); value["phase"] = value["phase"] ?? .string("finished")
        value["audioPaused"] = value["audioPaused"] ?? .bool(false)
        return try decoded(.object(value), as: SessionRecord.self)
    }
}
