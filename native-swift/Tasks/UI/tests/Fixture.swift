import AppKit
import TasksDomain
@testable import TasksUI

final class Checks {
    var values: [[String: Any]] = []
    func check(_ name: String, _ result: @autoclosure () throws -> Bool) throws {
        advanced(); fputs(name + "\n", stderr)
        let value = try result(); values.append(["name": name, "passed": value])
        // CHECKS_KEEP_GOING lists every failure of a run instead of stopping at the first one.
        if !value { if ProcessInfo.processInfo.environment["CHECKS_KEEP_GOING"] == nil { throw NSError(domain: name, code: 1) }; fputs("✗ " + name + "\n", stderr) }
    }
}

let calendar: Calendar = {
    var value = Calendar(identifier: .gregorian); value.timeZone = TimeZone(identifier: "Europe/Madrid")!; value.locale = Locale(identifier: "es_ES")
    return value
}()
/// Monday 9 November 2026, 10:00 in Madrid.
let today = calendar.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 10))!

let bazar = TaskOrigin.notion(workspace: "bazar", database: "db-bazar")
let personal = TaskOrigin.notion(workspace: "personal", database: "db-uni")

func task(_ id: String, _ title: String, _ origin: TaskOrigin = .todoist, project: String = "", due: String? = nil, time: String? = nil,
          minutes: Int? = nil, priority: Int = 4, labels: [String] = [], parent: String? = nil, done: Bool = false, postponed: Int = 0) -> TaskItem {
    TaskItem(id: id, origin: origin, originID: "o-" + id, title: title, project: project, priority: priority, labels: labels,
             due: due.map { TaskDue(date: $0, time: time) }, estimateMinutes: minutes, parentID: parent, completed: done,
             version: "1", postponedCount: postponed)
}

/// A day with every group and every row state the column draws.
func dayItems() -> [TaskItem] {
    [
        task("invoice", "Enviar factura de octubre", project: "Tienda", due: "2026-11-06", minutes: 20, priority: 2, postponed: 3),
        task("practice", "Revisar práctica 2 de Voz", personal, project: "Universidad", due: "2026-11-08", time: "17:00", minutes: 60),
        task("essay", "Escribir el ensayo de historia económica", project: "Universidad", due: "2026-11-09", time: "09:30", minutes: 90, priority: 1),
        task("outline", "Esquema", parent: "essay", done: true),
        task("sources", "Buscar fuentes", minutes: 30, parent: "essay"),
        task("draft", "Primer borrador", minutes: 60, parent: "essay"),
        task("meeting", "Preparar reunión de producto", bazar, project: "Producto", due: "2026-11-09", time: "11:00", minutes: 45),
        task("gestor", "Llamar al gestor", project: "Personal", due: "2026-11-09", minutes: 15),
        task("roadmap", "Actualizar roadmap del trimestre", bazar, project: "Producto", due: "2026-11-09", minutes: 30, priority: 3),
        task("mail", "Responder correos", project: "Tienda", due: "2026-11-09", time: "08:30", minutes: 20, done: true),
        task("gym", "Gimnasio", project: "Personal", due: "2026-11-10", time: "08:00", minutes: 60),
        task("slides", "Diapositivas para la defensa", personal, project: "Universidad", due: "2026-11-10", minutes: 120, priority: 2),
        task("later", "Revisar contrato", due: "2026-11-20"),
        task("gift", "Comprar regalo para Lucía", project: "Personal"),
        task("article", "Leer artículo sobre planificación", personal, project: "Lecturas", minutes: 25),
        task("quote", "Presupuesto del diseñador", bazar, project: "Marca", labels: [TaskLabels.waiting]),
        task("rust", "Aprender Rust", project: "Personal", labels: [TaskLabels.someday], postponed: 6),
        task("done-inbox", "Archivar recibos", done: true),
    ]
}

/// A long day for scrolling: `copies` copies of `dayItems()`, each with its own ids («invoice-0», «invoice-1»…) and its
/// own titles (the first copy as written, the others with « · B», « · C»…), so a render never shows the same title twice
/// and a duplicated row would be visible as such.
func paddedDay(_ copies: Int) -> [TaskItem] {
    (0..<copies).flatMap { copy in dayItems().map { item -> TaskItem in
        var value = item; value.id += "-\(copy)"; value.parentID = value.parentID.map { $0 + "-\(copy)" }
        if copy > 0 { value.title += " · " + String(UnicodeScalar(UInt8(65 + copy))) }
        return value } }
}

let dayStates: [String: TaskRowState] = [
    "meeting": .pending, "gestor": .failed("sin conexión"), "roadmap": .conflict, "mail": .undoRefused,
]

/// Hidden borderless window: the column needs one for first responders, never shown.
func host(_ view: NSView, dark: Bool = false) -> NSWindow {
    let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.appearance = NSAppearance(named: .aqua); window.contentView = view
    view.layoutSubtreeIfNeeded()
    return window
}

func snapshot(_ view: NSView, _ url: URL) throws {
    view.layoutSubtreeIfNeeded()
    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}

func descendants(_ view: NSView) -> [NSView] { view.subviews + view.subviews.flatMap(descendants) }

extension TaskColumnView {
    /// A list that was read.
    func update(items: [TaskItem], today: Date, states: [String: TaskRowState] = [:], context: TaskColumnContext = TaskColumnContext()) {
        update(items: .read(items), today: today, states: states, context: context)
    }
}
