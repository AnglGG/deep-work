import Foundation
@testable import CaptureDomain

let todoist = CaptureDestination(id: "todoist", label: "Todoist")
let budgyNotion = CaptureDestination(id: "notion-budgy", label: "Notion Budgy")
let projects = [CaptureProject(name: "Budgy", destination: budgyNotion), CaptureProject(name: "Budget", destination: todoist),
                CaptureProject(name: "Deep Work", destination: todoist), CaptureProject(name: "Universidad", destination: CaptureDestination(id: "notion", label: "Notion"))]

func context(_ now: String = "2026-11-08T09:00:00Z", zone: String = "Europe/Madrid") -> CaptureContext {
    CaptureContext(now: instant(now), calendar: calendar(zone), projects: projects, defaultDestination: todoist)
}

/// One line per result, so the table reads like the behaviour.
func describe(_ parse: CaptureParse) -> String {
    switch parse.intent {
    case .none: return "none|" + (parse.problem ?? "-")
    case let .search(text): return "search|" + text
    case let .createBlock(block): return ["block", block.title, block.day ?? "-", block.time ?? "-", "\(block.durationMinutes)", block.allDay ? "allDay" : "timed"].joined(separator: "|")
    case let .createTask(task):
        return ["task", task.title, task.destination.id, task.day ?? "-", task.time ?? "-", task.durationMinutes.map(String.init) ?? "-",
                task.project?.name ?? "-"].joined(separator: "|")
    case let .createRoutine(draft):
        let recurrence: String
        switch draft.recurrence {
        case .daily: recurrence = "daily"
        case let .weekdays(days): recurrence = "w" + days.sorted().map(String.init).joined(separator: ",")
        case let .everyDays(n): recurrence = "every\(n)"
        }
        return ["routine", draft.title, recurrence, String(format: "%02d:%02d", draft.startMinutes / 60, draft.startMinutes % 60),
                String(draft.durationMinutes), draft.firstDay].joined(separator: "|")
    }
}

func parserChecks(_ checks: Checks) throws {
    // Sunday 8 November 2026, 10:00 in Madrid.
    let table: [(String, String)] = [
        ("llamar a Ana mañana a las 17:30", "task|llamar a Ana|todoist|2026-11-09|17:30|-|-"),
        ("Revisar contrato hoy 30 min #budgy", "task|Revisar contrato|notion-budgy|2026-11-08|-|30|Budgy"),
        ("preparar examen el viernes 2h", "task|preparar examen|todoist|2026-11-13|-|120|-"),
        ("entregar práctica 12/11", "task|entregar práctica|todoist|2026-11-12|-|-|-"),
        ("renovar DNI 5/1", "task|renovar DNI|todoist|2027-01-05|-|-|-"),
        ("pagar alquiler 1/12/2027", "task|pagar alquiler|todoist|2027-12-01|-|-|-"),
        ("pagar 31/02", "task|pagar 31/02|todoist|-|-|-|-"),
        ("examen el 3 de diciembre a las 9:15", "task|examen|todoist|2026-12-03|09:15|-|-"),
        ("escribir informe 1 h 30 #Deep-Work", "task|escribir informe|todoist|-|-|90|Deep Work"),
        ("escribir informe 1h30", "task|escribir informe|todoist|-|-|90|-"),
        ("leer 1 hora y media", "task|leer|todoist|-|-|90|-"),
        ("leer 1,5 h", "task|leer|todoist|-|-|90|-"),
        ("repasar durante media hora", "task|repasar|todoist|-|-|30|-"),
        ("llamar a las 5 de la tarde", "task|llamar|todoist|2026-11-08|17:00|-|-"),
        ("llamar a las 5 y media", "task|llamar|todoist|2026-11-09|05:30|-|-"),
        ("café a las 8:00", "task|café|todoist|2026-11-09|08:00|-|-"),
        ("café a las 10:00", "task|café|todoist|2026-11-08|10:00|-|-"),
        ("cerrar caja a medianoche", "task|cerrar caja|todoist|2026-11-09|00:00|-|-"),
        ("cerrar caja el viernes a medianoche", "task|cerrar caja|todoist|2026-11-14|00:00|-|-"),
        ("backup a las 12 de la noche", "task|backup|todoist|2026-11-09|00:00|-|-"),
        ("comer a mediodía", "task|comer|todoist|2026-11-08|12:00|-|-"),
        ("reunión a las 25:00", "task|reunión a las 25:00|todoist|-|-|-|-"),
        ("comprar 2 cosas", "task|comprar 2 cosas|todoist|-|-|-|-"),
        ("leer 2 hojas", "task|leer 2 hojas|todoist|-|-|-|-"),
        ("el domingo limpiar", "task|limpiar|todoist|2026-11-15|-|-|-"),
        ("este domingo limpiar", "task|limpiar|todoist|2026-11-08|-|-|-"),
        ("pasado mañana dentista", "task|dentista|todoist|2026-11-10|-|-|-"),
        ("comprar pan para mañana", "task|comprar pan|todoist|2026-11-09|-|-|-"),
        ("reunión por la mañana", "task|reunión por la mañana|todoist|-|-|-|-"),
        ("llamar mañana por la mañana", "task|llamar por la mañana|todoist|2026-11-09|-|-|-"),
        ("como con Ana el jueves", "task|como con Ana|todoist|2026-11-12|-|-|-"),
        ("revisar por qué falla el build", "task|revisar por qué falla el build|todoist|-|-|-|-"),
        ("plan #bud", "task|plan #bud|todoist|-|-|-|-"),
        ("plan #univ", "task|plan|notion|-|-|-|Universidad"),
        ("proyecto #xyz mañana", "task|proyecto #xyz|todoist|2026-11-09|-|-|-"),
        ("gimnasio cada día 8:00", "routine|gimnasio|daily|08:00|30|2026-11-08"),
        ("leer lunes y miércoles 21:00 30 min", "routine|leer|w1,3|21:00|30|2026-11-08"),
        ("regar plantas cada 3 días a las 19:00 10 min", "routine|regar plantas|every3|19:00|10|2026-11-08"),
        ("regar plantas cada dos días 19:00", "routine|regar plantas|every2|19:00|30|2026-11-08"),
        ("correr los sábados 9:00 1 h", "routine|correr|w6|09:00|60|2026-11-08"),
        ("estudiar entre semana a las 18:00", "routine|estudiar|w1,2,3,4,5|18:00|30|2026-11-08"),
        ("leer el viernes y el sábado 22:00", "routine|leer|w5,6|22:00|30|2026-11-08"),
        ("yoga cada día desde mañana 7:30 #budgy", "routine|yoga|daily|07:30|30|2026-11-09"),
        ("meditar cada día", "none|Falta la hora de la rutina, por ejemplo 8:00"),
        ("cada día 8:00", "none|Falta el nombre de la rutina"),
        ("mañana 30 min", "none|Falta el título de la tarea"),
        ("cuánto dediqué a CutMax", "task|cuánto dediqué a CutMax|todoist|-|-|-|-"),
        ("/budgy", "search|budgy"),
        ("buscar factura", "search|factura"),
        ("", "none|-"),
        ("   ", "none|-"),
    ]
    let base = context()
    var failures: [String] = []
    for (input, expected) in table {
        let actual = describe(CaptureParser.parse(input, context: base))
        if actual != expected { failures.append("«\(input)» → \(actual) (expected \(expected))") }
    }
    if !failures.isEmpty { fputs(failures.joined(separator: "\n") + "\n", stderr) }
    try checks.check("phrase table (\(table.count) phrases)", failures.isEmpty)

    // Time zones and midnight: 23:30 UTC is already Monday 00:30 in Madrid and Sunday 18:30 in New York.
    let zones: [(String, String, String)] = [
        ("Europe/Madrid", "hoy x", "task|x|todoist|2026-11-09|-|-|-"),
        ("Europe/Madrid", "mañana x", "task|x|todoist|2026-11-10|-|-|-"),
        ("Europe/Madrid", "x a las 0:15", "task|x|todoist|2026-11-10|00:15|-|-"),
        ("Europe/Madrid", "x a las 0:45", "task|x|todoist|2026-11-09|00:45|-|-"),
        ("Europe/Madrid", "x a medianoche", "task|x|todoist|2026-11-10|00:00|-|-"),
        ("Europe/Madrid", "x el lunes", "task|x|todoist|2026-11-16|-|-|-"),
        ("America/New_York", "hoy x", "task|x|todoist|2026-11-08|-|-|-"),
        ("America/New_York", "x a las 20:00", "task|x|todoist|2026-11-08|20:00|-|-"),
        ("UTC", "x a las 23:45", "task|x|todoist|2026-11-08|23:45|-|-"),
        ("UTC", "x a las 23:00", "task|x|todoist|2026-11-09|23:00|-|-"),
        ("Europe/Madrid", "gimnasio cada día 8:00", "routine|gimnasio|daily|08:00|30|2026-11-09"),
    ]
    for (zone, input, expected) in zones {
        let actual = describe(CaptureParser.parse(input, context: context("2026-11-08T23:30:00Z", zone: zone)))
        try checks.check("\(zone): «\(input)» → \(actual)", actual == expected)
    }
    // New year: «5/1» on 31 December is next year; «31/12» is today.
    try checks.check("date without year rolls to next year only when past",
        describe(CaptureParser.parse("x 5/1", context: context("2026-12-31T10:00:00Z"))) == "task|x|todoist|2027-01-05|-|-|-"
        && describe(CaptureParser.parse("x 31/12", context: context("2026-12-31T10:00:00Z"))) == "task|x|todoist|2026-12-31|-|-|-")

    // Details for the chips, in reading order; routines drop the project and mark the assumed duration.
    let detailed = CaptureParser.parse("#budgy llamar a Ana mañana a las 17:30 30 min", context: base)
    try checks.check("details follow the text order", detailed.details == [.project(projects[0]), .day("2026-11-09"), .time("17:30"), .duration(30, assumed: false)])
    let routine = CaptureParser.parse("gimnasio cada día 8:00 #budgy", context: base)
    try checks.check("routine details", routine.details == [.recurrence(.daily), .time("08:00"), .duration(30, assumed: true)])
    let unknown = CaptureParser.parse("plan #bud", context: base)
    try checks.check("ambiguous project is reported", unknown.details == [.unknownProject("bud")])
    let twice = [CaptureProject(name: "Budgy", destination: todoist), CaptureProject(name: "Budgy", destination: budgyNotion)]
    try checks.check("same project name in two sources is ambiguous in either order",
        [twice, twice.reversed()].allSatisfy { CaptureParser.project("budgy", $0) == nil })
    let timed = CaptureParser.parse("café a las 8:00", context: base)
    try checks.check("resolved day leads the chips", timed.details == [.day("2026-11-09"), .time("08:00")])
    try checks.check("decomposed accents are read like composed ones",
        describe(CaptureParser.parse("leer man\u{0303}ana", context: base)) == "task|leer|todoist|2026-11-09|-|-|-")
}

func searchChecks(_ checks: Checks) throws {
    let rows = ["Revisar contrato Budgy", "Contrato alquiler", "Revisión de código", "contrato", "Llamar a Ángel", "Budgy: presupuesto"]
        .enumerated().map { CaptureRow(id: "r\($0.offset)", title: $0.element, detail: "Todoist") }
    let index = CaptureIndex(rows)
    try checks.check("exact, prefix, then word match", index.search("contrato").map(\.title) == ["contrato", "Contrato alquiler", "Revisar contrato Budgy"])
    try checks.check("accents and case are ignored", index.search("angel").map(\.title) == ["Llamar a Ángel"])
    try checks.check("all words, any order, by word prefix", index.search("cod rev").map(\.title) == ["Revisión de código"])
    try checks.check("earlier match first", index.search("budgy").map(\.title) == ["Budgy: presupuesto", "Revisar contrato Budgy"])
    try checks.check("substring after word prefix", index.search("ato").map(\.title) == ["contrato", "Contrato alquiler", "Revisar contrato Budgy"])
    try checks.check("empty query has no results", index.search("  ").isEmpty && index.search("zzz").isEmpty)
    try checks.check("limit", index.search("r", limit: 2).count == 2)
    let many = CaptureIndex((0..<5000).map { CaptureRow(id: "\($0)", title: "Tarea número \($0) de Budgy", detail: "Todoist") })
    var times: [TimeInterval] = []
    for query in ["bud", "tarea 49", "numero 4999", "budgy tarea", "x"] {
        let started = Date(); _ = many.search(query); times.append(Date().timeIntervalSince(started))
    }
    let median = times.sorted()[2]
    try checks.check("5000 rows: median search \(Int(median * 1000)) ms under 16 ms", median < 0.016)

    // Block creation syntax («bloque ...»): explicit prefix never collides with tasks or routines.
    let bCal = Calendar(identifier: .gregorian)
    let bNow = bCal.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 9, minute: 0))!
    let bCtx = CaptureContext(now: bNow, calendar: bCal, projects: [], defaultDestination: CaptureDestination(id: "todoist", label: "Todoist"))
    let b1 = CaptureParser.parse("bloque Revisar PR mañana 10:00 1h30", context: bCtx)
    try checks.check("bloque parses title, day, time and duration",
        b1.intent == .createBlock(CaptureBlock(title: "Revisar PR", day: "2026-11-17", time: "10:00", durationMinutes: 90, allDay: false)))
    let b2 = CaptureParser.parse("bloque Standup 10:00-10:30", context: bCtx)
    try checks.check("bloque parses explicit start-end range",
        b2.intent == .createBlock(CaptureBlock(title: "Standup", day: "2026-11-16", time: "10:00", durationMinutes: 30, allDay: false)))
    let b3 = CaptureParser.parse("bloque Conferencia mañana todo el día", context: bCtx)
    try checks.check("bloque parses all-day block",
        b3.intent == .createBlock(CaptureBlock(title: "Conferencia", day: "2026-11-17", time: nil, durationMinutes: 1440, allDay: true)))
    let b4 = CaptureParser.parse("bloque Deep work", context: bCtx)
    try checks.check("bloque without time defaults to 60 min",
        b4.intent == .createBlock(CaptureBlock(title: "Deep work", day: nil, time: nil, durationMinutes: 60, allDay: false)))

    // «#» being typed: suggestions for the picker; a tag without spaces names a project with them.
    let combo = projects + [CaptureProject(name: "CutMax + Budky", destination: budgyNotion, place: "Ambos")]
    try checks.check("bare # suggests every project", CaptureParser.projectSuggestions("algo #", projects: combo)?.count == combo.count)
    try checks.check("#bud suggests by prefix, then by contains", CaptureParser.projectSuggestions("algo #bud", projects: combo)?.map(\.name) == ["Budgy", "Budget", "CutMax + Budky"])
    try checks.check("an exact tag or a finished word suggests nothing", CaptureParser.projectSuggestions("algo #budgy", projects: combo) == nil
        && CaptureParser.projectSuggestions("algo #bud mañana", projects: combo) == nil && CaptureParser.projectSuggestions("algo", projects: combo) == nil)
    let tagged = CaptureParser.parse("logo nuevo #\(combo.last!.tag)", context: CaptureContext(now: instant("2026-11-08T09:00:00Z"),
        calendar: calendar("Europe/Madrid"), projects: combo, defaultDestination: todoist))
    try checks.check("the completed tag finds «CutMax + Budky» with its place", combo.last!.tag == "CutMaxBudky"
        && { if case let .createTask(task) = tagged.intent { task.project?.place == "Ambos" && task.title == "logo nuevo" } else { false } }())
}
