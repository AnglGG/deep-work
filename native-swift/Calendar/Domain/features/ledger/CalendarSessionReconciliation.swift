import Foundation

extension CalendarController {
    // Lifecycle bridge supplies identities and current values; Sessions remains authoritative.
    public func reconcile(_ intents: [CalendarSessionIntent]) throws {
        let records = reading.records() + (reading.snapshot().active.map { [$0] } ?? [])
        for intent in intents {
            guard let record=records.first(where:{$0.id==intent.sessionID}),
                  let item=ledgerItems(record).first(where:{$0.index==intent.segmentIndex}),
                  item.start==intent.start, record.objective==intent.objective,
                  record.segments?[intent.segmentIndex].end==intent.end, item.elapsed==intent.elapsedMs else {
                throw CalendarFailure.invalid("El tramo de Sesión cambió antes de sincronizar.")
            }
            var fields=item.fields
            guard settings.enabled || fields["calendarEvent"] != nil || fields["calendarPending"] == .bool(true) || fields["calendarAttempt"] != nil else {continue}
            let desired=desiredEvent(item)
            if fields["calendarAccepted"] == .bool(true), let baseline=fields["calendarAttempt"].flatMap({try? eventValue($0)}),sameContent(baseline,desired) {continue}
            if matchesWritten(desired,reference:fields["calendarEvent"]?.object ?? [:]),fields["calendarPending"] != .bool(true) {continue}
            fields.removeValue(forKey:"calendarAccepted")
            fields["calendarPending"] = .bool(true)
            try writeMetadata(item,fields:fields)
        }
        for id in Set(intents.map(\.sessionID)){try updateRecordPending(id)}
        try synchronize()
    }
}
