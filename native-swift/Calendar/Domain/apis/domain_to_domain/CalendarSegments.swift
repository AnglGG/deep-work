import Foundation

public struct CalendarSegmentEntry: Equatable, Sendable {
    public let kind: String, plannedKey: String?, source: String?
    public let sessionID: String, index: Int, event: CalendarEvent
    public let completed: Bool
    public let elapsedMs: Double, open: Bool, pending: Bool, accepted: Bool, version: String
}
extension CalendarController {
    public var segments: [CalendarSegmentEntry] { segmentEntries(plans: plans()) }
    public func segmentEntries(plans: [CalendarPlan]) -> [CalendarSegmentEntry] {
        let outcomes = Dictionary(plans.map { ($0.key, $0.outcome == "complete") }, uniquingKeysWith: { a, _ in a })
        let records = reading.records() + (reading.snapshot().active.map { [$0] } ?? [])
        return records.flatMap { record in
            (record.segments ?? []).enumerated().compactMap { index, segment in
                guard segment.removed != true else { return nil }
                let fields = segment.calendarSync?.values ?? [:], parent = record.calendarSync?.values ?? [:]
                let reference = fields["calendarEvent"]?.object ?? [:]
                let target = reference["calendarID"]?.string ?? fields["calendarTarget"]?.string ?? parent["calendarTarget"]?.string ?? settings.destination
                let planned = parent["plannedEvent"].flatMap { try? eventValue($0) }
                let localOnly = target.isEmpty && planned == nil && reference.isEmpty
                guard localOnly || settings.visibleIDs.contains(target) || planned.map({ settings.visibleIDs.contains($0.calendarID) }) == true else { return nil }
                var event = CalendarEvent(eventID: "session:\(record.id):\(index)", calendarID: target,
                    title: record.objective.isEmpty ? "Deep work" : record.objective,
                    start: segment.start, end: segment.end ?? segment.provisionalEnd ?? segment.start)
                let accepted = fields["calendarAccepted"] == .bool(true), pending = fields["calendarPending"] == .bool(true)
                if accepted && !pending && segment.end != nil {
                    event.title = reference["writtenTitle"]?.string ?? event.title
                    event.start = reference["writtenStart"]?.string ?? event.start; event.end = reference["writtenEnd"]?.string ?? event.end
                }
                event.url = "deepwork://session/\(record.id)/\(index+1)"
                let version = String(decoding: try! JSONEncoder().encode([segment.start, segment.end ?? "", String(segment.elapsedMs), record.objective]), as: UTF8.self)
                return CalendarSegmentEntry(kind: record.kind, plannedKey: planned?.planKey, source: record.source, sessionID: record.id, index: index, event: event,
                    completed: planned.flatMap { outcomes[$0.planKey] } == true, elapsedMs: segment.elapsedMs,
                    open: segment.end == nil, pending: pending, accepted: accepted, version: version)
            }
        }
    }
    public func editSegment(_ entry: CalendarSegmentEntry, title: String, start: String, end: String, deleting: Bool = false) throws {
        guard !entry.open else { throw CalendarFailure.invalid("Tramo en curso. Pausa la sesión antes de editarlo.") }
        guard let segmentEditing else { throw CalendarFailure.unavailable("La edición de tramos necesita la conexión transaccional de Sesiones en B3.") }
        if deleting { try segmentEditing.delete(sessionID: entry.sessionID, index: entry.index, expectedVersion: entry.version) }
        else { try segmentEditing.edit(sessionID: entry.sessionID, index: entry.index, title: title, start: start, end: end, expectedVersion: entry.version) }
        undoReceipt = CalendarUndo(before: nil, after: nil, segment: true); refreshSchedule()
    }
}
