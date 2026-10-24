import Foundation

extension CalendarController {
    func desiredEvent(_ item: CalendarLedgerItem) -> CalendarEvent {
        let reference = item.fields["calendarEvent"]?.object ?? [:]
        let target = item.fields["calendarTarget"]?.string ?? reference["calendarID"]?.string ?? settings.destination
        var event = CalendarEvent(calendarID: target, title: item.record.objective.isEmpty ? "Deep work" : "Deep work · " + item.record.objective,
            start: item.start, end: item.end)
        let suffix = item.index.map { "/\($0+1)" } ?? ""
        event.url = "deepwork://session/" + item.record.id + suffix
        if item.open { event.notes = "En curso" }
        else {
            var lines = ["Minutos efectivos: " + String(format: "%.1f", locale: Locale(identifier: "es_ES"), item.elapsed / 60000)]
            if let index = item.index { lines.append("Tramo: \(index+1)") }
            if let quality = item.record.quality, let text = [1:"Dispersa",2:"A ratos",3:"Profunda"][quality] { lines.append("Valoración: " + text) }
            if item.record.phase == "finished" && item.index == item.record.segments?.lastIndex(where: { $0.removed != true }) {
                lines.append("Sesión: " + String(format: "%.1f", locale: Locale(identifier: "es_ES"), item.record.elapsedMs / 60000) + " min efectivos")
                if let result = item.record.result, !result.isEmpty { lines.append("Resultado: " + result) }
            }
            event.notes = lines.joined(separator: "\n")
        }
        return event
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
        return try? eventValue(value)
    }
    func matchesWritten(_ event: CalendarEvent, reference: [String: CalendarValue]) -> Bool {
        ["Start":event.start,"End":event.end,"Title":event.title,"Notes":event.notes].allSatisfy { key, value in
            guard let written = reference["written" + key]?.string else { return false }
            if key == "Start" || key == "End" { return CalendarDates.parse(written) == CalendarDates.parse(value) }
            return value == written
        }
    }
    func sameContent(_ a: CalendarEvent, _ b: CalendarEvent) -> Bool {
        a.title == b.title && a.notes == b.notes && CalendarDates.parse(a.start) == CalendarDates.parse(b.start) && CalendarDates.parse(a.end) == CalendarDates.parse(b.end)
    }
}
