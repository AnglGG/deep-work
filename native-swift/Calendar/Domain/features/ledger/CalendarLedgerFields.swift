import Foundation

extension CalendarController {
    func desiredEvent(_ item: CalendarLedgerItem) -> CalendarEvent {
        let reference = item.fields["calendarEvent"]?.object ?? [:]
        // Noted when it had another id, it is the same calendar.
        let target = service.current(item.fields["calendarTarget"]?.string ?? reference["calendarID"]?.string ?? settings.destination)
        let prefix = item.record.kind == "shallow" ? "Trabajo superficial" : "Deep work"
        var event = CalendarEvent(calendarID: target, title: item.record.objective.isEmpty ? prefix : prefix + " · " + item.record.objective,
            start: item.start, end: item.end)
        let suffix = item.markerSuffix
        event.url = "deepwork://session/" + item.record.id + suffix
        if item.open { event.notes = "En curso" }
        else {
            var lines = ["Minutos efectivos: " + String(format: "%.1f", locale: Locale(identifier: "es_ES"), item.elapsed / 60000)]
            if let index = item.index { lines.append("Tramo: \(index+1)") }
            if let quality = item.record.quality, let text = [1:"Dispersa",2:"A ratos",3:"Profunda"][quality] { lines.append("Valoración: " + text) }
            if item.record.phase == "finished" && item.index == item.record.segments?.lastIndex(where: { $0.removed != true }) {
                lines.append("Sesión: " + String(format: "%.1f", locale: Locale(identifier: "es_ES"), item.record.elapsedMs / 60000) + " min efectivos")
                if let result = Self.calendarResult(item.record.result) { lines.append("Resultado: " + result) }
            }
            event.notes = lines.joined(separator: "\n")
        }
        return event
    }
    /// The session's own note for the event. The T3 closing summary (after its mark) stays in Deep Work only.
    public static let t3SummaryMark = "— Resumen de T3 —"
    public static func calendarResult(_ note: String?) -> String? {
        guard let note else { return nil }
        let own = note.components(separatedBy: t3SummaryMark)[0].trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? nil : own
    }
    func reference(_ event: CalendarEvent, separate: Bool) -> CalendarValue {
        .object(["eventID": .string(event.eventID), "externalID": .string(event.externalID), "calendarID": .string(event.calendarID),
            "occurrenceKey": .string(event.occurrenceKey), "originalStart": .string(event.originalStart),
            "writtenStart": .string(event.start), "writtenEnd": .string(event.end), "writtenTitle": .string(event.title),
            "writtenNotes": .string(event.notes), "separate": .string(separate ? "true" : "false")])
    }
    func plannedEvent(_ item: CalendarLedgerItem) -> CalendarEvent? {
        guard item.index == nil || item.index == 0,
              item.fields["calendarEvent"]?.object["separate"]?.string != "true",
              let value = item.record.calendarSync?.values["plannedEvent"] else { return nil }
        guard var plan = try? eventValue(value) else { return nil }
        plan.calendarID = service.current(plan.calendarID)
        return plan
    }
    func matchesWritten(_ event: CalendarEvent, reference: [String: CalendarValue]) -> Bool {
        ["Start":event.start,"End":event.end,"Title":event.title,"Notes":event.notes].allSatisfy { key, value in
            guard let written = reference["written" + key]?.string else { return false }
            if key == "Start" || key == "End" { return CalendarDates.same(written,value) }
            return value == written
        }
    }
    func sameContent(_ a: CalendarEvent, _ b: CalendarEvent) -> Bool {
        a.title == b.title && a.notes == b.notes && CalendarDates.same(a.start,b.start) && CalendarDates.same(a.end,b.end)
    }
}
