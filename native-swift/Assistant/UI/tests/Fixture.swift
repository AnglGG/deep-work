import AppKit
import AssistantDomain
@testable import AssistantUI

final class Checks {
    var values: [[String: Any]] = []
    func expect(_ name: String, _ condition: @autoclosure () throws -> Bool, _ detail: @autoclosure () -> String = "") throws {
        let result = try condition()
        values.append(["name": name, "passed": result])
        if !result { throw NSError(domain: name + (detail().isEmpty ? "" : " — " + detail()), code: 1) }
    }
}

let madrid = TimeZone(identifier: "Europe/Madrid")!
func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
let now = at("2026-11-08T12:40:00+01:00")

/// Sunday 08/11/2026 12:40 in Madrid. Notes and window titles must never reach the AI.
func fixtureInput() -> AssistantInput {
    var input = AssistantInput(now: now, timeZone: madrid)
    input.tasks = [
        AssistantTask(id: "t-practica", title: "Práctica 4", project: "Universidad", source: "Notion", day: "2026-11-08",
                      due: "2026-11-10", estimateMinutes: 120, notes: "NOTA-SECRETA contraseña"),
        AssistantTask(id: "t-diseno", title: "Diseño", project: "Budgy", source: "Notion Budgy", day: "2026-11-09", estimateMinutes: 90),
        AssistantTask(id: "t-factura", title: "Factura de la luz", project: "Personal", source: "Todoist", day: "2026-11-05", estimateMinutes: 30),
        AssistantTask(id: "t-memoria", title: "Memoria TFG", project: "Universidad", source: "Notion", day: "2026-11-08", due: "2026-11-08"),
        AssistantTask(id: "t-correo", title: "Responder a Lucía", project: "Personal", source: "Todoist", day: "2026-11-08"),
        AssistantTask(id: "t-compra", title: "Comprar regalo", project: "Personal", source: "Todoist", day: "2026-11-08"),
        AssistantTask(id: "t-banco", title: "Llamar al banco", project: "Personal", source: "Todoist", day: nil, postponedCount: 4,
                      notes: "NOTA-SECRETA iban"),
        AssistantTask(id: "t-viaje", title: "Planificar viaje", project: "Personal", source: "Notion", day: nil, postponedCount: 1),
    ]
    input.blocks = [
        AssistantBlock(id: "b-practica", taskID: "t-practica", title: "Práctica 4", start: at("2026-11-08T15:00:00+01:00"),
                       end: at("2026-11-08T17:00:00+01:00"), deep: true, own: true, realMinutes: 100, iphoneMinutes: 15),
        AssistantBlock(id: "b-correo", taskID: "t-correo", title: "Responder a Lucía", start: at("2026-11-08T18:00:00+01:00"),
                       end: at("2026-11-08T18:30:00+01:00"), deep: false, own: true),
        AssistantBlock(id: "b-diseno", taskID: "t-diseno", title: "Diseño", start: at("2026-11-09T09:00:00+01:00"),
                       end: at("2026-11-09T10:30:00+01:00"), deep: true, own: true),
    ]
    input.events = [
        AssistantSlot(id: "e-cine", title: "Cine", start: at("2026-11-08T20:00:00+01:00"), end: at("2026-11-08T22:00:00+01:00")),
        AssistantSlot(id: "e-comida", title: "Comida", start: at("2026-11-09T14:00:00+01:00"), end: at("2026-11-09T15:00:00+01:00")),
    ]
    input.routines = [AssistantSlot(id: "r-gym", title: "Gimnasio", start: at("2026-11-09T08:00:00+01:00"),
                                    end: at("2026-11-09T09:00:00+01:00"))]
    input.deepRealByHour = [AssistantHourMinutes(hour: 9, minutes: 240), AssistantHourMinutes(hour: 16, minutes: 90)]
    input.appIntervals = [
        AssistantAppInterval(device: .mac, app: "Xcode", start: at("2026-11-08T15:00:00+01:00"), end: at("2026-11-08T16:00:00+01:00"),
                             windowTitle: "VENTANA-SECRETA banco.swift"),
        AssistantAppInterval(device: .iphone, app: "Instagram", start: at("2026-11-08T16:00:00+01:00"), end: at("2026-11-08T16:15:00+01:00")),
    ]
    input.freeSlots = [DateInterval(start: at("2026-11-09T10:30:00+01:00"), end: at("2026-11-09T14:00:00+01:00"))]
    return input
}

func context(_ flow: AssistantFlow) -> AssistantContext { AssistantContext(flow: flow, input: fixtureInput()) }

let places = ProposalPlaces(
    blockCalendars: [
        "b-practica": ProposalCalendar(name: "Universidad", color: NSColor(srgbRed: 0.36, green: 0.45, blue: 0.85, alpha: 1)),
        "b-correo": ProposalCalendar(name: "Personal", color: NSColor(srgbRed: 0.55, green: 0.42, blue: 0.80, alpha: 1)),
        "b-diseno": ProposalCalendar(name: "Budgy", color: NSColor(srgbRed: 0.20, green: 0.60, blue: 0.45, alpha: 1)),
    ],
    newBlocks: ProposalCalendar(name: "Deep Work", color: NSColor(srgbRed: 0.27, green: 0.47, blue: 0.91, alpha: 1)),
    now: now, timeZone: madrid)

func reply(_ flow: AssistantFlow, _ text: String, _ items: String) -> AssistantReply {
    ProposalParser.parse(text + "\n\n```json\n{\"items\":[" + items + "]}\n```", context: context(flow))
}

// One reply per flow, as the CLI would send it; the parser checks it against the same context.
let tomorrowReply = reply(.organizeTomorrow, "Te propongo empezar mañana con «Práctica 4», que es lo más urgente, y mover «Diseño» después.", """
{"id":"p1","kind":"moveBlock","blockID":"b-diseno","start":"2026-11-09T11:00:00+01:00","end":"2026-11-09T12:30:00+01:00","summary":"Mover «Diseño» a las 11:00","destination":"Google"},
{"id":"p2","kind":"createBlock","taskID":"t-practica","start":"2026-11-09T09:00:00+01:00","end":"2026-11-09T10:30:00+01:00","dependsOn":["p1"],"summary":"«Práctica 4» a primera hora","destination":"Google"},
{"id":"p3","kind":"split","taskID":"t-practica","into":[{"title":"Práctica 4 · enunciado","minutes":60},{"title":"Práctica 4 · código","minutes":60}],"summary":"Dividir «Práctica 4» en dos sesiones","destination":"Notion"},
{"id":"p4","kind":"setDue","taskID":"t-factura","due":"2026-11-09","summary":"Pasar «Factura de la luz» a mañana","destination":"Todoist"},
{"id":"p5","kind":"createBlock","taskID":"t-correo","start":"2026-11-09T14:00:00+01:00","end":"2026-11-09T14:30:00+01:00","summary":"Responder a Lucía tras comer","destination":"Google"},
{"id":"p6","kind":"archiveTask","taskID":"t-compra","summary":"Borrar «Comprar regalo»","destination":"Todoist"}
""")

let replanReply = reply(.replan, "Queda poco hueco esta tarde: adelanto «Práctica 4» y paso lo demás.", """
{"id":"p1","kind":"moveBlock","blockID":"b-practica","start":"2026-11-08T13:00:00+01:00","end":"2026-11-08T15:00:00+01:00","summary":"Adelantar «Práctica 4» a las 13:00","destination":"Google"},
{"id":"p2","kind":"createBlock","taskID":"t-memoria","start":"2026-11-08T15:00:00+01:00","end":"2026-11-08T16:00:00+01:00","dependsOn":["p1"],"summary":"«Memoria TFG» en el hueco que queda","destination":"Google"},
{"id":"p3","kind":"complete","taskID":"t-compra","summary":"Marcar «Comprar regalo» como hecha","destination":"Todoist"},
{"id":"p4","kind":"setDue","taskID":"t-correo","due":"2026-11-09","summary":"Pasar «Responder a Lucía» a mañana","destination":"Todoist"}
""")

let closeText = "Hoy tenías 3 h 30 de profundo previsto y has hecho 1 h 40. Avanzaste «Práctica 4», pero la tarde se fue en el iPhone. ¿Qué te frenó después de comer?"
let closeReply = reply(.closeDay, closeText, """
{"id":"p1","kind":"setDue","taskID":"t-compra","due":"2026-11-09","summary":"Pasar «Comprar regalo» a mañana","destination":"Todoist"},
{"id":"p2","kind":"setDue","taskID":"t-factura","due":"2026-11-09","summary":"Pasar «Factura de la luz» a mañana","destination":"Todoist"},
{"id":"p3","kind":"setLabel","taskID":"t-correo","label":"esperando","summary":"«Responder a Lucía» espera su respuesta","destination":"Todoist"}
""")

/// Cierre whose folded moves depend on each other, and a visible change that depends on a folded one.
let chainedCloseReply = reply(.closeDay, closeText, """
{"id":"p1","kind":"setDue","taskID":"t-compra","due":"2026-11-09","summary":"Pasar «Comprar regalo» a mañana","destination":"Todoist"},
{"id":"p2","kind":"setDue","taskID":"t-correo","due":"2026-11-09","dependsOn":["p1"],"summary":"Pasar «Responder a Lucía» a mañana","destination":"Todoist"},
{"id":"p3","kind":"setLabel","taskID":"t-practica","label":"esperando","dependsOn":["p2"],"summary":"«Práctica 4» espera la nota","destination":"Notion"}
""")

/// Cierre whose folded moves depend on each other next to an independent visible change.
let independentCloseReply = reply(.closeDay, closeText, """
{"id":"p1","kind":"setDue","taskID":"t-compra","due":"2026-11-09","summary":"Pasar «Comprar regalo» a mañana","destination":"Todoist"},
{"id":"p2","kind":"setDue","taskID":"t-correo","due":"2026-11-09","dependsOn":["p1"],"summary":"Pasar «Responder a Lucía» a mañana","destination":"Todoist"},
{"id":"p3","kind":"setLabel","taskID":"t-practica","label":"esperando","summary":"«Práctica 4» espera la nota","destination":"Notion"}
""")

/// Cierre with only a folded move: no visible change.
let foldedCloseReply = reply(.closeDay, closeText, """
{"id":"p1","kind":"setDue","taskID":"t-compra","due":"2026-11-09","summary":"Pasar «Comprar regalo» a mañana","destination":"Todoist"}
""")

let inboxReply = reply(.inbox, "«Llamar al banco» lleva 4 aplazamientos: ¿qué lo frena? Te propongo empezar 5 minutos mañana.", """
{"id":"p1","kind":"createBlock","taskID":"t-banco","start":"2026-11-09T11:00:00+01:00","end":"2026-11-09T11:15:00+01:00","summary":"Empezar «Llamar al banco» 15 min mañana","destination":"Google"},
{"id":"p2","kind":"split","taskID":"t-banco","into":[{"title":"Buscar el número","minutes":5},{"title":"Llamar","minutes":15}],"summary":"Dividir «Llamar al banco»","destination":"Todoist"},
{"id":"p3","kind":"setLabel","taskID":"t-viaje","label":"algun-dia","summary":"«Planificar viaje» a Algún día","destination":"Notion"},
{"id":"p4","kind":"createBlock","taskID":"t-viaje","start":"2026-11-12T10:00:00+01:00","end":"2026-11-12T11:00:00+01:00","summary":"Planificar el viaje el jueves","destination":"Google"}
""")

/// Every AssistantButton and AssistantCheck under `view`.
func controls(_ view: NSView) -> [NSButton] {
    view.subviews.flatMap { sub -> [NSButton] in
        ((sub is AssistantButton || sub is AssistantCheck) ? [sub as! NSButton] : []) + controls(sub)
    }
}

func snapshot(_ view: NSView, _ url: URL) throws {
    view.layoutSubtreeIfNeeded()
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2),
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = view.bounds.size
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}

/// A hidden borderless window (never ordered front) hosting `view`.
func host(_ view: NSView, dark: Bool) -> NSWindow {
    let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = view
    return window
}
