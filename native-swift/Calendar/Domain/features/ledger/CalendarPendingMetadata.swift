import Foundation

extension CalendarController {
    func updateRecordPending(_ id:String) throws {
        guard let record=(reading.records()+(reading.snapshot().active.map{[$0]} ?? [])).first(where:{$0.id==id}),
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
