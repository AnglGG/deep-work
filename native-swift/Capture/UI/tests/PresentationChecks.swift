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
        ("comprar pan", "A la lista | Todoist"), ("comprar pan #budgy", "A la lista | Budgy · Notion Budgy"),
        ("Enviar la factura el viernes", "A la lista, para el viernes | Todoist"), ("renovar el DNI 5/1 1 h 30", "A la lista, para el 5 de enero de 2027 | 1 h 30 · Todoist"),
        ("Llamar a Marta mañana a las 10", "Al calendario, mañana | 10:00 – 11:00"), ("cine hoy a las 23:30", "Al calendario, hoy | 23:30 – 0:30"),
        ("Cumpleaños de Luis el 14 de marzo", "Que no se te olvide, el 14 de marzo de 2027 | cada año, en Recordatorios"),
        ("cena el viernes 14", "A la lista | El 14 no cae en viernes: se queda en el título"),
    ]
    let wrong = table.filter { said($0.0) != $0.1 }.map { "«\($0.0)» → \(said($0.0))" }
    try checks.check("The line says where it goes before saving (\(wrong))", wrong.isEmpty)

    let index = CaptureIndex(fixtureRows)
    func lines(_ text: String) -> [CaptureLine] {
        CapturePresentation.lines(text: text, parse: CaptureParser.parse(text, context: fixtureContext), index: index, projects: fixtureContext.projects)
    }
    try checks.check("Only searching and «#» show rows", lines("/contrato").map(\.title) == ["Revisar contrato"] && lines("/zzz").map(\.title) == ["Sin resultados"]
        && !lines("/zzz")[0].selectable && lines("algo #").map(\.title) == ["Budgy", "CutMax"] && lines("llamar a Ana").isEmpty)
}
