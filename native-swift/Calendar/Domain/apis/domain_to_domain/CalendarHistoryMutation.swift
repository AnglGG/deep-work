import Foundation

extension CalendarController {
    public func reconcileHistoryMutation(_ mutation: CalendarHistoryMutation) throws {
        try reconcileHistoryMutation(id: mutation.id, operation: mutation.operation.rawValue,
            before: mutation.before, after: mutation.after, segmentIndex: mutation.segmentIndex)
    }
    // B3's single journal drainer calls this, then acknowledges the same mutation ID.
    // Only durable local compensation/metadata is required here; service retry is separate.
    public func reconcileHistoryMutation(id: String, operation: String, before: SessionRecord?,
                                         after: SessionRecord?, segmentIndex: Int?) throws {
        guard !id.isEmpty, ["edit", "delete", "undo", "editSegment", "deleteSegment"].contains(operation) else {
            throw CalendarFailure.invalid("Operación histórica no válida.")
        }
        guard before?.id == nil || after?.id == nil || before?.id == after?.id else {
            throw CalendarFailure.invalid("Los registros no corresponden a la misma sesión.")
        }
        if operation == "deleteSegment" {
            guard let segmentIndex, let before, before.segments?.indices.contains(segmentIndex) == true else {
                throw CalendarFailure.invalid("El tramo histórico no existe.")
            }
        }
        if let before, after == nil || operation == "deleteSegment" {
            try stageDeletion(before, operationID: id, segmentIndex: operation == "deleteSegment" ? segmentIndex : nil)
        }
        if let after {
            if operation == "undo" { try cancelDeletion(recordID: after.id,segmentIndex:segmentIndex) }
            // Journal entries describe history, not the current record. Later durable edits
            // or deletions may already exist when a missed callback is replayed.
            guard let current = (reading.records() + (reading.snapshot().active.map { [$0] } ?? []))
                .first(where: { $0.id == after.id }) else { return }
            for item in ledgerItems(current) {
                if let segmentIndex, item.index != segmentIndex { continue }
                var fields = metadata.calendarMetadata(sessionID: after.id, segmentIndex: item.index)?.values ?? item.fields
                guard settings.enabled || fields["calendarEvent"] != nil || fields["calendarPending"] == .bool(true) else {continue}
                fields["calendarPending"] = .bool(true)
                if operation == "undo" { fields["calendarRestore"] = .bool(true);fields.removeValue(forKey:"calendarDeleted") }
                try writeMetadata(item, fields: fields)
            }
            try updateRecordPending(after.id)
        }
    }
    func stageDeletion(_ record: SessionRecord, operationID: String, segmentIndex: Int?) throws {
        var queue = try deletions.loadDeletions()
        if queue.contains(where: { $0.object["calendarOperationID"]?.string == operationID }) { return }
        var value = try deletionValue(record).object
        value["calendarOperationID"] = .string(operationID)
        if let segmentIndex, case .array(var segments) = value["segments"] {
            for index in segments.indices where index != segmentIndex {
                var segment = segments[index].object; segment["calendarDeleted"] = .bool(true); segments[index] = .object(segment)
            }
            value["segments"] = .array(segments)
        }
        queue.append(.object(value)); try deletions.saveDeletions(queue)
    }
}
