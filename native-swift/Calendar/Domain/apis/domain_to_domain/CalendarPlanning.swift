import Foundation

public struct CalendarPlan: Sendable {
    public let key: String, event: CalendarEvent, current: CalendarEvent?
    public let priority: Bool, expectation: String, outcome: String?
    public let elapsedMs: Double, changedExternally: Bool
    public let isOpen: Bool
}
extension CalendarController {
    public func updatePlan(_ event: CalendarEvent, priority: Bool? = nil, expectation: String? = nil,
                           outcome: String? = nil, clearOutcome: Bool = false, kind: String? = nil) throws {
        guard CalendarDates.valid(event), !event.isSegment else { throw CalendarFailure.invalid("Este bloque no permite registrar un resultado.") }
        guard outcome == nil || ["complete", "partial", "missed"].contains(outcome!) else { throw CalendarFailure.invalid("Elige Completado, Parcial o No hecho.") }
        guard expectation == nil || expectation!.trimmingCharacters(in: .whitespacesAndNewlines).count <= 180 else {
            throw CalendarFailure.invalid("Describe el resultado en un máximo de 180 caracteres.")
        }
        var plans = settings.plans, value = plans[event.planKey]?.object ?? [:]
        if value["event"] == nil { value["event"] = try stored(event) }
        if let priority { value["priority"] = .bool(priority) }
        if let expectation { value["expectation"] = .string(expectation.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if outcome != nil || clearOutcome {
            value["outcome"] = outcome.map(StoredValue.string) ?? .null
            value["reviewedAt"] = .string(CalendarDates.text(clock()))
        }
        plans[event.planKey] = .object(value)
        var patch: [String: StoredValue] = ["calendarPlans": .object(plans)]
        if let kind {
            guard ["deep","shallow","personal","hidden"].contains(kind), !isSessionActive else { throw CalendarFailure.invalid("No se puede cambiar este tipo durante una sesión.") }
            var overrides = settings.overrides; overrides[overrideKey(event)] = kind
            patch["calendarOverrides"] = .object(overrides.mapValues(StoredValue.string))
        }
        try persist(SettingsPatch(patch))
    }
    public func plans(in range: CalendarRange? = nil) -> [CalendarPlan] {
        let range = range ?? self.range
        let currentEvents = Dictionary(schedule.events.filter { !$0.isSegment && CalendarDates.valid($0) }.map { ($0.planKey, $0) }, uniquingKeysWith: { a,_ in a })
        var events = currentEvents
        func presentation(_ original: CalendarEvent) -> CalendarEvent {
            guard let start = CalendarDates.parse(original.start), let end = CalendarDates.parse(original.end) else { return original }
            return end > range.start && start < range.end ? original : (currentEvents[original.planKey] ?? original)
        }
        for value in settings.plans.values {
            if let raw = value.object["event"], let event = try? decoded(raw, as: CalendarEvent.self) { events[event.planKey] = presentation(event) }
        }
        let records = reading.records() + (reading.snapshot().active.map { [$0] } ?? [])
        var elapsed: [String: Double] = [:]
        var finished = Set<String>(), open = Set<String>()
        let snapshot = reading.snapshot()
        for record in records.reversed() {
            guard let event = PlannedEvents.event(record) else { continue }
            if elapsed[event.planKey] == nil && settings.plans[event.planKey]?.object["event"] == nil { events[event.planKey] = presentation(event) }
            elapsed[event.planKey, default: 0] += record.id == snapshot.active?.id ? snapshot.elapsedMs : record.elapsedMs
            if record.phase == "finished" { finished.insert(event.planKey) } else { open.insert(event.planKey) }
        }
        return events.values.compactMap { event in
            guard CalendarDates.valid(event), settings.visibleIDs.contains(event.calendarID), workKind(event) != "hidden",
                  let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > range.start, start < range.end else { return nil }
            let value = settings.plans[event.planKey]?.object ?? [:]
            let current = currentEvents[event.planKey]
            let changed = current.map { [$0.title, $0.start, $0.end] != [event.title, event.start, event.end] } ?? false
            return CalendarPlan(key: event.planKey, event: event, current: current, priority: value["priority"] == .bool(true),
                expectation: value["expectation"]?.string ?? "", outcome: (value["reviewedAt"] != nil || value["outcome"]?.string != nil) ? value["outcome"]?.string : (finished.contains(event.planKey) && !open.contains(event.planKey) ? "complete" : nil),
                elapsedMs: elapsed[event.planKey] ?? 0, changedExternally: changed, isOpen: open.contains(event.planKey))
        }.sorted { $0.event.start < $1.event.start }
    }
    public var priorityProgress: (completed: Int, total: Int) {
        priorityProgress(in: plans())
    }
    public func priorityProgress(in plans: [CalendarPlan]) -> (completed: Int, total: Int) {
        let priorities = plans.filter { $0.priority && !["personal", "hidden"].contains(workKind($0.event)) }
        return (priorities.filter { $0.outcome == "complete" }.count, priorities.count)
    }
}
func eventValue(_ value: CalendarValue) throws -> CalendarEvent {
    try JSONDecoder().decode(CalendarEvent.self, from: JSONEncoder().encode(value))
}

/// The block a session worked (`plannedEvent` in its calendar metadata). Every render and every session change
/// asks for it on each record of the history: it is decoded once per stored value.
public enum PlannedEvents {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var decoded: [String: (raw: CalendarValue, event: CalendarEvent?)] = [:]
    public static func event(_ record: SessionRecord) -> CalendarEvent? {
        guard let raw = record.calendarSync?.values["plannedEvent"] else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let known = decoded[record.id], known.raw == raw { return known.event }
        let event = try? eventValue(raw)
        if decoded.count >= 4096 { decoded.removeAll(keepingCapacity: true) }
        decoded[record.id] = (raw, event)
        return event
    }
}
