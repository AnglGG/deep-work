import Foundation

extension ActiveSessions {
    func calendarMetadata(sessionID: String, segmentIndex: Int?) -> CalendarSyncFields? {
        guard let record = active?.id == sessionID ? active : saved.first(where: { $0.id == sessionID }) else { return nil }
        guard let index = segmentIndex else { return record.calendarSync }
        guard let segments = record.segments, segments.indices.contains(index) else { return nil }
        return segments[index].calendarSync
    }
    func updateCalendarMetadata(sessionID: String, segmentIndex: Int?, fields: CalendarSyncFields) throws {
        guard Set(fields.values.keys).isSubset(of: CalendarSyncFields.keys) else { throw SessionFailure.invalidConfiguration }
        guard var record = active?.id == sessionID ? active : saved.first(where: { $0.id == sessionID })
        else { throw SessionFailure.invalidTransition }
        if let index = segmentIndex {
            guard let segments = record.segments, segments.indices.contains(index) else { throw SessionFailure.invalidTransition }
            record.segments?[index].calendarSync = fields
        } else { record.calendarSync = fields }
        try transaction {
            if active?.id == sessionID { active = record }
            else if let index = saved.firstIndex(where: { $0.id == sessionID }) { saved[index] = record }
        }
    }
}
