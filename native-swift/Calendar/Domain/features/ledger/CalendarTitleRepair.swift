import Foundation

extension CalendarController {
    func repairShallowTitle(_ item: CalendarLedgerItem) throws {
        guard settings.enabled, item.record.kind == "shallow", item.record.phase == "finished",
              item.fields["calendarConflict"] == nil, item.fields["calendarAccepted"] != .bool(true),
              plannedEvent(item) == nil else { return }
        let previous = item.fields["calendarEvent"]?.object ?? [:]
        let oldTitle = item.record.objective.isEmpty ? "Deep work" : "Deep work · " + item.record.objective
        guard previous["writtenTitle"]?.string == oldTitle else { return }
        let desired = desiredEvent(item)
        guard let current = try findLedgerEvent(item, desired: desired), current.ownedWithoutGuests,
              current.url == desired.url, [oldTitle, desired.title].contains(current.title) else { return }
        var baseline = current; baseline.title = oldTitle
        guard matchesWritten(baseline, reference: previous) else { return }
        // Change only the title; deleted or externally edited events are never recreated or overwritten.
        var corrected = current; corrected.title = desired.title
        var fields = item.fields
        fields["calendarAttempt"] = try calendarValue(corrected)
        try writeMetadata(item, fields: fields)
        let saved = current.title == corrected.title ? current : try service.save(corrected, replacing: current)
        fields["calendarEvent"] = reference(saved, separate: previous["separate"]?.string == "true")
        fields.removeValue(forKey: "calendarAttempt")
        try writeMetadata(item, fields: fields)
    }
}
