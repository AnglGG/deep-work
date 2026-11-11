import Foundation
import AssistantDomain

final class Checks {
    var values: [[String: Any]] = []
    func expect(_ name: String, _ condition: @autoclosure () throws -> Bool) throws {
        let result = try condition()
        values.append(["name": name, "passed": result])
        if !result { throw NSError(domain: name, code: 1) }
    }
}

let madrid = TimeZone(identifier: "Europe/Madrid")!
func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

/// Sunday 08/11/2026 12:40 in Madrid, with data that must never reach the AI (notes, window titles).
func fixtureInput() -> AssistantInput {
    var input = AssistantInput(now: at("2026-11-08T12:40:00+01:00"), timeZone: madrid)
    input.tasks = [
        AssistantTask(id: "t-practica", title: "Práctica 4", project: "Universidad", source: "Notion", day: "2026-11-08", due: "2026-11-10", estimateMinutes: 120, notes: "NOTA-SECRETA contraseña"),
        AssistantTask(id: "t-diseno", title: "Diseño", project: "Budgy", source: "Notion Budgy", day: "2026-11-09", estimateMinutes: 90),
        AssistantTask(id: "t-atrasada", title: "Factura", project: "Personal", source: "Todoist", day: "2026-11-05", estimateMinutes: 30),
        AssistantTask(id: "t-hecha", title: "Hecha", project: "Personal", source: "Todoist", day: "2026-11-08", done: true,
                      completedAt: at("2026-11-08T11:00:00+01:00")),
        AssistantTask(id: "t-hecha-antes", title: "Hecha antes", project: "Personal", source: "Todoist", day: "2026-11-07", done: true,
                      completedAt: at("2026-11-07T18:00:00+01:00")),
        AssistantTask(id: "t-lejana", title: "Lejana", project: "Personal", source: "Todoist", day: "2026-11-20"),
        AssistantTask(id: "t-bandeja", title: "Llamar al banco", project: "Personal", source: "Todoist", day: nil, postponedCount: 4, notes: "NOTA-SECRETA iban"),
    ]
    input.blocks = [
        AssistantBlock(id: "b-practica", taskID: "t-practica", title: "Práctica 4", start: at("2026-11-08T15:00:00+01:00"), end: at("2026-11-08T17:00:00+01:00"), deep: true, own: true, realMinutes: 100, iphoneMinutes: 15),
        AssistantBlock(id: "b-diseno", taskID: "t-diseno", title: "Diseño", start: at("2026-11-09T09:00:00+01:00"), end: at("2026-11-09T10:30:00+01:00"), deep: true, own: true),
        AssistantBlock(id: "b-ajeno", taskID: "t-diseno", title: "Diseño (Google)", start: at("2026-11-09T18:00:00+01:00"), end: at("2026-11-09T19:00:00+01:00"), deep: false, own: false),
    ]
    input.events = [
        AssistantSlot(id: "e-comida", title: "Comida", start: at("2026-11-09T14:00:00+01:00"), end: at("2026-11-09T15:00:00+01:00")),
        AssistantSlot(id: "e-hoy", title: "Cine", start: at("2026-11-08T20:00:00+01:00"), end: at("2026-11-08T22:00:00+01:00")),
    ]
    input.routines = [AssistantSlot(id: "r-gimnasio", title: "Gimnasio", start: at("2026-11-09T08:00:00+01:00"), end: at("2026-11-09T09:00:00+01:00"))]
    input.deepRealByHour = [AssistantHourMinutes(hour: 9, minutes: 240), AssistantHourMinutes(hour: 16, minutes: 90)]
    input.appIntervals = [
        AssistantAppInterval(device: .mac, app: "Xcode", start: at("2026-11-08T15:00:00+01:00"), end: at("2026-11-08T16:00:00+01:00"), windowTitle: "VENTANA-SECRETA banco.swift"),
        AssistantAppInterval(device: .iphone, app: "Instagram", start: at("2026-11-08T16:00:00+01:00"), end: at("2026-11-08T16:15:00+01:00")),
        AssistantAppInterval(device: .mac, app: "Safari", start: at("2026-11-07T10:00:00+01:00"), end: at("2026-11-07T11:00:00+01:00")),
    ]
    input.threads = [
        AssistantThread(title: "Blockchain", project: "Universidad", first: at("2026-11-07T17:00:00+01:00"), last: at("2026-11-07T18:00:00+01:00"),
                        messages: ["¿Cuánto cuesta en Base?"]),
        AssistantThread(title: "Deep Work · franja de actividad", project: "Deep Work", first: at("2026-11-08T10:00:00+01:00"),
                        last: at("2026-11-08T11:30:00+01:00"), messages: ["Así se lee mejor", "Instálalo"]),
    ]
    input.freeSlots = [
        DateInterval(start: at("2026-11-09T10:30:00+01:00"), end: at("2026-11-09T14:00:00+01:00")),
        DateInterval(start: at("2026-11-30T10:00:00+01:00"), end: at("2026-11-30T12:00:00+01:00")),
    ]
    func period(_ label: String, _ start: String, _ end: String, _ deep: Int) -> AssistantPeriod {
        AssistantPeriod(label: label, start: at(start), end: at(end), deepPlannedMinutes: deep + 60, deepRealMinutes: deep, shallowRealMinutes: 120,
                        tasksDone: 5, iphoneMinutes: 200, projectMinutes: ["Budgy": deep], iphoneByHour: [AssistantHourMinutes(hour: 22, minutes: 40)])
    }
    input.periods = [
        period("Semana 45", "2026-11-02T00:00:00+01:00", "2026-11-09T00:00:00+01:00", 600),
        period("Semana 44", "2026-10-26T00:00:00+01:00", "2026-11-02T00:00:00+01:00", 500),
        period("Semana 43", "2026-10-19T00:00:00+02:00", "2026-10-26T00:00:00+01:00", 400),
        period("Semana 42", "2026-10-12T00:00:00+02:00", "2026-10-19T00:00:00+02:00", 300),
        period("Semana 41", "2026-10-05T00:00:00+02:00", "2026-10-12T00:00:00+02:00", 200),
    ]
    input.notes = [AssistantNote(scope: "Organizador", text: "Plan realista para el día."), AssistantNote(scope: "Vacía", text: "")]
    input.meetings = [
        AssistantMeeting(title: "Daily 08-11-2026", day: "2026-11-08", text: "Próximos pasos: probar la granja."),
        AssistantMeeting(title: "Daily 30-10-2026", day: "2026-10-30", text: "Revisar paywall."),
        AssistantMeeting(title: "Daily vieja", day: "2026-10-20", text: "Fuera de las dos semanas."),
        AssistantMeeting(title: "Programada", day: "2026-11-12", text: "Aún no ha pasado."),
    ]
    return input
}

func object(_ context: AssistantContext) -> [String: Any] {
    try! JSONSerialization.jsonObject(with: Data(context.json().utf8)) as! [String: Any]
}

func keys(_ value: Any?) -> Set<String> {
    (value as? [[String: Any]] ?? []).reduce(into: Set<String>()) { $0.formUnion($1.keys) }
}
