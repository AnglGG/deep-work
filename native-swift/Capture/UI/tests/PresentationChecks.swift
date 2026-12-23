import AppKit
@testable import CaptureUI

func presentationChecks(_ checks: Checks) throws {
    func said(_ text: String, _ project: CaptureProject? = nil) -> String {
        let outcome = CapturePresentation.outcome(CaptureParser.parse(text, context: fixtureContext, project: project), context: fixtureContext)
        return [outcome.place, outcome.detail].filter { !$0.isEmpty }.joined(separator: " | ")
    }
    // Sunday 8 November 2026, 10:00.
    let table = [
        ("", "Si pones un día o una hora, va a su sitio."), ("mañana", "Falta el título"),
        ("comprar pan", "A la lista | Todoist"), ("comprar pan #bazar", "A la lista | Bazar · Notion Bazar"),
        ("Enviar la factura el viernes", "A la lista, para el viernes | Todoist"), ("renovar el DNI 5/1 1 h 30", "A la lista, para el 5 de enero de 2027 | Todoist"),
        ("Llamar a Marta mañana a las 10", "Al calendario, mañana | 10:00 – 11:00"), ("cine hoy a las 23:30", "Al calendario, hoy | 23:30 – 0:30"),
        ("Cumpleaños de Luis el 14 de marzo", "Que no se te olvide, el 14 de marzo de 2027 | cada año, en Recordatorios"),
        ("cena el viernes 14", "A la lista | El 14 no cae en viernes: se queda en el título"),
    ]
    let wrong = table.filter { said($0.0) != $0.1 }.map { "«\($0.0)» → \(said($0.0))" }
    try checks.check("The line says where it goes before saving (\(wrong))", wrong.isEmpty)

    let index = CaptureIndex(fixtureRows)
    let today = fixtureContext.calendar.startOfDay(for: fixtureContext.now)
    func block(_ title: String, _ hour: Double, _ length: Double = 1) -> CaptureRow {
        CaptureRow(id: title + "\(hour)", title: title, hours: DateInterval(start: today.addingTimeInterval(hour * 3600), duration: length * 3600))
    }
    let blocks = CaptureIndex([block("Firma del contrato", 33.5), block("Llamar a Ana", 18), block("Llamada de Ana", -5), block("Llamar otra vez", 24 * 46, 24), block("Llamar al taller", -24 * 13 + 9)]
        + (2..<20).map { block("Contrato \($0)", Double($0) * 24) })
    func lines(_ text: String) -> [CaptureLine] {
        CapturePresentation.lines(text: text, parse: CaptureParser.parse(text, context: fixtureContext), index: index, blocks: { blocks }, context: fixtureContext)
    }
    try checks.check("The tasks first, as before; then the blocks with their day and hour (\(lines("/llama").map { $0.title + " | " + $0.detail }))",
        lines("/llama").map { $0.title + " | " + $0.detail } == ["Llamar al banco | Notion · Personal", "Llamar a Ana por el presupuesto | Todoist · Tienda",
            "Preparar llamada con inversores | Notion Bazar · Bazar", "Llamar a Ana | hoy · 18:00", "Llamar otra vez | jue 24 dic · todo el día",
            "Llamada de Ana | ayer · 19:00", "Llamar al taller | lun 26 oct · 9:00"])
    try checks.check("Never more than ten rows", lines("/contrato").count == 10 && lines("/contrato")[0].title == "Revisar contrato")
    try checks.check("Only searching and «#» show rows", lines("/revisar").map(\.title) == ["Revisar contrato"] && lines("/zzz").map(\.title) == ["Sin resultados"]
        && !lines("/zzz")[0].selectable && lines("algo #").map(\.title) == ["Bazar", "Tienda"] && lines("llamar a Ana").isEmpty)
}
