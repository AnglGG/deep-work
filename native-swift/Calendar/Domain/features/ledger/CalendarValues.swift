import Foundation

extension CalendarValue {
    var string: String? { if case .string(let value) = self { return value }; return nil }
    var object: [String: CalendarValue] { if case .object(let value) = self { return value }; return [:] }
    var array: [CalendarValue] { if case .array(let value) = self { return value }; return [] }
}
func calendarValue<T: Encodable>(_ value: T) throws -> CalendarValue {
    try JSONDecoder().decode(CalendarValue.self, from: JSONEncoder().encode(value))
}
struct CalendarLedgerItem {
    let record: SessionRecord, index: Int?
    let start: String, end: String, elapsed: Double, open: Bool
    var fields: [String: CalendarValue]
    var markerSuffix: String {
        guard let index else{return ""}
        if let data=record.segments?[index].compatibilityPayload,
           let extras=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],extras["legacyMarker"] as? Bool == true {return ""}
        return "/\(index+1)"
    }
    var key: String { record.id + (index.map { "/\($0+1)" } ?? "") }
}
extension CalendarController {
    func ledgerItems(_ record: SessionRecord) -> [CalendarLedgerItem] {
        if let segments = record.segments, !segments.isEmpty {
            return segments.enumerated().compactMap { index, segment in
                guard segment.removed != true else { return nil }
                var fields = segment.calendarSync?.values ?? [:]
                if index == 0, fields["calendarEvent"] == nil { fields["calendarEvent"] = record.calendarSync?.values["calendarEvent"] }
                if fields["calendarTarget"] == nil { fields["calendarTarget"] = record.calendarSync?.values["calendarTarget"] }
                return CalendarLedgerItem(record: record, index: index, start: segment.start,
                    end: segment.end ?? segment.provisionalEnd ?? segment.start, elapsed: segment.elapsedMs, open: segment.end == nil, fields: fields)
            }
        }
        return [CalendarLedgerItem(record: record, index: nil, start: record.startedAt,
            end: record.endedAt ?? record.checkpointAt ?? record.startedAt, elapsed: record.elapsedMs,
            open: record.phase == "running", fields: record.calendarSync?.values ?? [:])]
    }
    func writeMetadata(_ item: CalendarLedgerItem, fields: [String: CalendarValue]) throws {
        try metadata.updateCalendarMetadata(sessionID: item.record.id, segmentIndex: item.index, fields: CalendarSyncFields(fields))
    }
    public func attachPlan(_ plan: PreparedCalendarStart, sessionID: String) throws {
        var fields = metadata.calendarMetadata(sessionID: sessionID, segmentIndex: nil)?.values ?? [:]
        fields["plannedEvent"] = try calendarValue(plan.plannedEvent)
        fields["calendarEvent"] = .object(["separate": .string("true")]); fields["calendarPending"] = .bool(true)
        try metadata.updateCalendarMetadata(sessionID: sessionID, segmentIndex: nil, fields: CalendarSyncFields(fields))
    }
}
