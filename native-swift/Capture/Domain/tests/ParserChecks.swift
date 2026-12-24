import Foundation
@testable import CaptureDomain

let todoist = CaptureDestination(id: "todoist", label: "Todoist", repeats: true)
let bazarNotion = CaptureDestination(id: "notion-bazar", label: "Notion Bazar")
let projects = [CaptureProject(name: "Bazar", destination: bazarNotion), CaptureProject(name: "Bazuca", destination: todoist),
                CaptureProject(name: "Deep Work", destination: todoist), CaptureProject(name: "Universidad", destination: CaptureDestination(id: "notion", label: "Notion"))]

func context(_ now: String = "2026-11-08T09:00:00Z", zone: String = "Europe/Madrid") -> CaptureContext {
    CaptureContext(now: instant(now), calendar: calendar(zone), projects: projects, defaultDestination: todoist)
}

/// One line per result, so the table reads like the behaviour: «block|title|day|time|minutes», «task|title|day|project».
func describe(_ parse: CaptureParse) -> String {
    switch parse.intent {
    case .none: "none"
    case let .search(text): "search|" + text
    case let .createBlock(block): ["block", block.title, block.day, block.time, "\(block.durationMinutes)"].joined(separator: "|")
    case let .createBirthday(birthday): ["birthday", birthday.title, birthday.day].joined(separator: "|")
    case let .createTask(task):
        ["task", task.title, task.day ?? "-", task.project?.name ?? "-"].joined(separator: "|")
    }
}

func parserChecks(_ checks: Checks) throws {
    func table(_ name: String, _ context: CaptureContext, _ rows: [(String, String)]) throws {
        let failures = rows.compactMap { input, expected -> String? in
            let actual = describe(CaptureParser.parse(input, context: context))
            return actual == expected ? nil : "«\(input)» → \(actual) (expected \(expected))"
        }
        if !failures.isEmpty { fputs(failures.joined(separator: "\n") + "\n", stderr) }
        try checks.check("\(name) (\(rows.count) phrases)", failures.isEmpty)
    }
    // Sunday 8 November 2026, 10:00 in Madrid.
    let base = context()
    try table("no date or hour: a task", base, [
        ("comprar 2 cosas", "task|comprar 2 cosas|-|-"),
        ("leer 2 hojas", "task|leer 2 hojas|-|-"),
        ("escribir informe 1 h 30 #Deep-Work", "task|escribir informe 1 h 30|-|Deep Work"),
        ("leer 1 hora y media", "task|leer 1 hora y media|-|-"),
        ("ensayar 30 min", "task|ensayar 30 min|-|-"),
        ("plan #univ", "task|plan|-|Universidad"),
        ("plan #baz", "task|plan #baz|-|-"),
        ("buscar piso", "task|buscar piso|-|-"),
        ("/bazar", "search|bazar"), ("", "none"), ("   ", "none"), ("mañana a las 5 30 min", "none"),
    ])
    try table("with a day: a task with its date", base, [
        ("Enviar la factura el viernes", "task|Enviar la factura|2026-11-13|-"),
        ("comprar pan mañana", "task|comprar pan|2026-11-09|-"),
        ("comprar pan para mañana", "task|comprar pan|2026-11-09|-"),
        ("Revisar contrato hoy 30 min #bazar", "task|Revisar contrato 30 min|2026-11-08|Bazar"),
        ("preparar examen el viernes 2h", "task|preparar examen 2h|2026-11-13|-"),
        ("pasado mañana dentista", "task|dentista|2026-11-10|-"),
        ("como con Ana el jueves", "task|como con Ana|2026-11-12|-"),
        ("el domingo limpiar", "task|limpiar|2026-11-15|-"),
        ("este domingo limpiar", "task|limpiar|2026-11-08|-"),
        ("llamar al banco el lunes que viene", "task|llamar al banco|2026-11-09|-"),
        ("llamar al banco el viernes de la semana que viene", "task|llamar al banco|2026-11-13|-"),
        ("llamar al banco el domingo de la semana que viene", "task|llamar al banco|2026-11-15|-"),
        ("revisar la caldera dentro de 3 días", "task|revisar la caldera|2026-11-11|-"),
        ("revisar la caldera dentro de dos semanas", "task|revisar la caldera|2026-11-22|-"),
        ("entregar práctica 12/11", "task|entregar práctica|2026-11-12|-"),
        ("renovar DNI 5/1", "task|renovar DNI|2027-01-05|-"),
        ("pagar alquiler 1/12/2027", "task|pagar alquiler|2027-12-01|-"),
        ("renovar el seguro el 14 de marzo", "task|renovar el seguro|2027-03-14|-"),
        ("pagar el IBI el día 15", "task|pagar el IBI|2026-11-15|-"),
        ("pagar el IBI el día 5", "task|pagar el IBI|2026-12-05|-"),
        ("cena de empresa el viernes 13", "task|cena de empresa|2026-11-13|-"),
        ("cena de empresa el viernes 25 de diciembre", "task|cena de empresa|2026-12-25|-"),
        ("cena de empresa viernes 25/12", "task|cena de empresa|2026-12-25|-"),
        ("mirar vuelos el 29 de febrero", "task|mirar vuelos|2028-02-29|-"),
        ("proyecto #xyz mañana", "task|proyecto #xyz|2026-11-09|-"),
        ("llamar mañana por la mañana", "task|llamar por la mañana|2026-11-09|-"),
    ])
    try table("with an hour: a block", base, [
        ("Llamar a Marta mañana a las 10", "block|Llamar a Marta|2026-11-09|10:00|60"),
        ("llamar a Ana mañana a las 17:30", "block|llamar a Ana|2026-11-09|17:30|60"),
        ("mañana a las 5 dentista", "block|dentista|2026-11-09|17:00|60"),
        ("dentista a las 4 de la tarde", "block|dentista|2026-11-08|16:00|60"),
        ("dentista el viernes a las 4 de la tarde 30 min", "block|dentista|2026-11-13|16:00|30"),
        ("reunión de 30 min a las 5", "block|reunión|2026-11-08|17:00|30"),
        ("escribir informe a las 5 1h30", "block|escribir informe|2026-11-08|17:00|90"),
        ("leer a las 5 1 hora y media", "block|leer|2026-11-08|17:00|90"),
        ("leer a las 5 1,5 h", "block|leer|2026-11-08|17:00|90"),
        ("repasar a las 5 durante media hora", "block|repasar|2026-11-08|17:00|30"),
        ("examen el 3 de diciembre a las 9:15", "block|examen|2026-12-03|09:15|60"),
        ("llamar a las 5 y media", "block|llamar|2026-11-08|17:30|60"),
        ("llamar a las cinco menos cuarto", "block|llamar|2026-11-08|16:45|60"),
        ("llamar a las 5 y 10", "block|llamar|2026-11-08|17:10|60"),
        ("tren a las 05:40", "block|tren|2026-11-09|05:40|60"),
        ("tren a las 5:40", "block|tren|2026-11-08|17:40|60"),
        ("tren mañana a las 6 de la mañana", "block|tren|2026-11-09|06:00|60"),
        ("vuelo a las 3 de la madrugada", "block|vuelo|2026-11-09|03:00|60"),
        ("cena a las 9 de la noche", "block|cena|2026-11-08|21:00|60"),
        ("clase a las 17h", "block|clase|2026-11-08|17:00|60"),
        ("clase a las 17 horas", "block|clase|2026-11-08|17:00|60"),
        ("clase a las 5pm", "block|clase|2026-11-08|17:00|60"),
        ("comida a la 1", "block|comida|2026-11-08|13:00|60"),
        ("gimnasio mañana por la tarde a las 8", "block|gimnasio|2026-11-09|20:00|60"),
        ("café a las 8:00", "block|café|2026-11-09|08:00|60"),
        ("café a las 10:00", "block|café|2026-11-08|10:00|60"),
        ("café mañana 17:30", "block|café|2026-11-09|17:30|60"),
        ("Standup 10:00-10:30", "block|Standup|2026-11-08|10:00|30"),
        ("estudiar mañana de las 4 a las 6", "block|estudiar|2026-11-09|16:00|120"),
        ("comida mañana de las 11 a la 1", "block|comida|2026-11-09|11:00|120"),
        ("fiesta de las 22 a las 2", "block|fiesta|2026-11-08|22:00|240"),
        ("comer a mediodía", "block|comer|2026-11-08|12:00|60"),
        ("cerrar caja a medianoche", "block|cerrar caja|2026-11-09|00:00|60"),
        ("cerrar caja el viernes a medianoche", "block|cerrar caja|2026-11-14|00:00|60"),
        ("backup a las 12 de la noche", "block|backup|2026-11-09|00:00|60"),
        ("cena de cumpleaños de Marta el sábado a las 21:00", "block|cena de cumpleaños de Marta|2026-11-14|21:00|60"),
    ])
    let rules = [("cada lunes sacar la basura", "sacar la basura", "MO", "2026-11-09"), ("regar los lunes y jueves", "regar", "MO,TH", "2026-11-09"), ("fichar entre semana", "fichar", "MO,TU,WE,TH,FR", "2026-11-09"), ("llamar a casa todos los domingos", "llamar a casa", "SU", "2026-11-08"), ("limpiar cada fin de semana", "limpiar", "SA,SU", "2026-11-08")]
        .map { ($0.0, $0.1, "FREQ=WEEKLY;BYDAY=" + $0.2, $0.3) } + [("cada día tomar la pastilla", "tomar la pastilla", "FREQ=DAILY", "2026-11-08"), ("cambiar el filtro cada 3 meses", "cambiar el filtro", "FREQ=MONTHLY;INTERVAL=3", "2026-11-08"), ("pagar el alquiler cada mes el día 5", "pagar el alquiler", "FREQ=MONTHLY", "2026-12-05"), ("revisar cuentas cada dos semanas desde el viernes", "revisar cuentas", "FREQ=WEEKLY;INTERVAL=2", "2026-11-13"), ("renovar el dominio todos los años el 3 de mayo", "renovar el dominio", "FREQ=YEARLY", "2027-05-03"),
            ("pagar el alquiler cada día 5", "pagar el alquiler", "FREQ=MONTHLY", "2026-12-05"), ("pagar el alquiler el día 5 de cada mes", "pagar el alquiler", "FREQ=MONTHLY", "2026-12-05"), ("cerrar el mes el 31 de cada mes", "cerrar el mes", "FREQ=MONTHLY", "2026-12-31"),
            ("leer cada día 10 páginas", "leer 10 páginas", "FREQ=DAILY", "2026-11-08"), ("correr cada día 5 km", "correr 5 km", "FREQ=DAILY", "2026-11-08"),
            ("sacar la basura cada lunes desde el viernes", "sacar la basura", "FREQ=WEEKLY;BYDAY=MO", "2026-11-16")]
    let wrong = rules.compactMap { text, title, rule, day -> String? in
        guard case let .createTask(task) = CaptureParser.parse(text, context: base).intent, task.title == title, task.repeats == rule, task.day == day else { return "\(text): \(CaptureParser.parse(text, context: base).intent)" }; return nil
    }
    var elsewhere = base; elsewhere.projects = [CaptureProject(name: "Casa", destination: todoist)]
    try checks.check("its day of the month, also with a project behind", { if case let .createTask(task) = CaptureParser.parse("pagar el alquiler cada día 5 #Casa", context: elsewhere).intent { task.title == "pagar el alquiler" && task.repeats == "FREQ=MONTHLY" && task.day == "2026-12-05" && task.project?.name == "Casa" } else { false } }())
    let kept = CaptureParser.parse("pagar cada mes #Bazar", context: base)
    try checks.check("where nothing comes back it stays written, and it is said", kept.notice?.hasPrefix("Notion Bazar no guarda repeticiones") == true && { if case let .createTask(task) = kept.intent { task.title == "pagar cada mes" && task.repeats == nil } else { false } }())
    try checks.check("what repeats is a task that comes back, from its first day on \(wrong)", wrong.isEmpty)
    try table("what runs out some time of a month keeps its words", base, [
        ("el DNI caduca en marzo", "task|el DNI caduca en marzo|2027-03-01|-"), ("el pasaporte caduca en marzo de 2028", "task|el pasaporte caduca en marzo de 2028|2028-03-01|-"),
        ("la garantía vence en noviembre", "task|la garantía vence en noviembre|2026-11-30|-"), ("el seguro del coche se renueva en junio", "task|el seguro del coche se renueva en junio|2027-06-01|-"),
        ("viaje a Roma en marzo", "task|viaje a Roma en marzo|-|-"), ("renovar el DNI el lunes, caduca en marzo", "task|renovar el DNI, caduca en marzo|2026-11-09|-"), ("el DNI caduca el 20 de marzo", "task|el DNI caduca|2027-03-20|-"),
    ])
    try table("birthdays: once a year", base, [
        ("Cumpleaños de Luis el 14 de marzo", "birthday|Cumpleaños de Luis|2027-03-14"),
        ("cumpleaños de Luis el 14 de marzo de 1995", "birthday|cumpleaños de Luis|2027-03-14"),
        ("el cumple de Ana es el 3 de mayo", "birthday|el cumple de Ana|2027-05-03"),
        ("Cumpleaños de Marta mañana", "birthday|Cumpleaños de Marta|2026-11-09"),
        ("Marta cumple 30 años el 20 de noviembre", "birthday|Marta cumple 30 años|2026-11-20"),
        ("aniversario de Ana y Luis el 16 de octubre", "birthday|aniversario de Ana y Luis|2027-10-16"),
        ("cumpleaños de Luis", "task|cumpleaños de Luis|-|-"),
        ("comprar el regalo del cumpleaños de Marta el viernes", "task|comprar el regalo del cumpleaños de Marta|2026-11-13|-"),
    ])
    // What looks like a date and is not, or is not clear, stays exactly as it was written.
    let asWritten = [
        "la reunión del lunes", "resumen del 14 de marzo", "leer las noticias de hoy", "plan de mañana", "reunión por la mañana", "correr esta mañana",
        "llamar a Domingo", "entradas para Viernes Santo", "ver Martes 13", "acta del viernes pasado", "repasar el examen el viernes pasado",
        "ir a la calle 2 de mayo", "comprar 1/2 kilo de harina", "soporte 24/7", "corregir la parte 2/3", "pagar 31/02", "pagar el 31 de febrero",
        "archivar fotos el 3 de mayo de 2020", "ver «Mañana nunca muere»", "leer \"El lunes empieza todo\"", "cambiar la reunión del lunes al viernes",
        "revisar por qué falla el build", "cuánto dediqué a Tienda", "leer 1984",
        "invitar a las 5 personas", "escribir a las 3 empresas", "reunión a las 25:00", "exportar el vídeo 9:16", "leer Juan 3:16", "mapa a escala 1:50",
        "llamar en 10 min", "ver las 24 horas de Le Mans", "subir el vídeo de 10 min", "entregar antes del viernes",
        "quedar el lunes o el martes", "llamar el viernes o mañana", "cita a las 5 o a las 6", "cena el viernes 14",
        "gimnasio cada día 8:00", "leer lunes y miércoles 21:00", "correr los sábados 9:00", "escapada fin de semana", "el primer lunes de cada mes revisar cuentas", "preparar la reunión de los lunes", "cancelar la clase de los jueves", "revisar el gasto de cada mes", "mirar si abre los domingos",
    ]
    try table("not a date, or not clear: as written", base, asWritten.map { ($0, "task|\($0)|-|-") })
    try checks.check("an unclear text lights nothing up and says why", ["cena el viernes 14": "El 14 no cae en viernes", "llamar el viernes o mañana": "Hay más de una fecha",
        "cita a las 5 o a las 6": "Hay más de una hora", "gimnasio cada día 8:00": "Con hora no se repite", "leer lunes y miércoles": "No queda claro cada cuánto se repite"].allSatisfy { text, reason in
            let parse = CaptureParser.parse(text, context: base)
            return parse.understood.isEmpty && parse.notice?.hasPrefix(reason) == true
        })

    // Midnight and time zones: 23:30 UTC is already Monday 00:30 in Madrid and Sunday 18:30 in New York.
    func late(_ zone: String) -> CaptureContext { context("2026-11-08T23:30:00Z", zone: zone) }
    try table("after midnight in Madrid", late("Europe/Madrid"), [
        ("hoy x", "task|x|2026-11-09|-"), ("mañana x", "task|x|2026-11-10|-"), ("x el lunes", "task|x|2026-11-16|-"),
        ("x a las 0:15", "block|x|2026-11-10|00:15|60"), ("x a las 0:45", "block|x|2026-11-09|00:45|60"), ("x a medianoche", "block|x|2026-11-10|00:00|60"),
    ])
    try table("the same instant in New York", late("America/New_York"), [("hoy x", "task|x|2026-11-08|-"), ("x a las 20:00", "block|x|2026-11-08|20:00|60")])
    try table("before midnight", late("UTC"), [("x a las 23:45", "block|x|2026-11-08|23:45|60"), ("x a las 23:00", "block|x|2026-11-09|23:00|60")])
    try table("new year's eve", context("2026-12-31T10:00:00Z"), [
        ("x 5/1", "task|x|2027-01-05|-"), ("x 31/12", "task|x|2026-12-31|-"), ("x mañana", "task|x|2027-01-01|-"),
        ("x el día 1", "task|x|2027-01-01|-"), ("x a medianoche", "block|x|2027-01-01|00:00|60"), ("x el 30 de diciembre", "task|x|2027-12-30|-"),
        ("cumpleaños de Eva el 31 de diciembre", "birthday|cumpleaños de Eva|2026-12-31"),
    ])
    // The night of 28 March 2027 has 23 hours in Madrid and that of 31 October has 25: days still count as days.
    try table("clocks go forward", context("2027-03-27T22:30:00Z"), [
        ("x mañana", "task|x|2027-03-28|-"), ("x pasado mañana a las 9", "block|x|2027-03-29|09:00|60"), ("x dentro de 2 días", "task|x|2027-03-29|-"),
    ])
    try table("clocks go back", context("2027-10-30T22:30:00Z"), [("x mañana", "task|x|2027-11-01|-"), ("x hoy", "task|x|2027-10-31|-")])

    // The field lights up exactly what was read, whatever way the accents were typed.
    func lit(_ text: String) -> [String] { CaptureParser.parse(text, context: base).understood.map { (text as NSString).substring(with: $0) } }
    try checks.check("ranges of what was understood", lit("  Llamar a Marta mañana a las 10 30 min #bazar") == ["mañana", "a las 10", "30 min", "#bazar"]
        && lit("leer man\u{0303}ana el libro") == ["man\u{0303}ana"] && lit("🎁 cumpleaños de José el 14 de marzo") == ["el 14 de marzo"]
        && lit("Enviar la factura el viernes") == ["el viernes"] && lit("comprar pan").isEmpty)

    // An origin that keeps no dates: they stay in the title, and it is said before saving.
    let bare = CaptureProject(name: "Tienda", destination: CaptureDestination(id: "n", label: "Notion Tienda", keepsDates: false))
    func onBare(_ text: String) -> CaptureParse { CaptureParser.parse(text, context: base, project: bare) }
    try checks.check("what an origin cannot keep stays written", describe(onBare("logo el viernes 30 min")) == "task|logo el viernes 30 min|-|Tienda"
        && onBare("logo el viernes").notice == "Notion Tienda no guarda fechas: se queda en el título" && onBare("logo el viernes").understood.isEmpty
        && describe(onBare("logo el viernes a las 10")) == "block|logo|2026-11-13|10:00|60")
    var closed = base; closed.birthdays = false
    try checks.check("without Reminders a birthday is a task with its date, and says so", describe(CaptureParser.parse("cumpleaños de Luis el 14 de marzo", context: closed))
        == "task|cumpleaños de Luis|2027-03-14|-" && CaptureParser.parse("cumpleaños de Luis el 14 de marzo", context: closed).notice != nil)

    let twice = [CaptureProject(name: "Bazar", destination: todoist), CaptureProject(name: "Bazar", destination: bazarNotion)]
    try checks.check("same project name in two sources is ambiguous in either order", [twice, twice.reversed()].allSatisfy { CaptureParser.project("bazar", $0) == nil })
    try checks.check("a typed # wins over the chosen project", CaptureParser.parse("x #bazar", context: base, project: bare).project?.name == "Bazar")
    // The hour comes apart (Claude's «hora»): only what the text says, and nothing in it is taken for an hour.
    let apart = CaptureContext(now: instant("2026-11-08T09:00:00Z"), calendar: calendar("Europe/Madrid"), projects: [bare], defaultDestination: todoist)
    func timed(_ text: String) -> String { CaptureParser.timed(text, context: apart).map { "\($0.title)|\($0.day ?? "-")|\($0.durationMinutes.map(String.init) ?? "-")" } ?? "nil" }
    let said = ["Repasar mañana 30 min", "Revisar anuncios mañana", "logo el viernes #tienda", "exportar el vídeo 9:16", "Dentista a las 17:00"].map(timed)
    try checks.check("with its hour apart, a text gives its name, its day and how long only if it says so (\(said))",
        said == ["Repasar|2026-11-09|30", "Revisar anuncios|2026-11-09|-", "logo|2026-11-13|-", "exportar el vídeo 9:16|-|-", "nil"])
}

func searchChecks(_ checks: Checks) throws {
    let rows = ["Revisar contrato Bazar", "Contrato alquiler", "Revisión de código", "contrato", "Llamar a Ángel", "Bazar: presupuesto"]
        .enumerated().map { CaptureRow(id: "r\($0.offset)", title: $0.element, detail: "Todoist") }
    let index = CaptureIndex(rows)
    try checks.check("exact, prefix, then word match", index.search("contrato").map(\.title) == ["contrato", "Contrato alquiler", "Revisar contrato Bazar"])
    try checks.check("accents and case are ignored", index.search("angel").map(\.title) == ["Llamar a Ángel"])
    try checks.check("all words, any order, by word prefix", index.search("cod rev").map(\.title) == ["Revisión de código"])
    try checks.check("earlier match first", index.search("bazar").map(\.title) == ["Bazar: presupuesto", "Revisar contrato Bazar"])
    try checks.check("substring after word prefix", index.search("ato").map(\.title) == ["contrato", "Contrato alquiler", "Revisar contrato Bazar"])
    try checks.check("empty query has no results", index.search("  ").isEmpty && index.search("zzz").isEmpty)
    try checks.check("limit", index.search("r", limit: 2).count == 2)
    let many = CaptureIndex((0..<5000).map { CaptureRow(id: "\($0)", title: "Tarea número \($0) de Bazar", detail: "Todoist") })
    var times: [TimeInterval] = []
    for query in ["baz", "tarea 49", "numero 4999", "bazar tarea", "x"] {
        let started = Date(); _ = many.search(query); times.append(Date().timeIntervalSince(started))
    }
    let median = times.sorted()[2]
    try checks.check("5000 rows: median search \(Int(median * 1000)) ms under 16 ms", inTime(median, under: 0.016))

    // Tasks, blocks and events together: what is needed first, and a meeting that repeats once.
    let now = instant("2026-11-08T09:00:00Z")
    func block(_ id: String, _ title: String, _ hours: Double, long: Double = 1, series: String = "") -> CaptureRow {
        CaptureRow(id: id, title: title, hours: DateInterval(start: now.addingTimeInterval(hours * 3600), duration: long * 3600), series: series)
    }
    let days = CaptureIndex([block("ayer", "Reunión con Ana", -24), block("pasado", "Reunión de socios", 48), block("ahora", "Reunión larga", -3, long: 4),
        block("mañana", "Prerreunión", 20), block("luego", "Reunión médica", 5), block("antes", "Reunión del máster", -300)]
        + (-20..<20).map { block("d\($0)", "Daily de equipo", Double($0) * 24 + 1, series: "daily") } + (1..<9).map { block("c\($0)", "Curso de inglés", Double($0) * -48, series: "curso") })
    try checks.check("on now, then ahead, then past, the closest first; the middle of a word last",
        days.find("reunion", now: now).map(\.id) == ["ahora", "luego", "pasado", "ayer", "antes", "mañana"])
    try checks.check("a series shows its next day once, and its last when none is left",
        days.find("daily", now: now).map(\.id) == ["d0"] && days.find("ingl", now: now).map(\.id) == ["c1"])
    let late = DateInterval(start: now.addingTimeInterval(-3 * 86400), end: .distantFuture), next = DateInterval(start: now.addingTimeInterval(86400), duration: 3600)
    let mixed = CaptureIndex([
        CaptureRow(id: "hecha", title: "Logo de Estudio", done: true), CaptureRow(id: "proyecto", title: "Guías y frases", project: "Estudio"),
        CaptureRow(id: "pasado", title: "Demo de Estudio", hours: DateInterval(start: now.addingTimeInterval(-7200), duration: 3600)),
        CaptureRow(id: "sin fecha", title: "Escribir a Estudio", project: "Estudio"), CaptureRow(id: "bloque", title: "Presentación de Estudio", hours: next),
        CaptureRow(id: "atrasada", title: "Pagar Estudio", hours: late), CaptureRow(id: "danza", title: "Práctica 4 de Danza", project: "Universidad"),
        CaptureRow(id: "contradanza", title: "Bailar la contradanza", hours: next),
    ])
    try checks.check("«Estudio»: late and ahead, no date, past, done; what only its project says, last",
        mixed.find("Estudio", now: now).map(\.id) == ["atrasada", "bloque", "sin fecha", "pasado", "hecha", "proyecto"])
    try checks.check("«danza» finds the word anywhere in the title, before the middle of another", mixed.find("danza", now: now).map(\.id) == ["danza", "contradanza"])
    try checks.check("a word of the title and one of the project", mixed.find("universidad practica", now: now).map(\.id) == ["danza"])
    let year = (0..<2000).map { block("\($0)", ["Daily de equipo", "Comer con Ana", "Práctica de Danza", "Llamada de ventas"][$0 % 4] + " \($0 % 50)", Double($0 - 700), series: $0 % 4 == 0 ? "s\($0 % 50)" : "") }
    let built = Date(), all = CaptureIndex(year), asked = Date()
    for query in ["d", "da", "dai", "daily 4", "ana", "e"] { _ = all.find(query, now: now, limit: 10) }
    let build = asked.timeIntervalSince(built) * 1000, key = Date().timeIntervalSince(asked) * 1000 / 6
    try checks.check(String(format: "measured, 2000 events: %.1f ms once, then %.1f ms per key", build, key), true)

    // «#» being typed: suggestions for the picker; a tag without spaces names a project with them.
    let combo = projects + [CaptureProject(name: "Tienda + Bazas", destination: bazarNotion, place: "Ambos")]
    try checks.check("bare # suggests every project", CaptureParser.projectSuggestions("algo #", projects: combo)?.count == combo.count)
    try checks.check("#baz suggests by prefix, then by contains", CaptureParser.projectSuggestions("algo #baz", projects: combo)?.map(\.name) == ["Bazar", "Bazuca", "Tienda + Bazas"])
    try checks.check("an exact tag or a finished word suggests nothing", CaptureParser.projectSuggestions("algo #bazar", projects: combo) == nil
        && CaptureParser.projectSuggestions("algo #baz mañana", projects: combo) == nil && CaptureParser.projectSuggestions("algo", projects: combo) == nil)
    let tagged = CaptureParser.parse("logo nuevo #\(combo.last!.tag)", context: CaptureContext(now: instant("2026-11-08T09:00:00Z"),
        calendar: calendar("Europe/Madrid"), projects: combo, defaultDestination: todoist))
    try checks.check("the completed tag finds «Tienda + Bazas» with its place", combo.last!.tag == "TiendaBazas"
        && { if case let .createTask(task) = tagged.intent { task.project?.place == "Ambos" && task.title == "logo nuevo" } else { false } }())
}
