import AppKit
@testable import DesktopComposition
import TasksDomain
@testable import TasksUI
@testable import PlannerUI
import AssistantDomain
import AssistantUI

// The approved mockups (Main, Planificar, Cierre, Replanificar, Bandeja) rebuilt from the organizer's own views with
// their sample content, rendered at 1440×900 into `look/`. The sample lives only here: the app never ships it.

private let lookCalendar: Calendar = {
    var value = Calendar(identifier: .gregorian)
    value.timeZone = TimeZone(identifier: "Europe/Madrid")!; value.locale = Locale(identifier: "es_ES"); value.firstWeekday = 2
    return value
}()
/// Saturday 8 November 2025 (the mockups' «Sábado, 8 de noviembre») at `hours` (Madrid), `day` days later.
private func look(_ hours: Double, day: Int = 0) -> Date {
    lookCalendar.date(from: DateComponents(year: 2025, month: 11, day: 8 + day))!.addingTimeInterval(hours * 3600)
}
private func span(_ a: Double, _ b: Double, day: Int = 0) -> DateInterval { DateInterval(start: look(a, day: day), end: look(b, day: day)) }
private let lookToday = look(0)

private let university = TaskOrigin.notion(workspace: "personal", database: "uni")
private let budgy = TaskOrigin.notion(workspace: "budgy", database: "budgy")

private func task(_ id: String, _ title: String, _ origin: TaskOrigin = .todoist, project: String, due: String? = nil, time: String? = nil,
                  minutes: Int? = nil, labels: [String] = [], parent: String? = nil, done: Bool = false, postponed: Int = 0) -> TaskItem {
    TaskItem(id: id, origin: origin, originID: "o-" + id, title: title, project: project, labels: labels,
             due: due.map { TaskDue(date: $0, time: time) }, estimateMinutes: minutes, parentID: parent, completed: done,
             version: "1", postponedCount: postponed)
}

// MARK: Tasks (Tareas.dc.html)

private let todayTasks: [TaskItem] = [
    task("seguro", "Llamar al seguro", project: "Personal", due: "2025-11-06", minutes: 15),
    task("p3", "Práctica 3 · Bases de datos", university, project: "Universidad", due: "2025-11-08", time: "12:30", minutes: 60),
    task("p3-er", "Diagrama entidad-relación", university, project: "Universidad", parent: "p3", done: true),
    task("p3-3fn", "Normalizar hasta 3FN", university, project: "Universidad", parent: "p3"),
    task("p3-sql", "Consultas SQL", university, project: "Universidad", parent: "p3"),
    task("diseno", "Diseño del organizador", project: "Deep Work", due: "2025-11-08", time: "15:30", minutes: 90),
    task("p4", "Práctica 4 · Bases de datos", university, project: "Universidad", due: "2025-11-08", minutes: 120),
    task("pr", "Revisar PR de marketing-hub", project: "CutMax", due: "2025-11-08", time: "17:30", minutes: 30),
    task("cuota", "Pagar la cuota del gimnasio", project: "Personal", due: "2025-11-08", minutes: 5),
    task("sync", "Sincronización de cuentas", budgy, project: "Budgy", due: "2025-11-08", minutes: 120, done: true),
    task("correos", "Correos de CutMax", project: "CutMax", due: "2025-11-08", minutes: 30, done: true),
]
private let inboxTasks: [TaskItem] = [
    task("presentacion", "Preparar presentación de Budgy", project: "Budgy", minutes: 60, postponed: 4),
    task("resumen", "Resumen del tema 5 · Redes", university, project: "Universidad", minutes: 45),
    task("luz", "Mirar la factura de la luz", university, project: "Personal", minutes: 10),
    task("gestoria", "Respuesta de la gestoría", project: "Personal", labels: [TaskLabels.waiting]),
    task("rust", "Aprender Rust", university, project: "Personal", labels: [TaskLabels.someday]),
    task("japon", "Viaje a Japón", university, project: "Personal", labels: [TaskLabels.someday]),
]
private let tomorrowTasks: [TaskItem] = [
    task("m-diseno", "Diseño del organizador", project: "Deep Work", due: "2025-11-09", minutes: 25),
    task("m-pr", "Revisar PR de marketing-hub", project: "CutMax", due: "2025-11-09", minutes: 15),
    task("m-cuota", "Pagar la cuota del gimnasio", project: "Personal", due: "2025-11-09", minutes: 5),
    task("cap4", "Capítulo 4 · Sistemas Operativos", university, project: "Universidad", due: "2025-11-09", time: "10:00", minutes: 90),
    task("informe", "Informe mensual", budgy, project: "Budgy", due: "2025-11-09", minutes: 120),
]
private let riskAlert = TaskAlert(title: "Tarea en riesgo:",
                                  text: "la Práctica 4 se entrega hoy: necesita 2 h y solo queda 1 h en huecos de 30 min o más.",
                                  action: "Preguntar a Claude")

// MARK: Calendar (Main, Planificar, Cierre, Replanificar)

private func routine(_ id: String, _ title: String, _ a: Double, _ b: Double, day: Int = 0, streak: Int, done: Bool = false) -> PlannerItem {
    PlannerItem(id: id, kind: .routine, title: title, start: look(a, day: day), end: look(b, day: day), editable: true, done: done, streak: streak)
}
private func event(_ id: String, _ title: String, _ a: Double, _ b: Double, day: Int = 0, sub: String? = "Google") -> PlannerItem {
    PlannerItem(id: id, kind: .event, title: title, start: look(a, day: day), end: look(b, day: day), subtitle: sub)
}
private func block(_ id: String, _ title: String, _ a: Double, _ b: Double, day: Int = 0, depth: PlannerDepth = .deep,
                   session: DateInterval? = nil, iPhone: [DateInterval] = [], real: Int = 0, phone: Int = 0, done: Bool = false,
                   active: Bool = false, sub: String? = nil) -> PlannerItem {
    PlannerItem(id: id, kind: .block, title: title, start: look(a, day: day), end: look(b, day: day), depth: depth, editable: true,
                session: session, iPhone: iPhone, realMinutes: real, iPhoneMinutes: phone, done: done, active: active, subtitle: sub)
}
private func proposal(_ id: String, _ title: String, _ a: Double, _ b: Double, day: Int = 0, sub: String) -> PlannerItem {
    PlannerItem(id: id, kind: .proposal, title: title, start: look(a, day: day), end: look(b, day: day), subtitle: sub)
}

/// Today until 12:40 as Main draws it (the morning done, Práctica 3 under way).
private func morning() -> [PlannerItem] {
    [routine("gym", "Gimnasio", 8, 9, streak: 6, done: true),
     routine("ingles", "Inglés 15 min", 13.5, 13.75, streak: 3),
     routine("leer", "Leer 20 min", 18.25, 18.58, streak: 12),
     block("b-sync", "Sincronización de cuentas", 9.25, 11.25, session: span(9.33, 11.25), iPhone: [span(10.67, 10.92)], real: 100, phone: 15, done: true),
     block("b-correos", "Correos de CutMax", 11.5, 12, depth: .shallow, session: span(11.5, 12.17), real: 40, done: true),
     block("b-p3", "Práctica 3 · Bases de datos", 12.5, 13.5, session: span(12.5, 12.67), real: 10, active: true),
     event("comida", "Comida", 14, 15)]
}
private func mainDays() -> [PlannerItem] {
    morning() + [
        block("b-diseno", "Diseño del organizador", 15.5, 17, sub: "Deep Work · 1 h 30"),
        block("b-pr", "PR de marketing-hub", 17.5, 18, depth: .shallow, sub: ""),
        event("futbol", "Fútbol", 19, 20),
        block("b-cap4", "Capítulo 4 · Sistemas Operativos", 10, 11.5, day: 1, sub: "Notion · 1 h 30"),
        event("familia", "Comida familiar", 14, 16, day: 1),
        routine("ingles-1", "Inglés 15 min", 13.5, 13.75, day: 1, streak: 3),
        routine("leer-1", "Leer 20 min", 18.25, 18.58, day: 1, streak: 12),
        routine("gym-2", "Gimnasio", 8, 9, day: 2, streak: 6),
        event("redes", "Clase · Redes", 9, 10, day: 2),
        routine("ingles-2", "Inglés 15 min", 13.5, 13.75, day: 2, streak: 3),
        routine("leer-2", "Leer 20 min", 18.25, 18.58, day: 2, streak: 12),
        block("b-gastos", "Revisión de gastos", 10.5, 12.5, day: 2, sub: "Budgy · 2 h"),
        block("b-gestoria", "Llamar a la gestoría", 13, 13.5, day: 2, depth: .shallow, sub: ""),
        event("cutmax", "Reunión CutMax", 16, 17, day: 2),
    ]
}
private func tomorrowPlan() -> [PlannerItem] {
    [proposal("x-informe-1", "Informe mensual · 1 de 2", 8.5, 9.75, day: 1, sub: "Propuesta · Budgy"),
     proposal("x-informe-2", "Informe mensual · 2 de 2", 11.75, 12.5, day: 1, sub: "Propuesta"),
     block("b-cap4", "Capítulo 4 · Sistemas Operativos", 10, 11.5, day: 1, sub: "Notion · 1 h 30"),
     event("familia", "Comida familiar", 14, 16, day: 1),
     proposal("x-diseno", "Diseño del organizador", 16.5, 16.92, day: 1, sub: "Propuesta · 25 min"),
     proposal("x-pr", "PR de marketing-hub", 17.25, 17.5, day: 1, sub: "Propuesta"),
     routine("ingles-1", "Inglés 15 min", 13.5, 13.75, day: 1, streak: 3),
     routine("leer-1", "Leer 20 min", 18.25, 18.58, day: 1, streak: 12)]
}
private func closingDay() -> [PlannerItem] {
    [routine("gym", "Gimnasio", 8, 9, streak: 6, done: true),
     block("b-sync", "Sincronización de cuentas", 9.25, 11.25, session: span(9.33, 11.25), iPhone: [span(10.67, 10.92)], real: 100, phone: 15, done: true),
     block("b-correos", "Correos de CutMax", 11.5, 12, depth: .shallow, session: span(11.5, 12.17), real: 40, done: true, sub: ""),
     block("b-p3", "Práctica 3", 12.5, 13.5, session: span(12.5, 13.67), real: 70, done: true),
     routine("ingles", "Inglés 15 min", 13.5, 13.75, streak: 4, done: true),
     event("comida", "Comida", 14, 15, sub: ""),
     routine("leer", "Leer 20 min", 18.25, 18.58, streak: 13, done: true),
     block("b-diseno", "Diseño del organizador", 15.5, 17, session: span(15.75, 17.33), iPhone: [span(16.83, 17.33)], real: 65, phone: 30),
     block("b-pr", "PR de marketing-hub", 17.5, 18, depth: .shallow, session: span(17.5, 17.75), real: 15, sub: ""),
     event("futbol", "Fútbol", 19, 20, sub: ""),
     PlannerItem(id: "budgy-call", kind: .session, title: "llamada con Budgy", start: look(18.6), end: look(19), depth: .shallow, realMinutes: 25)]
}
private func replanDay() -> [PlannerItem] {
    morning() + [
        proposal("x-p4", "Práctica 4", 15, 17, sub: "Propuesta · Notion · 2 h"),
        proposal("x-diseno", "Diseño del organizador", 17, 18, sub: "Propuesta · 1 h"),
        event("futbol", "Fútbol", 19, 20),
    ]
}

// MARK: AI (the replies each mockup shows)

private let claudeLookStarters = [
    AssistantStarter("Cerrar el día", dot: true, action: .flow(.closeDay)),
    AssistantStarter("Organizar mañana", action: .flow(.organizeTomorrow)),
    AssistantStarter("Ordenar bandeja · 6", action: .flow(.inbox)),
    AssistantStarter("¿Qué hago ahora?", action: .ask("¿Qué hago ahora?")),
    AssistantStarter("Replanificar el resto del día", action: .flow(.replan)),
    AssistantStarter("¿Cuánto profundo llevo esta semana?", action: .ask("¿Cuánto profundo llevo esta semana?")),
]

private let madrid = TimeZone(identifier: "Europe/Madrid")!
private let personalCalendar = ProposalCalendar(name: "Personal", color: NSColor(srgbRed: 0.27, green: 0.47, blue: 0.91, alpha: 1))

private func lookReply(_ text: String, _ items: String, _ context: AssistantContext) -> AssistantReply {
    ProposalParser.parse(text + "\n\n```json\n{\"items\":[" + items + "]}\n```", context: context)
}
private func iso(_ hours: Double, day: Int = 0) -> String {
    let format = ISO8601DateFormatter(); format.timeZone = madrid
    return format.string(from: look(hours, day: day))
}

/// The organizer screen of one mockup, hosted in a hidden window (never ordered front).
@MainActor private final class LookScreen {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: OrganizerScreen.columnWidth, height: 848), today: lookToday, calendar: lookCalendar)
    let planner: PlannerView
    let screen: OrganizerScreen
    let composer = AIComposer(frame: NSRect(x: 0, y: 0, width: 420, height: 848))
    let window: NSWindow

    init(_ state: PlannerState, dark: Bool = false) {
        planner = PlannerView(state: state)
        screen = OrganizerScreen(column: column, planner: planner)
        screen.aiPanel.addSubview(composer)
        screen.drawsWindowButtons = true
        screen.frame = NSRect(x: 0, y: 0, width: 1440, height: 900)
        window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); window.contentView = screen
        screen.dark = dark
        screen.setStatus([OrganizerStatusLine(name: "Google", note: "al día", tone: .ok)])
        screen.syncBar()
    }

    /// `scrollTo` nil keeps the planner where a day opens (four hours before now).
    func render(_ url: URL, scrollTo hour: Double? = 7.5) throws {
        screen.layoutSubtreeIfNeeded()
        if let hour { planner.scroll(toHour: hour) } else { planner.scrollToOpening() }
        screen.layoutSubtreeIfNeeded(); screen.displayIfNeeded()
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2880, pixelsHigh: 1800, bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = screen.bounds.size
        window.appearance!.performAsCurrentDrawingAppearance { screen.cacheDisplay(in: screen.bounds, to: bitmap) }
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }
}

@MainActor func organizerLookChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let now = look(12 + 40 / 60.0)

    // Hoy (Main): three days, the column on Hoy with its risk notice, hover on «Diseño del organizador».
    do {
        var state = PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: mainDays(), calendar: lookCalendar)
        state.risk = PlannerRisk(tasks: ["Práctica 4 · Bases de datos"])
        // Deadline flags (Todoist `deadline`): the at-risk one in amber today, a neutral one on Monday.
        state.deadlines = [PlannerDeadline(day: lookToday, title: "Práctica 4 · Bases de datos", source: "Todoist", atRisk: true),
                           PlannerDeadline(day: look(0, day: 2), title: "Revisión de gastos", source: "Todoist")]
        let view = LookScreen(state)
        view.column.update(items: todayTasks + inboxTasks, today: lookToday,
                           context: TaskColumnContext(activeID: "p3", notes: ["p4": "vence hoy · sin hueco"], alert: riskAlert,
                                                      capacities: [.now: TaskCapacity(committedMinutes: 330, freeMinutes: 60, unplacedMinutes: 140)]))
        view.column.showHover("diseno"); view.planner.showHover("b-diseno")
        view.screen.syncBar()
        try view.render(root.appendingPathComponent("hoy.png"))
        try check("look hoy: a deadline flag under today's and Monday's titles", view.planner.deadlines.flags.count == 2)
        try check("look hoy: three days, no notice, theme and closed Claude buttons", view.screen.segments.mode == .threeDays
                  && view.screen.notice.isHidden && !view.screen.theme.isHidden && !view.screen.claude.selected && !view.screen.aiOpen)
        try check("look hoy: hidden window", !view.window.isVisible)
    }

    // Calendario24h: one day from 0:00 to 24:00; it opens with 8:00 on top (12:40 − 4 h) and scrolls down to a 23:00–23:59 block.
    do {
        let items = mainDays().filter { $0.start < look(0, day: 1) } + [
            block("b-redes", "Leer el tema 6 · Redes", 21.5, 22.5, sub: "Universidad · 1 h"),
            event("b-backup", "Copia de seguridad", 23, 23 + 59 / 60.0, sub: "Servidor HP · 23:00 – 23:59"),
        ]
        let view = LookScreen(PlannerState(mode: .day, anchor: lookToday, now: now, items: items, calendar: lookCalendar))
        view.column.update(items: todayTasks + inboxTasks, today: lookToday,
                           context: TaskColumnContext(activeID: "p3", capacities: [.now: TaskCapacity(committedMinutes: 330, freeMinutes: 60)]))
        view.screen.segments.mode = .day
        view.screen.syncBar()
        try view.render(root.appendingPathComponent("calendario-24h-abre.png"), scrollTo: nil)
        let clip = view.planner.scroll.contentView.bounds, grid = view.planner.grid.frame
        try check("look calendario-24h: opens with 8:00 on top", abs(clip.minY - (view.planner.grid.geometry.y(hour: 8) - 12)) < 1)
        try view.render(root.appendingPathComponent("calendario-24h-final.png"), scrollTo: 24)
        let end = view.planner.scroll.contentView.bounds
        try check("look calendario-24h: scrolled to the end the 23:00–23:59 block fits whole", abs(end.maxY - grid.height) < 1
                  && view.planner.grid.geometry.y(look(23 + 59 / 60.0), day: 0) < end.maxY)
    }

    // Reconectar: «Reconectar Google» with its popover open; Google events dashed grey «Google · sin actualizar».
    for dark in [false, true] {
        let items = mainDays().map { item -> PlannerItem in
            guard item.kind == .event, item.subtitle?.hasPrefix("Google") == true else { return item }
            var stale = item; stale.subtitle = item.subtitle!.replacingOccurrences(of: "Google", with: "Google · sin actualizar"); stale.stale = true
            return stale
        }
        var state = PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: items, calendar: lookCalendar)
        state.risk = PlannerRisk(tasks: ["Práctica 4 · Bases de datos"])
        let view = LookScreen(state, dark: dark)
        view.column.update(items: todayTasks + inboxTasks, today: lookToday,
                           context: TaskColumnContext(activeID: "p3", notes: ["p4": "vence hoy · sin hueco"], alert: riskAlert,
                                                      capacities: [.now: TaskCapacity(committedMinutes: 330, freeMinutes: 60, unplacedMinutes: 140)]))
        view.screen.barNotice = .reconnect
        view.screen.reconnectBox.since = "ayer a las 23:10"
        view.screen.notice.handler()
        view.screen.syncBar()
        try view.render(root.appendingPathComponent(dark ? "reconectar-oscuro.png" : "reconectar.png"))
        try check("look reconectar\(dark ? "-oscuro" : ""): pill, open popover under it, stale events", !view.screen.notice.isHidden
                  && view.screen.notice.title == "Reconectar Google" && view.screen.reconnectOpen && !view.screen.reconnectBox.isHidden
                  && abs(view.screen.reconnectBox.box.midX + view.screen.reconnectBox.frame.minX - view.screen.convert(view.screen.notice.visualRect, from: view.screen.notice).midX) < 1
                  && view.planner.state.items.filter(\.stale).count == items.filter(\.stale).count && items.contains(where: \.stale))
    }

    // MainOscuro: Hoy in the dark theme, the risk notice and the hover «Empezar».
    do {
        var state = PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: mainDays(), calendar: lookCalendar)
        state.risk = PlannerRisk(tasks: ["Práctica 4 · Bases de datos"])
        let view = LookScreen(state, dark: true)
        view.column.update(items: todayTasks + inboxTasks, today: lookToday,
                           context: TaskColumnContext(activeID: "p3", notes: ["p4": "vence hoy · sin hueco"], alert: riskAlert,
                                                      capacities: [.now: TaskCapacity(committedMinutes: 330, freeMinutes: 60, unplacedMinutes: 140)]))
        view.column.showHover("diseno"); view.planner.showHover("b-diseno")
        view.screen.syncBar()
        try view.render(root.appendingPathComponent("main-oscuro.png"), scrollTo: 8)
        try check("look main-oscuro: dark window, moon icon, «Tema oscuro» label", view.window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                  && view.screen.theme.morph == 1 && view.screen.theme.accessibilityLabel()?.hasPrefix("Tema oscuro") == true)
    }

    // ClaudeVacio: three days, the panel open with nothing said yet (spark, «Pregúntale lo que quieras», chips).
    do {
        var state = PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: mainDays(), calendar: lookCalendar)
        state.risk = PlannerRisk(tasks: ["Práctica 4 · Bases de datos"])
        let view = LookScreen(state)
        view.column.update(items: todayTasks + inboxTasks, today: lookToday, aiMode: true,
                           context: TaskColumnContext(activeID: "p3", notes: ["p4": "vence hoy · sin hueco"], alert: riskAlert,
                                                      capacities: [.now: TaskCapacity(committedMinutes: 330, freeMinutes: 60)]))
        view.composer.starters = claudeLookStarters
        view.composer.begin(flow: .chat, context: AssistantContext(flow: .chat, input: AssistantInput(now: now, timeZone: madrid)),
                            places: ProposalPlaces(newBlocks: personalCalendar, now: now, timeZone: madrid))
        view.screen.aiOpen = true
        view.screen.syncBar()
        try view.render(root.appendingPathComponent("claude-vacio.png"))
        try check("look claude-vacio: Claude pressed, three days, the chat ready with six chips", view.screen.claude.selected
                  && view.screen.segments.mode == .threeDays && view.composer.canSend && view.composer.starters.count == 6
                  && view.composer.starters[0].dot)
    }

    // ClaudeConversacion and ClaudeOscuro: one day from 11:00, two questions answered, the second with its proposal list.
    for dark in [false, true] {
        var items = morning() + [
            block("b-diseno", "Diseño del organizador", 15.5, 17, sub: "Deep Work · 1 h 30"),
            event("futbol", "Fútbol", 19, 20),
            block("b-backup", "Copia de seguridad", 23, 23 + 59 / 60.0, sub: "Servidor HP · 23:00 – 23:59"),
            proposal("x-p4-1", "Práctica 4 · 1 de 2", 17, 18, sub: "Propuesta · Universidad"),
            proposal("x-p4-2", "Práctica 4 · 2 de 2", 20.25, 21.25, sub: "Propuesta · Universidad"),
        ]
        items.removeAll { $0.id == "gym" }
        let state = PlannerState(mode: .day, anchor: lookToday, now: now, items: items, calendar: lookCalendar)
        let view = LookScreen(state, dark: dark)
        view.column.update(items: todayTasks + inboxTasks, today: lookToday, aiMode: true,
                           context: TaskColumnContext(activeID: "p3", notes: ["p4": "vence hoy · sin hueco"], alert: riskAlert,
                                                      capacities: [.now: TaskCapacity(committedMinutes: 330, freeMinutes: 60)]))
        var input = AssistantInput(now: now, timeZone: madrid)
        input.tasks = [
            AssistantTask(id: "pr", title: "Revisar PR de marketing-hub", project: "CutMax", source: "Todoist", day: "2025-11-08", estimateMinutes: 30),
            AssistantTask(id: "p4", title: "Práctica 4 · Bases de datos", project: "Universidad", source: "Notion", day: "2025-11-08", estimateMinutes: 120),
            AssistantTask(id: "seguro", title: "Llamar al seguro", project: "Personal", source: "Todoist", day: "2025-11-06", estimateMinutes: 15),
        ]
        let context = AssistantContext(flow: .chat, input: input)
        let reply = lookReply("Sí.", """
        {"id":"c1","kind":"setDue","taskID":"pr","due":"2025-11-09","summary":"mañana 17:15","destination":"Todoist"},
        {"id":"c2","kind":"createBlock","taskID":"p4","start":"\(iso(17))","end":"\(iso(18))","summary":"17:00 – 18:00","destination":"Google"},
        {"id":"c3","kind":"createBlock","taskID":"p4","start":"\(iso(20.25))","end":"\(iso(21.25))","summary":"20:15 – 21:15","destination":"Google"},
        {"id":"c4","kind":"complete","taskID":"seguro","summary":"hecha","destination":"Todoist"}
        """, context)
        let composer = view.composer
        composer.stamp = "Hoy, 12:38"
        composer.begin(flow: .chat, context: context, places: ProposalPlaces(newBlocks: personalCalendar, now: now, timeZone: madrid))
        composer.send("¿Me da tiempo hoy a la Práctica 4 si paso lo de CutMax a mañana?")
        composer.finish(reply)
        composer.proposals.setChecked("c4", false)
        composer.restore([
            AssistantMessage(role: .user, text: "¿Cuánto profundo llevo esta semana?"),
            AssistantMessage(role: .assistant, text: "Mirado: tu actividad de la semana\n9 h 40 de las 15 h que te marcaste. El jueves fue tu mejor día (3 h 10) y rindes más entre 9:00 y 12:00."),
            AssistantMessage(role: .user, text: "¿Me da tiempo hoy a la Práctica 4 si paso lo de CutMax a mañana?"),
            AssistantMessage(role: .assistant, text: "Mirado: hoy y mañana, 9 tareas y tu actividad\nSí. Necesita 2 h: si «PR de marketing-hub» pasa a mañana a las 17:15, te quedan 17:00–18:00 y 20:15–21:15. Vi además una llamada de 12 min a las 10:40; si era el seguro, la marco hecha."),
        ], anchor: 4)
        view.screen.aiOpen = true
        view.screen.segments.mode = .day
        view.screen.syncBar()
        try view.render(root.appendingPathComponent(dark ? "claude-oscuro.png" : "claude-conversacion.png"), scrollTo: 11)
        try check("look claude-conversacion: four changes, none rejected \(reply.proposal?.rejected.map(\.reason) ?? ["no list"])",
                  reply.proposal?.items.count == 4 && reply.proposal?.rejected.isEmpty == true)
        try check("look claude-conversacion: «Aplicar 3 marcadas»", composer.proposals.checked.count == 3)
        // Every control under the pointer at once: what hover looks like across the bar, the column and the panel.
        func feedbacks(_ root: NSView) -> [ControlFeedback] {
            root.trackingAreas.compactMap { $0.owner as? ControlFeedback } + root.subviews.flatMap(feedbacks)
        }
        let controls = feedbacks(view.screen)
        controls.forEach { $0.hover(true) }
        try view.render(root.appendingPathComponent(dark ? "hover-oscuro.png" : "hover.png"), scrollTo: 11)
        try check("look hover: the bar, the column and the panel share the hover feedback (\(controls.count) controls)",
                  controls.count >= 12 && controls.allSatisfy { $0.amount == 1 })
        controls.forEach { $0.hover(false) }
    }

    // Planificar: tomorrow in one day, the column on Mañana (compact), the aside with the proposal list.
    do {
        var state = PlannerState(mode: .day, anchor: look(0, day: 1), now: look(20 + 35 / 60.0), items: tomorrowPlan(), calendar: lookCalendar)
        state.dayLoads = [look(0, day: 1): 250]
        let view = LookScreen(state)
        view.column.update(items: tomorrowTasks + inboxTasks, today: lookToday, aiMode: true, context: TaskColumnContext(
            notes: ["m-diseno": "propuesta 16:30", "m-pr": "propuesta 17:15", "m-cuota": "sin hora", "informe": "2 sesiones · 8:30 y 11:45"],
            capacities: [.later: TaskCapacity(committedMinutes: 250, freeMinutes: 250, withProposal: true)],
            sections: [.later: [TaskColumnSection(title: "Pasan de hoy", ids: ["m-diseno", "m-pr", "m-cuota"]),
                                   TaskColumnSection(title: "Ya en el calendario", ids: ["cap4"]),
                                   TaskColumnSection(title: "Propuestas de la IA", ids: ["informe"])]]))
        view.column.select(.later)
        var input = AssistantInput(now: look(20 + 35 / 60.0), timeZone: madrid)
        input.tasks = [
            AssistantTask(id: "informe", title: "Informe mensual", project: "Budgy", source: "Notion Budgy", day: "2025-11-09", estimateMinutes: 120),
            AssistantTask(id: "m-diseno", title: "Diseño del organizador", project: "Deep Work", source: "Todoist", day: "2025-11-09", estimateMinutes: 25),
            AssistantTask(id: "m-pr", title: "PR de marketing-hub", project: "CutMax", source: "Todoist", day: "2025-11-09", estimateMinutes: 15),
            AssistantTask(id: "cap4", title: "Capítulo 4 · Sistemas Operativos", project: "Universidad", source: "Notion", day: "2025-11-09", estimateMinutes: 90),
        ]
        input.blocks = [AssistantBlock(id: "b-cap4", taskID: "cap4", title: "Capítulo 4 · Sistemas Operativos", start: look(10, day: 1), end: look(11.5, day: 1), deep: true, own: true)]
        input.events = [AssistantSlot(id: "familia", title: "Comida familiar", start: look(14, day: 1), end: look(16, day: 1))]
        input.routines = [AssistantSlot(id: "ingles", title: "Inglés", start: look(13.5, day: 1), end: look(13.75, day: 1)),
                          AssistantSlot(id: "leer", title: "Leer", start: look(18.25, day: 1), end: look(18.58, day: 1))]
        let context = AssistantContext(flow: .organizeTomorrow, input: input)
        let reply = lookReply("Te he puesto las propuestas en el calendario.", """
        {"id":"p1","kind":"createBlock","taskID":"informe","start":"\(iso(8.5, day: 1))","end":"\(iso(9.75, day: 1))","summary":"8:30 – 9:45","destination":"Google"},
        {"id":"p2","kind":"createBlock","taskID":"informe","start":"\(iso(11.75, day: 1))","end":"\(iso(12.5, day: 1))","summary":"11:45 – 12:30","destination":"Google"},
        {"id":"p3","kind":"createBlock","taskID":"m-diseno","start":"\(iso(16.5, day: 1))","end":"\(iso(16 + 55 / 60.0, day: 1))","summary":"16:30 · 25 min","destination":"Google"},
        {"id":"p4","kind":"createBlock","taskID":"m-pr","start":"\(iso(17.25, day: 1))","end":"\(iso(17.5, day: 1))","summary":"17:15 · 15 min","destination":"Google"}
        """, context)
        let composer = view.composer
        composer.stamp = "Sábado, 20:35"
        composer.placeholder = "Pide un cambio: «mueve Budgy a la tarde»"
        composer.begin(flow: .organizeTomorrow, context: context, places: ProposalPlaces(newBlocks: personalCalendar, now: look(20 + 35 / 60.0), timeZone: madrid))
        composer.finish(reply)
        composer.restore([AssistantMessage(role: .user, text: "Organízame mañana. Quiero avanzar Budgy por la mañana; por la tarde tengo comida familiar."),
                          AssistantMessage(role: .assistant, text: "Te he puesto las propuestas en el calendario, con borde discontinuo. Aún no están en Google.\nRindes más entre 8:30 y 12:30 (últimas 3 semanas), así que Budgy va ahí, en dos sesiones.\n«Resumen del tema 5» sigue el lunes, donde lo dejaste al ordenar la bandeja.")],
                         anchor: 2)
        view.screen.aiOpen = true
        view.screen.syncBar()
        try view.render(root.appendingPathComponent("planificar.png"))
        try check("look planificar: four proposals, none rejected \(reply.proposal?.rejected.map(\.reason) ?? ["no list"])", reply.proposal?.items.count == 4 && reply.proposal?.rejected.isEmpty == true)
        try check("look planificar: Claude pressed, the view switch stays", view.screen.claude.selected && !view.screen.segments.isHidden)
    }

    // Cierre: today on the 380 px calendar, the centred conversation with the pending list.
    do {
        let closingNow = look(19.9)
        var state = PlannerState(mode: .day, anchor: lookToday, now: closingNow, items: closingDay(), calendar: lookCalendar)
        state.shortDayTitles = true
        let view = LookScreen(state)
        view.column.update(items: todayTasks, today: lookToday)
        var input = AssistantInput(now: closingNow, timeZone: madrid)
        input.tasks = [
            AssistantTask(id: "diseno", title: "Diseño del organizador", project: "Deep Work", source: "Todoist", day: "2025-11-08", estimateMinutes: 90),
            AssistantTask(id: "pr", title: "PR de marketing-hub", project: "CutMax", source: "Todoist", day: "2025-11-08", estimateMinutes: 30),
            AssistantTask(id: "cuota", title: "Pagar la cuota del gimnasio", project: "Personal", source: "Todoist", day: "2025-11-08", estimateMinutes: 5),
            AssistantTask(id: "p4", title: "Práctica 4", project: "Universidad", source: "Notion", day: "2025-11-08", due: "2025-11-08", estimateMinutes: 120),
            AssistantTask(id: "seguro", title: "Llamar al seguro", project: "Personal", source: "Todoist", day: "2025-11-06", estimateMinutes: 15),
        ]
        input.blocks = [
            AssistantBlock(id: "b-diseno", taskID: "diseno", title: "Diseño del organizador", start: look(15.5), end: look(17), deep: true, own: true, realMinutes: 65, iphoneMinutes: 30),
            AssistantBlock(id: "b-pr", taskID: "pr", title: "PR de marketing-hub", start: look(17.5), end: look(18), deep: false, own: true, realMinutes: 15),
        ]
        let context = AssistantContext(flow: .closeDay, input: input)
        let reply = lookReply("Buen día de foco.", """
        {"id":"p1","kind":"setDue","taskID":"diseno","due":"2025-11-09","summary":"Pasar «Diseño del organizador» a mañana","destination":"Todoist"},
        {"id":"p2","kind":"setDue","taskID":"pr","due":"2025-11-09","summary":"Pasar «PR de marketing-hub» a mañana","destination":"Todoist"},
        {"id":"p3","kind":"setDue","taskID":"cuota","due":"2025-11-09","summary":"Pasar «Pagar la cuota del gimnasio» a mañana","destination":"Todoist"}
        """, context)
        let composer = view.composer
        composer.layoutStyle = .centered
        composer.stamp = "20:30 · Deep Work te avisa a la hora de cierre que elijas"
        composer.suggestions = ["¿Qué me distrajo esta semana?", "¿Cuánto llevo en Budgy este mes?", "Compara con el sábado pasado"]
        composer.placeholder = "Escribe o pregunta por tu historial…"
        composer.begin(flow: .closeDay, context: context, places: ProposalPlaces(newBlocks: personalCalendar, now: closingNow, timeZone: madrid))
        composer.finish(reply)
        composer.restore([
            AssistantMessage(role: .assistant, text: "Buen día de foco: **3 h 55 de trabajo profundo** de las 4 h 30 previstas. Terminaste 3 de 7 tareas de hoy y queda 1 atrasada; la Práctica 4 se entrega hoy y sigue sin empezar.\nLo que más te frenó fue el iPhone entre 16:50 y 17:20, en el bloque del organizador. ¿Paso lo pendiente a mañana?"),
            AssistantMessage(role: .user, text: "Pásalas. Y mañana quiero empezar antes con Budgy."),
            AssistantMessage(role: .assistant, text: "Hecho: las 3 están en mañana. La Práctica 4 sigue en hoy con su fecha límite. ¿Organizo mañana con Budgy a primera hora?"),
        ], anchor: 1)
        view.screen.closeDayOpen = true
        view.screen.aiOpen = true
        view.screen.syncBar()
        try view.render(root.appendingPathComponent("cierre.png"))
        try check("look cierre: three moves to tomorrow, none rejected", reply.proposal?.items.count == 3 && reply.proposal?.rejected.isEmpty == true)
        try check("look cierre: in the Claude aside, beside the column", view.screen.claude.selected && !view.column.isHidden)
    }

    // Replanificar: today in one day with the proposal, the column on Hoy (compact) at full load.
    do {
        var state = PlannerState(mode: .day, anchor: lookToday, now: now, items: replanDay(), calendar: lookCalendar)
        state.dayLoads = [lookToday: 390]
        let view = LookScreen(state)
        view.column.update(items: todayTasks + inboxTasks, today: lookToday, aiMode: true, context: TaskColumnContext(
            activeID: "p3", notes: ["p4": "vence hoy · sin hueco"], alert: riskAlert,
            capacities: [.now: TaskCapacity(committedMinutes: 390, freeMinutes: 0, withProposal: true)]))
        var input = AssistantInput(now: now, timeZone: madrid)
        input.tasks = [
            AssistantTask(id: "p4", title: "Práctica 4", project: "Universidad", source: "Notion", day: "2025-11-08", due: "2025-11-08", estimateMinutes: 120),
            AssistantTask(id: "diseno", title: "Diseño del organizador", project: "Deep Work", source: "Todoist", day: "2025-11-08", estimateMinutes: 90),
            AssistantTask(id: "pr", title: "PR de marketing-hub", project: "CutMax", source: "Todoist", day: "2025-11-08", estimateMinutes: 30),
        ]
        input.blocks = [
            AssistantBlock(id: "b-p3", taskID: nil, title: "Práctica 3 · Bases de datos", start: look(12.5), end: look(13.5), deep: true, own: true),
            AssistantBlock(id: "b-diseno", taskID: "diseno", title: "Diseño del organizador", start: look(15.5), end: look(17), deep: true, own: true),
            AssistantBlock(id: "b-pr", taskID: "pr", title: "PR de marketing-hub", start: look(17.5), end: look(18), deep: false, own: true),
        ]
        input.events = [AssistantSlot(id: "comida", title: "Comida", start: look(14), end: look(15)),
                        AssistantSlot(id: "futbol", title: "Fútbol", start: look(19), end: look(20))]
        input.routines = [AssistantSlot(id: "ingles", title: "Inglés", start: look(13.5), end: look(13.75)),
                          AssistantSlot(id: "leer", title: "Leer", start: look(18.25), end: look(18.58))]
        let context = AssistantContext(flow: .replan, input: input)
        let after = "Así la Práctica 4 cabe entera. El Diseño se queda en 1 h hoy; su estimación no cambia y lo que falte seguirá pendiente."
        let reply = lookReply("La Práctica 4 se entrega hoy y no le quedaba hueco. Te propongo:", """
        {"id":"p1","kind":"createBlock","taskID":"p4","start":"\(iso(15))","end":"\(iso(17))","dependsOn":["p2"],"summary":"bloque nuevo · 15:00 – 17:00","destination":"Google"},
        {"id":"p2","kind":"moveBlock","blockID":"b-diseno","start":"\(iso(17))","end":"\(iso(18))","dependsOn":["p3"],"summary":"bloque 15:30 → 17:00 · 1 h","destination":"Google"},
        {"id":"p3","kind":"setDue","taskID":"pr","due":"2025-11-09","summary":"pasa a mañana","destination":"Todoist"}
        """, context)
        let composer = view.composer
        composer.stamp = "Sábado, 12:40"
        composer.placeholder = "Pide un cambio: «la práctica, mejor a las 17»"
        composer.begin(flow: .replan, context: context, places: ProposalPlaces(blockCalendars: ["b-diseno": personalCalendar, "b-pr": personalCalendar],
                                                                             newBlocks: personalCalendar, now: now, timeZone: madrid))
        composer.finish(reply)
        composer.restore([AssistantMessage(role: .assistant, text: "La Práctica 4 se entrega hoy y no le quedaba hueco. Te propongo:")], anchor: 1, after: after)
        view.screen.aiOpen = true
        view.screen.syncBar()
        try view.render(root.appendingPathComponent("replanificar.png"))
        try check("look replanificar: three proposals, none rejected \(reply.proposal?.rejected.map(\.reason) ?? ["no list"])", reply.proposal?.items.count == 3 && reply.proposal?.rejected.isEmpty == true)
    }

    // Bandeja: the column on Bandeja (compact) beside today, the aside ordering the inbox.
    do {
        let view = LookScreen(PlannerState(mode: .day, anchor: lookToday, now: now, items: mainDays(), calendar: lookCalendar))
        view.column.update(items: inboxTasks, today: lookToday, aiMode: true,
                           context: TaskColumnContext(notes: ["gestoria": "desde el 4 nov"]))
        view.column.select(.inbox)
        var input = AssistantInput(now: now, timeZone: madrid)
        input.tasks = [
            AssistantTask(id: "presentacion", title: "Preparar presentación de Budgy", project: "Budgy", source: "Todoist", day: nil, estimateMinutes: 60, postponedCount: 4),
            AssistantTask(id: "resumen", title: "Resumen del tema 5 · Redes", project: "Universidad", source: "Notion", day: nil, estimateMinutes: 45),
            AssistantTask(id: "luz", title: "Mirar la factura de la luz", project: "Personal", source: "Notion", day: nil, estimateMinutes: 10),
            AssistantTask(id: "gestoria", title: "Respuesta de la gestoría", project: "Personal", source: "Todoist", day: nil),
            AssistantTask(id: "rust", title: "Aprender Rust", project: "Personal", source: "Notion", day: nil),
        ]
        input.freeSlots = [DateInterval(start: look(9, day: 2), end: look(20, day: 3))]
        let context = AssistantContext(flow: .inbox, input: input)
        let reply = lookReply("Esto propongo.", """
        {"id":"p1","kind":"split","taskID":"presentacion","into":[{"title":"Presentación · guion","minutes":45},{"title":"Presentación · diapositivas","minutes":45}],"summary":"→ dividir: lun 14:00 – 14:45 y mar 11:30 – 12:15","destination":"Todoist"},
        {"id":"p2","kind":"createBlock","taskID":"resumen","start":"\(iso(14.75, day: 2))","end":"\(iso(15.5, day: 2))","summary":"→ lun 14:45 – 15:30","destination":"Google"},
        {"id":"p3","kind":"setDue","taskID":"luz","due":"2025-11-09","summary":"→ mañana, sin hora","destination":"Notion"},
        {"id":"p4","kind":"setLabel","taskID":"gestoria","label":"esperando","summary":"→ esperar · recordar el miércoles","destination":"Todoist"},
        {"id":"p5","kind":"setLabel","taskID":"rust","label":"algun-dia","summary":"→ febrero, tras los exámenes","destination":"Notion"}
        """, context)
        let composer = view.composer
        composer.placeholder = "«La gestoría, mejor el viernes»"
        composer.begin(flow: .inbox, context: context, places: ProposalPlaces(newBlocks: personalCalendar, now: now, timeZone: madrid))
        composer.finish(reply)
        composer.proposals.setChecked("p5", false)
        composer.restore([AssistantMessage(role: .user, text: "Ordena mi bandeja"),
                          AssistantMessage(role: .assistant, text: "Esto propongo. Desmarca lo que no quieras; nada cambia en Todoist ni en Notion hasta que lo apliques:")],
                         anchor: 2, after: "«Viaje a Japón» se queda en Algún día: no cambia nada.")
        view.screen.aiOpen = true
        view.screen.syncBar()
        try view.render(root.appendingPathComponent("bandeja.png"))
        try check("look bandeja: five proposals, four ticked", reply.proposal?.items.count == 5 && composer.proposals.checked.count == 4)
    }

    // Nothing connected: the empty layout and how to connect, no sample content.
    do {
        let view = LookScreen(PlannerState(mode: .threeDays, anchor: lookToday, now: now, calendar: lookCalendar))
        view.column.emptyHint = "Conecta Todoist o Notion para ver tus tareas"
        view.column.captureHint = "⌥Espacio para apuntar"; view.column.onConnect = {}
        view.column.update(items: [], today: lookToday)
        view.screen.setStatus([OrganizerStatusLine(name: "Todoist", note: "sin conectar", tone: .off)])
        try view.render(root.appendingPathComponent("sin-conectar.png"))
        try check("look sin conectar: no notice, the column's hint and «Abrir Ajustes»", view.screen.notice.isHidden && view.column.emptyHint != nil
                  && !view.column.emptyAction.isHidden && view.column.emptyAction.title == "Abrir Ajustes")
    }

    try projectLooks(root, now: now, check)
}

// MARK: Proyectos (A–D) and Ajustes · Proyectos

/// Logos drawn here for the renders: the app reads Ángel's own files at runtime and never ships them.
@MainActor private func fixtureLogo(_ name: String) -> NSImage {
    NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
        switch name {
        case "Budgy":
            NSGradient(colors: [NSColor(srgbRed: 0.35, green: 0.85, blue: 1, alpha: 1), NSColor(srgbRed: 0.2, green: 0.4, blue: 1, alpha: 1),
                                NSColor(srgbRed: 0.75, green: 0.35, blue: 1, alpha: 1)])!.draw(in: NSBezierPath(ovalIn: rect), angle: -60)
            NSColor.white.setStroke()
            for x in [22.0, 42.0] { let eye = NSBezierPath(); eye.appendArc(withCenter: NSPoint(x: x, y: 30), radius: 5, startAngle: 20, endAngle: 160); eye.lineWidth = 3; eye.stroke() }
        case "Universidad":
            NSColor(srgbRed: 0.93, green: 0.93, blue: 0.95, alpha: 1).setFill(); NSBezierPath(ovalIn: rect).fill()
            NSColor(srgbRed: 0.35, green: 0.4, blue: 0.5, alpha: 1).setStroke()
            let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 10, dy: 10)); ring.lineWidth = 5; ring.stroke()
            NSColor(srgbRed: 0.2, green: 0.35, blue: 0.7, alpha: 1).setFill(); NSBezierPath(ovalIn: rect.insetBy(dx: 22, dy: 22)).fill()
        default:
            NSColor(srgbRed: 0.08, green: 0.08, blue: 0.08, alpha: 1).setFill(); NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14).fill()
            NSColor.white.setFill()
            switch name {
            case "Deep Work": NSBezierPath(ovalIn: rect.insetBy(dx: 16, dy: 16)).fill()
            case "T3 Code":
                ("T3" as NSString).draw(at: NSPoint(x: 12, y: 14), withAttributes: [.font: NSFont.systemFont(ofSize: 28, weight: .heavy), .foregroundColor: NSColor.white])
            default:
                let wave = NSBezierPath(); wave.move(to: NSPoint(x: 12, y: 18)); wave.curve(to: NSPoint(x: 52, y: 40), controlPoint1: NSPoint(x: 26, y: 50), controlPoint2: NSPoint(x: 38, y: 10))
                wave.line(to: NSPoint(x: 52, y: 50)); wave.line(to: NSPoint(x: 12, y: 50)); wave.close(); wave.fill()
            }
        }
        return true
    }
}

/// Ángel's eight projects as `organizer.json` lists them; image logos are written to `root/logos` for the run.
@MainActor private func fixtureProjectSettings(_ root: URL) throws -> ProjectSettings {
    let folder = root.appendingPathComponent("logos")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    func file(_ name: String) throws -> String {
        let url = folder.appendingPathComponent(name.replacingOccurrences(of: " ", with: "-") + ".png")
        let image = fixtureLogo(name)
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
        return url.path
    }
    return ProjectSettings(list: [
        .init(name: "Budgy", logo: try file("Budgy")), .init(name: "CutMax", logo: try file("CutMax")),
        .init(name: "Deep Work", logo: try file("Deep Work")), .init(name: "Organizador", icon: "calendar-days"),
        .init(name: "Personal", icon: "fingerprint"), .init(name: "Servidor HP", icon: "server"),
        .init(name: "T3 Code", logo: try file("T3 Code")), .init(name: "Universidad", logo: try file("Universidad")),
    ], lists: ["todoist/Inbox": "Personal"])
}

@MainActor private func projectLooks(_ root: URL, now: Date, _ check: (String, Bool) throws -> Void) throws {
    let settings = try fixtureProjectSettings(root)
    let list = ProjectLogos.projects(settings)
    let today = todayTasks + [task("resenas", "Responder reseñas de la App Store", project: "Budgy", due: "2025-11-08", minutes: 20)]
    let items = today + inboxTasks
    let of = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.project) })
    func column(_ view: LookScreen, filter: Set<String> = [], grouped: Bool = false, scope: String? = nil, committed: Int = 330) {
        view.column.projects = TaskProjects(list: list, of: of, filter: filter, grouped: grouped)
        view.column.update(items: items, today: lookToday,
                           context: TaskColumnContext(activeID: "p3", notes: ["p4": "vence hoy · sin hueco"], alert: filter.isEmpty && !grouped ? riskAlert : nil,
                                                      capacities: [.now: TaskCapacity(committedMinutes: committed, freeMinutes: 60, scope: scope)]))
    }
    /// The calendar's blocks of other projects at 35 % while filtered («Revisión de gastos» is Budgy's).
    func days(_ filter: Set<String>) -> [PlannerItem] {
        let projects = ["b-diseno": "Deep Work", "b-pr": "CutMax", "b-cap4": "Universidad", "b-gastos": "Budgy", "b-gestoria": "Personal"]
        return mainDays().map { item in
            guard !filter.isEmpty, item.kind == .block else { return item }
            var item = item; item.dimmed = !(projects[item.id].map(filter.contains) ?? false); return item
        }
    }
    for dark in [false, true] {
        let suffix = dark ? "-oscuro" : ""
        // A · cerrado, todos juntos.
        do {
            let view = LookScreen(PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: days([]), calendar: lookCalendar), dark: dark)
            column(view)
            try view.render(root.appendingPathComponent("proyectos-a\(suffix).png"))
            try check("look proyectos-a\(suffix): «Todos los proyectos», every task", view.column.filterButton.projects.label == "Todos los proyectos"
                      && !view.column.filterButton.isHidden)
        }
        // B · abierto, Budgy y Universidad marcados.
        do {
            let filter: Set<String> = ["Budgy", "Universidad"]
            let view = LookScreen(PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: days(filter), calendar: lookCalendar), dark: dark)
            column(view, filter: filter, scope: "Budgy y Universidad", committed: 200)
            view.column.openMenu()
            try view.render(root.appendingPathComponent("proyectos-b\(suffix).png"))
            try check("look proyectos-b\(suffix): the menu open over the column, two projects ticked", view.column.projectMenu != nil
                      && view.column.filterButton.projects.label == "Budgy y Universidad")
        }
        // C · solo Budgy: the calendar keeps the other blocks at 35 %.
        do {
            let filter: Set<String> = ["Budgy"]
            let state = PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: days(filter), calendar: lookCalendar)
            let view = LookScreen(state, dark: dark)
            column(view, filter: filter, scope: "Budgy", committed: 20)
            try view.render(root.appendingPathComponent("proyectos-c\(suffix).png"))
            try check("look proyectos-c\(suffix): other projects' blocks at 35 %, Budgy's whole", state.items.filter { $0.kind == .block }.allSatisfy { $0.dimmed == ($0.id != "b-gastos") })
        }
        // D · agrupar por proyecto.
        do {
            let view = LookScreen(PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: days([]), calendar: lookCalendar), dark: dark)
            column(view, grouped: true)
            try view.render(root.appendingPathComponent("proyectos-d\(suffix).png"))
            try check("look proyectos-d\(suffix): grouped by project", view.column.projects.grouped)
        }
        // Ajustes · Proyectos, Budgy chosen; «Compras» has no project.
        do {
            let catalog = ProjectCatalog(settings: settings, notionNames: ["budgy/budgy": "Budgy tasks", "personal/uni": "Universidad"])
            let shopping = (1...4).map { task("compra\($0)", "Compra \($0)", project: "Compras", minutes: 5) }
            let budgyTodoist = task("budgy-t", "Subir la build", project: "Budgy", minutes: 30)
            let panel = OrganizerSettingsPanel(general: OrganizerSettingsView(calendar: NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 400)),
                values: .init(notionWorkspaces: [], closeDayTime: "20:00", mcp: nil, mcpProblem: nil)),
                projects: ProjectSettingsView(catalog: catalog, items: items + shopping + [budgyTodoist]), tab: .projects)
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
            let window = NSWindow(contentRect: panel.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.appearance = appearance
            let backdrop = ThemeBackdrop(frame: panel.frame); backdrop.addSubview(panel); window.contentView = backdrop
            backdrop.layoutSubtreeIfNeeded(); backdrop.displayIfNeeded()
            let bitmap = backdrop.bitmapImageRepForCachingDisplay(in: backdrop.bounds)!
            appearance.performAsCurrentDrawingAppearance { backdrop.cacheDisplay(in: backdrop.bounds, to: bitmap) }
            let url = root.appendingPathComponent("ajustes-proyectos\(suffix).png")
            try bitmap.representation(using: .png, properties: [:])!.write(to: url)
            let view = panel.projects
            try check("look ajustes-proyectos\(suffix): Budgy chosen with Notion and Todoist, «Compras» without project",
                      view.selected == "Budgy" && view.mine.map(\.key) == ["notion/budgy/budgy", "todoist/Budgy"]
                      && view.loose.map(\.key) == ["todoist/Compras"] && view.chooseButtons.count == 1 && !window.isVisible)
        }
    }
}

/// The popover's window colour under the panel, as the shell shows it.
private final class ThemeBackdrop: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { NSColor.windowBackgroundColor.setFill(); bounds.fill() }
}
