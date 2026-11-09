import AppKit
@testable import CaptureUI

func presentationChecks(_ checks: Checks) throws {
    let index = CaptureIndex(fixtureRows)
    func lines(_ text: String, closeDay: Bool = false) -> [CaptureLine] {
        CapturePresentation.lines(text: text, parse: CaptureParser.parse(text, context: fixtureContext), index: index, closeDayAvailable: closeDay)
    }
    let task = lines("llamar mañana 17:30 #budgy")
    try checks.check("task row first, then results, then ask", task.map(\.title) == ["Crear tarea «llamar»", "Llamar al banco",
        "Llamar a Ana por el presupuesto", "Preguntar a la IA"])
    try checks.check("task row names origin then project", task[0].detail == "Notion Budgy · Budgy")
    try checks.check("results start the Tareas group", task[1].firstResult && !task[2].firstResult)
    let routine = lines("gimnasio cada día 8:00")
    try checks.check("routine row says it stays local", routine.map(\.title) == ["Crear rutina «gimnasio»"] && routine[0].detail == "Rutina local · no va a Google")
    let ask = lines("?cuánto dediqué a Budgy")
    try checks.check("question only asks", ask.count == 1 && ask[0].action == .ask("cuánto dediqué a Budgy"))
    let search = lines("/contrato")
    try checks.check("search lists results and still offers the IA", search.map(\.title) == ["Revisar contrato", "Preguntar a la IA"]
        && search[1].action == .ask("contrato") && search[1].detail == "«contrato»")
    try checks.check("search without results says so", lines("/zzz").map(\.title) == ["Sin resultados", "Preguntar a la IA"] && !lines("/zzz")[0].selectable)
    let problem = lines("meditar cada día")
    try checks.check("missing routine time is a non-selectable row", problem.count == 2 && !problem[0].selectable && problem[1].action == .ask("meditar cada día")
        && problem[0].title == "Falta la hora de la rutina, por ejemplo 8:00")
    try checks.check("empty field: nothing, or «Cerrar el día» when offered", lines("").isEmpty && lines("", closeDay: true).map(\.title) == ["Cerrar el día"])
    try checks.check("typing «cerr» puts «Cerrar el día» first", lines("cerr", closeDay: true).first?.action == .closeDay
        && lines("cerr", closeDay: false).first?.title == "Crear tarea «cerr»")
    try checks.check("«Cerrar el día» only when told", !lines("cerr").contains { $0.action == .closeDay })

    let chips = CapturePresentation.chips(CaptureParser.parse("llamar el viernes a las 17:30 1 h 30 #budgy #xyz", context: fixtureContext).details, context: fixtureContext)
    try checks.check("chips text: \(chips)", chips == ["vie 13 nov", "17:30", "1 h 30", "#Budgy · Notion Budgy", "#xyz no es un proyecto"])
    let routineChips = CapturePresentation.chips(CaptureParser.parse("leer lunes y miércoles 21:00", context: fixtureContext).details, context: fixtureContext)
    try checks.check("routine chips: \(routineChips)", routineChips == ["Lunes y miércoles", "21:00", "30 min por defecto"])
    try checks.check("day names", CapturePresentation.day("2026-11-08", context: fixtureContext) == "Hoy"
        && CapturePresentation.day("2026-11-09", context: fixtureContext) == "Mañana"
        && CapturePresentation.day("2027-01-05", context: fixtureContext) == "mar 5 ene 2027")
    try checks.check("recurrence names", CapturePresentation.recurrence(.weekdays([6])) == "Los sábados"
        && CapturePresentation.recurrence(.weekdays([1, 3, 5])) == "Lunes, miércoles y viernes"
        && CapturePresentation.recurrence(.weekdays([1, 2, 3, 4, 5])) == "Entre semana" && CapturePresentation.recurrence(.everyDays(3)) == "Cada 3 días")
    try checks.check("durations", CapturePresentation.duration(45) == "45 min" && CapturePresentation.duration(120) == "2 h")
}
