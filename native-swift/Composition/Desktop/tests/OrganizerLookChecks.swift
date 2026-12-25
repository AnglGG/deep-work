import AppKit
@testable import DesktopComposition
import TasksDomain
@testable import TasksUI
@testable import PlannerUI

// The approved mockups (Main and its states) rebuilt from the organizer's own views with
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
private let bazar = TaskOrigin.notion(workspace: "bazar", database: "bazar")

private func task(_ id: String, _ title: String, _ origin: TaskOrigin = .todoist, project: String, due: String? = nil, time: String? = nil,
                  minutes: Int? = nil, labels: [String] = [], parent: String? = nil, done: Bool = false, postponed: Int = 0) -> TaskItem {
    TaskItem(id: id, origin: origin, originID: "o-" + id, title: title, project: project, labels: labels,
             due: due.map { TaskDue(date: $0, time: time) }, estimateMinutes: minutes, parentID: parent, completed: done,
             version: "1", postponedCount: postponed)
}

// MARK: Tasks (Tareas.dc.html)

private let todayTasks: [TaskItem] = [
    task("seguro", "Llamar al seguro", project: "Personal", due: "2025-11-06", minutes: 15),
    task("p3", "Práctica 3 · Obra de teatro", university, project: "Universidad", due: "2025-11-08", time: "12:30", minutes: 60),
    task("p3-uno", "Escribir la primera parte", university, project: "Universidad", parent: "p3", done: true),
    task("p3-dos", "Elegir ropa y música", university, project: "Universidad", parent: "p3"),
    task("p3-tres", "Ensayar final", university, project: "Universidad", parent: "p3"),
    task("diseno", "Diseño del organizador", project: "Deep Work", due: "2025-11-08", time: "15:30", minutes: 90),
    task("p4", "Práctica 4 · Obra de teatro", university, project: "Universidad", due: "2025-11-08", minutes: 120),
    task("pr", "Revisar PR de pasarela-pago", project: "Tienda", due: "2025-11-08", time: "17:30", minutes: 30),
    task("cuota", "Pagar la cuota del gimnasio", project: "Personal", due: "2025-11-08", minutes: 5),
    task("sync", "Sincronización de cuentas", bazar, project: "Bazar", due: "2025-11-08", minutes: 120, done: true),
    task("correos", "Correos de Tienda", project: "Tienda", due: "2025-11-08", minutes: 30, done: true),
]
private let inboxTasks: [TaskItem] = [
    task("presentacion", "Preparar presentación de Bazar", project: "Bazar", minutes: 60, postponed: 4),
    task("resumen", "Resumen del tema 5 · Danza", university, project: "Universidad", minutes: 45),
    task("luz", "Mirar la factura de la luz", university, project: "Personal", minutes: 10),
    task("gestoria", "Respuesta de la gestoría", project: "Personal", labels: [TaskLabels.waiting]),
    task("rust", "Aprender Rust", university, project: "Personal", labels: [TaskLabels.someday]),
    task("japon", "Viaje a Japón", university, project: "Personal", labels: [TaskLabels.someday]),
]

/// The block in progress: its task «En curso» on top of the bandeja.
private var running: TaskColumnContext { var context = TaskColumnContext(activeID: "p3"); context.running = ["p3"]; return context }

// MARK: Calendar (Main)

private func event(_ id: String, _ title: String, _ a: Double, _ b: Double, day: Int = 0, sub: String? = "Google") -> PlannerItem {
    PlannerItem(id: id, kind: .event, title: title, start: look(a, day: day), end: look(b, day: day), subtitle: sub)
}
private func block(_ id: String, _ title: String, _ a: Double, _ b: Double, day: Int = 0, depth: PlannerDepth = .deep,
                   session: DateInterval? = nil, real: Int = 0, done: Bool = false, active: Bool = false, sub: String? = nil) -> PlannerItem {
    PlannerItem(id: id, kind: .block, title: title, start: look(a, day: day), end: look(b, day: day), depth: depth, editable: true,
                session: session, realMinutes: real, done: done, active: active, subtitle: sub)
}
/// Today until 12:40 as Main draws it (the morning done, Práctica 3 under way).
private func morning() -> [PlannerItem] {
    // As the composition draws it: the block is titled by its task, so only the other task of its list is a row.
    var running = block("b-p3", "Práctica 3 · Obra de teatro", 12.5, 13.5, session: span(12.5, 12.67), real: 10, active: true,
                        sub: "Elegir ropa y música")
    running.parts = [PlannerBlockPart(id: "p3-dos", title: "Elegir ropa y música", active: true)]
    return [block("b-sync", "Sincronización de cuentas", 9.25, 11.25, session: span(9.33, 11.25), real: 115, done: true),
     block("b-correos", "Correos de Tienda", 11.5, 12, depth: .shallow, session: span(11.5, 12.17), real: 40, done: true),
     running,
     event("comida", "Comida", 14, 15)]
}
private func mainDays() -> [PlannerItem] {
    morning() + [
        block("b-diseno", "Diseño del organizador", 15.5, 17, sub: "Deep Work"),
        block("b-pr", "PR de pasarela-pago", 17.5, 18, depth: .shallow, sub: ""),
        event("futbol", "Fútbol", 19, 20),
        block("b-cap4", "Capítulo 4 · Historia de la Moda", 10, 11.5, day: 1, sub: "Notion"),
        event("familia", "Comida familiar", 14, 16, day: 1),
        event("danza", "Clase · Danza", 9, 10, day: 2),
        block("b-gastos", "Revisión de gastos", 10.5, 12.5, day: 2, sub: "Bazar"),
        block("b-gestoria", "Llamar a la gestoría", 13, 13.5, day: 2, depth: .shallow, sub: ""),
        event("tienda", "Reunión Tienda", 16, 17, day: 2),
    ]
}
/// The organizer screen of one mockup, hosted in a hidden window (never ordered front).
@MainActor private final class LookScreen {
    let column = TaskColumnView(frame: NSRect(x: 0, y: 0, width: OrganizerScreen.columnWidth, height: 848), today: lookToday, calendar: lookCalendar)
    let planner: PlannerView
    let screen: OrganizerScreen
    let window: NSWindow

    init(_ state: PlannerState, dark: Bool = true) {
        planner = PlannerView(state: state)
        screen = OrganizerScreen(column: column, planner: planner)
        screen.drawsWindowButtons = true
        screen.frame = NSRect(x: 0, y: 0, width: 1440, height: 900)
        window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); window.contentView = screen
        screen.setStatus([OrganizerStatusLine(name: "Google", note: "al día", tone: .ok)])
        screen.syncBar()
    }

    /// `scrollTo` nil keeps the planner where a day opens (four hours before now).
    func render(_ url: URL, scrollTo hour: Double? = 7.5) throws {
        screen.layoutSubtreeIfNeeded()
        if let hour { planner.scroll(toHour: hour) } else { planner.scrollToOpening() }
        screen.layoutSubtreeIfNeeded(); screen.displayIfNeeded()
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(screen.bounds.width * 2), pixelsHigh: Int(screen.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = screen.bounds.size
        window.appearance!.performAsCurrentDrawingAppearance { screen.cacheDisplay(in: screen.bounds, to: bitmap) }
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }
}

@MainActor func organizerLookChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let now = look(12 + 40 / 60.0)

    // Hoy (Main): three days, the bandeja with «En curso» on top, hover on «Diseño del organizador».
    do {
        var state = PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: mainDays(), calendar: lookCalendar)
        // Deadline flags (Todoist `deadline`): never at risk now, today and on Monday.
        state.deadlineFlags = [PlannerDeadlineFlag(day: lookToday, title: "Práctica 4 · Obra de teatro", source: "Todoist"),
                           PlannerDeadlineFlag(day: look(0, day: 2), title: "Revisión de gastos", source: "Todoist")]
        let view = LookScreen(state)
        view.column.update(items: todayTasks + inboxTasks, today: lookToday,
                           context: running)
        view.column.showHover("diseno"); view.planner.showHover("b-diseno")
        view.screen.syncBar()
        try view.render(root.appendingPathComponent("hoy.png"))
        try check("look hoy: a deadline flag under today's and Monday's titles", view.planner.deadlines.flags.count == 2)
        try check("look hoy: three days, no notice, the planner beside the column",
                  view.screen.notice.isHidden && !view.screen.planner.isHidden && view.screen.planner.frame.minX == view.screen.column.frame.maxX)
        try check("look hoy: hidden window", !view.window.isVisible)
    }

    // Calendario24h: one day from 0:00 to 24:00; with half an hour in it its hours are tall, and it opens three before now, 9:00 (12:40 − 3 h), and scrolls down to a 23:00–23:59 block.
    do {
        let items = mainDays().filter { $0.start < look(0, day: 1) } + [
            block("b-danza", "Leer el tema 6 · Danza", 21.5, 22.5, sub: "Universidad · 1 h"),
            event("b-backup", "Copia de seguridad", 23, 23 + 59 / 60.0, sub: "Reformas · 23:00 – 23:59"),
        ]
        let view = LookScreen(PlannerState(mode: .day, anchor: lookToday, now: now, items: items, calendar: lookCalendar))
        view.column.update(items: todayTasks + inboxTasks, today: lookToday,
                           context: running)
        view.screen.syncBar()
        try view.render(root.appendingPathComponent("calendario-24h-abre.png"), scrollTo: nil)
        let clip = view.planner.scroll.contentView.bounds, grid = view.planner.grid.frame
        try check("look calendario-24h: opens three hours before now (\(view.planner.grid.geometry.hour(y: clip.minY + 12)), \(view.planner.grid.geometry.hourHeight) pt an hour)", abs(clip.minY - (view.planner.grid.geometry.y(hour: 9) - 12)) < 1)
        try view.render(root.appendingPathComponent("calendario-24h-final.png"), scrollTo: 24)
        let end = view.planner.scroll.contentView.bounds
        try check("look calendario-24h: scrolled to the end the 23:00–23:59 block fits whole", abs(end.maxY - grid.height) < 1
                  && view.planner.grid.geometry.y(look(23 + 59 / 60.0), day: 0) < end.maxY)
    }

    // Reconectar: «Reconectar Google» with its popover open; Google events dashed grey «Google · sin actualizar».
    for dark in [true] {
        let items = mainDays().map { item -> PlannerItem in
            guard item.kind == .event, item.subtitle?.hasPrefix("Google") == true else { return item }
            var stale = item; stale.subtitle = item.subtitle!.replacingOccurrences(of: "Google", with: "Google · sin actualizar"); stale.stale = true
            return stale
        }
        let state = PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: items, calendar: lookCalendar)
        let view = LookScreen(state, dark: dark)
        view.column.update(items: todayTasks + inboxTasks, today: lookToday,
                           context: running)
        view.screen.barNotice = .reconnect
        view.screen.reconnectBox.since = "ayer a las 23:10"
        view.screen.notice.handler()
        view.screen.syncBar()
        try view.render(root.appendingPathComponent(dark ? "reconectar-oscuro.png" : "reconectar.png"))
        try check("look reconectar\(dark ? "-oscuro" : ""): pill, open popover under it, stale events", !view.screen.notice.isHidden
                  && view.screen.notice.title == "Reconectar Google" && view.screen.reconnectOpen && !view.screen.reconnectBox.isHidden
                  && { // The popover hangs under the pill, kept inside the window when the pill sits at its right edge.
                      let pill = view.screen.notice.frame
                      let box = view.screen.reconnectBox.box.offsetBy(dx: view.screen.reconnectBox.frame.minX, dy: view.screen.reconnectBox.frame.minY)
                      return box.maxX <= view.screen.bounds.width && box.minX < pill.maxX && box.maxX > pill.minX && box.minY >= pill.maxY
                  }()
                  && view.planner.state.items.filter(\.stale).count == items.filter(\.stale).count && items.contains(where: \.stale))
    }

    // Hover: every control under the pointer at once, across the bar, the column and the calendar.
    for dark in [true] {
        let state = PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: mainDays(), calendar: lookCalendar)
        let view = LookScreen(state, dark: dark)
        view.column.update(items: todayTasks + inboxTasks, today: lookToday,
                           context: running)
        view.screen.syncBar()
        func feedbacks(_ root: NSView) -> [ControlFeedback] {
            root.trackingAreas.compactMap { $0.owner as? ControlFeedback } + root.subviews.flatMap(feedbacks)
        }
        let controls = feedbacks(view.screen)
        controls.forEach { $0.hover(true) }
        try view.render(root.appendingPathComponent(dark ? "hover-oscuro.png" : "hover.png"), scrollTo: 11)
        try check("look hover\(dark ? "-oscuro" : ""): what the app draws itself shares the hover feedback (\(controls.count) controls)",
                  !controls.isEmpty && controls.allSatisfy { $0.amount == 1 })
        controls.forEach { $0.hover(false) }
    }

    // Narrow: below 1100 px the planner keeps filling the rest; nothing hides.
    do {
        let view = LookScreen(PlannerState(mode: .day, anchor: lookToday, now: now, items: mainDays(), calendar: lookCalendar))
        view.column.update(items: todayTasks + inboxTasks, today: lookToday,
                           context: running)
        view.screen.frame = NSRect(x: 0, y: 0, width: 960, height: 900); view.window.setContentSize(view.screen.frame.size)
        view.screen.syncBar()
        try view.render(root.appendingPathComponent("estrecha.png"))
        try check("look estrecha: at 960 px the column keeps its width and the planner fills the rest", view.screen.column.frame.width == OrganizerScreen.columnWidth
                  && !view.screen.planner.isHidden && view.screen.planner.frame.maxX == 960)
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

    // The list by date: «En curso» (the running block's task) on top, then overdue, today and coming, then «Sin fecha».
    let levels = ["p4": 1, "pr": 1, "presentacion": 2, "seguro": 3]
    let prioritised = (todayTasks + inboxTasks).map { item -> TaskItem in var item = item; item.priority = levels[item.id] ?? item.priority; return item }
    for dark in [true] {
        let view = LookScreen(PlannerState(mode: .day, anchor: lookToday, now: now, items: mainDays(), calendar: lookCalendar), dark: dark)
        view.column.update(items: prioritised, today: lookToday, context: running)
        view.screen.syncBar()
        try view.render(root.appendingPathComponent(dark ? "bandeja-oscuro.png" : "bandeja.png"), scrollTo: 9)
        let sections = view.column.listing.sections
        try check("look bandeja\(dark ? "-oscuro" : ""): «En curso», then by priority (\(sections.map { $0.title ?? "" }))",
                  sections.first?.title == "En curso" && sections[0].items.map(\.id) == ["p3"] && sections.last?.title == "Hecho · 2"
                    && sections.map { $0.title ?? "" } == ["En curso", "P1", "P2", "P3", "Sin prioridad", "Más adelante · 3 ▸", "Hecho · 2"])
        try check("look bandeja\(dark ? "-oscuro" : ""): the running block lists its other task inside it (the one it is titled by is its title)",
                  view.planner.state.items.first { $0.id == "b-p3" }?.parts.map(\.id) == ["p3-dos"])
    }
}

// MARK: Proyectos (A–D) and Ajustes · Proyectos

/// Logos drawn here for the renders: the app reads Ángel's own files at runtime and never ships them.
@MainActor private func fixtureLogo(_ name: String) -> NSImage {
    NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
        switch name {
        case "Bazar":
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

/// Eight projects as `organizer.json` lists them; image logos are written to `root/logos` for the run.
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
        .init(name: "Bazar", logo: try file("Bazar")), .init(name: "Tienda", logo: try file("Tienda")),
        .init(name: "Deep Work", logo: try file("Deep Work")), .init(name: "Organizador", icon: "calendar-days"),
        .init(name: "Personal", icon: "fingerprint"), .init(name: "Reformas", icon: "server"),
        .init(name: "T3 Code", logo: try file("T3 Code")), .init(name: "Universidad", logo: try file("Universidad")),
    ], lists: ["todoist/Inbox": "Personal"])
}

@MainActor private func projectLooks(_ root: URL, now: Date, _ check: (String, Bool) throws -> Void) throws {
    let settings = try fixtureProjectSettings(root)
    let list = ProjectLogos.projects(settings)
    let today = todayTasks + [task("resenas", "Responder reseñas de la App Store", project: "Bazar", due: "2025-11-08", minutes: 20)]
    let items = today + inboxTasks
    let of = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.project) })
    func column(_ view: LookScreen, filter: Set<String> = []) {
        view.column.projects = TaskProjects(list: list, of: of, filter: filter)
        view.column.update(items: items, today: lookToday,
                           context: running)
    }
    /// The calendar's blocks of other projects at 35 % while filtered («Revisión de gastos» is Bazar's).
    func days(_ filter: Set<String>) -> [PlannerItem] {
        let projects = ["b-diseno": "Deep Work", "b-pr": "Tienda", "b-cap4": "Universidad", "b-gastos": "Bazar", "b-gestoria": "Personal"]
        return mainDays().map { item in
            guard !filter.isEmpty, item.kind == .block else { return item }
            var item = item; item.dimmed = !(projects[item.id].map(filter.contains) ?? false); return item
        }
    }
    for dark in [true] {
        let suffix = dark ? "-oscuro" : ""
        // A · cerrado, todos juntos.
        do {
            let view = LookScreen(PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: days([]), calendar: lookCalendar), dark: dark)
            column(view)
            try view.render(root.appendingPathComponent("proyectos-a\(suffix).png"))
            try check("look proyectos-a\(suffix): «Todo», every task", view.column.filterButton.title == "Todo"
                      && !view.column.filterButton.isHidden)
        }
        // B · Bazar y Universidad.
        do {
            let filter: Set<String> = ["Bazar", "Universidad"]
            let view = LookScreen(PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: days(filter), calendar: lookCalendar), dark: dark)
            column(view, filter: filter)
            try view.render(root.appendingPathComponent("proyectos-b\(suffix).png"))
            try check("look proyectos-b\(suffix): the foot names the two projects", view.column.filterButton.title == "Bazar y Universidad")
        }
        // C · solo Bazar: the calendar keeps the other blocks at 35 %.
        do {
            let filter: Set<String> = ["Bazar"]
            let state = PlannerState(mode: .threeDays, anchor: lookToday, now: now, items: days(filter), calendar: lookCalendar)
            let view = LookScreen(state, dark: dark)
            column(view, filter: filter)
            try view.render(root.appendingPathComponent("proyectos-c\(suffix).png"))
            try check("look proyectos-c\(suffix): other projects' blocks at 35 %, Bazar's whole", state.items.filter { $0.kind == .block }.allSatisfy { $0.dimmed == ($0.id != "b-gastos") })
        }
        // Ajustes · Proyectos, Bazar chosen; «Compras» has no project.
        do {
            let catalog = ProjectCatalog(settings: settings, notionNames: ["bazar/bazar": "Bazar tasks", "personal/uni": "Universidad"])
            let shopping = (1...4).map { task("compra\($0)", "Compra \($0)", project: "Compras", minutes: 5) }
            let bazarTodoist = task("bazar-t", "Subir la build", project: "Bazar", minutes: 30)
            let panel = OrganizerSettingsPanel(calendars: NSView(), general: OrganizerSettingsView(
                values: .init(notionWorkspaces: [])),
                projects: ProjectSettingsView(catalog: catalog, items: items + shopping + [bazarTodoist]), tab: .projects)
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
            try check("look ajustes-proyectos\(suffix): Bazar chosen with Notion and Todoist, «Compras» without project",
                      view.selected == "Bazar" && view.mine.map(\.key) == ["notion/bazar/bazar", "todoist/Bazar"]
                      && view.loose.map(\.key) == ["todoist/Compras"] && view.chooseButtons.count == 1 && !window.isVisible)
        }
    }
}

/// The popover's window colour under the panel, as the shell shows it.
private final class ThemeBackdrop: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { NSColor.windowBackgroundColor.setFill(); bounds.fill() }
}
