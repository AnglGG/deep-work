import Foundation

extension CalendarController {
    func updateRecordPending(_ id:String) throws {
        // Asked once per record on every synchronization: looks it up without copying the whole history each time.
        guard let record=reading.records().first(where:{$0.id==id}) ?? reading.snapshot().active.flatMap({$0.id==id ? $0 : nil}),
              record.segments?.isEmpty == false else {return}
        let items=ledgerItems(record)
        var fields=record.calendarSync?.values ?? [:]
        let pending=items.contains{$0.fields["calendarPending"] == .bool(true)}
        fields["calendarPending"] = .bool(pending)
        if let reference=items.first?.fields["calendarEvent"] {fields["calendarEvent"] = reference}
        if !pending {fields.removeValue(forKey:"calendarRestore")}
        if fields == record.calendarSync?.values {return}
        try metadata.updateCalendarMetadata(sessionID:id,segmentIndex:nil,fields:CalendarSyncFields(fields))
    }
}
