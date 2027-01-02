import AppKit
import TasksDomain
@testable import TasksUI

func ids(_ section: TaskSection) -> [String] { section.items.map(\.id) }

func listingChecks(_ checks: Checks) throws {
    let items = dayItems()
    func listing(_ items: [TaskItem], _ context: TaskColumnContext = TaskColumnContext(), open: Bool = false, filling: Bool = false, suggestion: String? = nil,
                 first: (TaskItem) -> Bool = { _ in false }) -> [TaskSection] {
        TaskListing(items: items, today: today, calendar: calendar, context: context, parkedOpen: open, filling: filling, suggestion: suggestion, first: first).sections
    }
    let ordered = ["essay", "invoice", "roadmap", "practice", "meeting", "gestor", "gift", "article"], plain = listing(items)
    try checks.check("«Siguiente» by priority and then by day, «Más tarde» folded and today's done ones",
        plain.map(\.title) == ["Siguiente", "Más tarde · 5 ▸", "Hecho · 1"] && plain.flatMap(ids) == ordered + ["mail"])
    try checks.check("Subtasks go inside their parent", TaskListing(items: items, today: today, calendar: calendar, context: TaskColumnContext(), parkedOpen: false, first: { _ in false })
        .children["essay"]?.map(\.id) == ["outline", "sources", "draft"] && !plain.flatMap(\.items).contains { $0.parentID != nil })
    var busy = TaskColumnContext(activeID: "meeting"); busy.running = ["gestor", "meeting"]; busy.planned = ["roadmap", "gym"]
    busy.started = ["slides", "gift"]; busy.placed = ["later": .next, "invoice": .waiting]
    let working = listing(items, busy, open: true)
    try checks.check("«En curso»: the block in progress, its task first, and what was started, even with a day ahead; «Más tarde» unfolds with what has a day and what does not",
        working.map(\.title) == ["En curso", "Siguiente", "Más tarde · 4 ▾", "Con fecha", "Sin fecha", "Hecho · 1"]
        && working.map(ids) == [["meeting", "gestor", "slides", "gift"], ["essay", "roadmap", "practice", "later", "article"], [], ["gym"], ["invoice", "rust", "quote"], ["mail"]])
    try checks.check("What there is for today, for the notch: not what has another day",
        busy.agenda(items, today: today, calendar: calendar, first: { _ in false }).map(\.id) == ["meeting", "gestor", "slides", "gift", "essay", "roadmap", "practice", "article", "mail"])
    let board = TaskListing(items: [], today: today, calendar: calendar, context: TaskColumnContext(), parkedOpen: false, board: true, first: { _ in false })
    try checks.check("On the board every place stays, empty too, and none is folded", board.sections.map(\.title) == ["Siguiente", "En curso", "Más tarde", "Con fecha", "Sin fecha"])
    // For something of the calendar: under its name, unless it can be done now because he said so, or its day has come.
    var trip = TaskColumnContext(); trip.plans = [TaskPlan(id: "bilbao", title: "Bilbao", when: "jueves 12", day: "2026-11-12", tasks: ["later", "rust", "essay", "gone"]), TaskPlan(id: "empty", title: "Ana", when: "hoy", day: "2026-11-09", tasks: [])]
    trip.placed = ["essay": .next]
    let apart = listing(items, trip, open: true)
    try checks.check("What is for a plan is read under it, and a plan with nothing left is not there", apart.first { $0.plan?.id == "bilbao" }.map(ids).map(Set.init) == ["later", "rust"] && !apart.contains { $0.title == "Ana" }
        && apart.first { $0.title == "Siguiente" }.map(ids)?.contains("essay") == true && apart.filter { $0.title != "Bilbao" }.flatMap(ids).allSatisfy { !["later", "rust"].contains($0) })
    trip.plans[0].day = "2026-11-09"
    try checks.check("On the day of the plan it is for now", listing(items, trip, open: true).first { $0.title == "Siguiente" }.map(ids)?.contains("rust") == true)
    let ghost = task("gestor:g1", "Propuesta sin cargar")
    try checks.check("Gestor's list brings its parked tasks back, and those not loaded yet",
        listing(items, TaskColumnContext(today: TaskToday(order: ["quote", ghost.id], missing: [ghost]))).first { $0.title == "Siguiente" }.map(ids)?.suffix(4) == ["gift", "article", "quote", ghost.id])
    var birthday = task("cumple", "Cumpleaños de Marta", .reminders, due: "2026-11-12"); birthday.repeats = TaskRepeat.yearly
    try checks.check("A yearly reminder is a memo, never a task of the list", !listing(items + [birthday]).flatMap(\.items).contains { $0.id == "cumple" })
    let filling = listing(items, busy, filling: true, suggestion: "practice")
    try checks.check("Filling a gap: the suggestion first and once, then what can still be done",
        filling.first == TaskSection(kind: .suggestion, title: nil, items: items.filter { $0.id == "practice" })
        && filling.flatMap(ids).filter { $0 == "practice" }.count == 1 && !filling.flatMap(ids).contains("meeting") && !filling.contains { $0.kind == .done }
        && filling.map(\.title) == [nil, nil, "Más tarde · 4 ▸"])

    // The days around today are kept: asked for another today or another zone, they are the others.
    var kept = Calendar(identifier: .gregorian); kept.timeZone = TimeZone(identifier: "Europe/Madrid")!; kept.locale = Locale(identifier: "es_ES")
    var far = kept; far.timeZone = TimeZone(identifier: "Pacific/Auckland")!
    let night = ISO8601DateFormatter().date(from: "2026-12-31T22:30:00Z")!, after = night.addingTimeInterval(3600)
    func said(_ today: Date, _ calendar: Calendar) -> [String] { ["2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02"].map { TaskText.day($0, today: today, calendar: calendar) } }
    let around = [said(night, kept), said(after, kept), said(night, far), said(night, kept)]
    try checks.check("«hoy» follows midnight, the year and the zone: \(around)", around == [["ayer", "hoy", "mañana", "2 ene 2027"], ["30 dic 2026", "ayer", "hoy", "mañana"], ["30 dic 2026", "ayer", "hoy", "mañana"], ["ayer", "hoy", "mañana", "2 ene 2027"]])
    let when = [("2026-10-30", "del 30 oct"), ("2026-11-06", "del viernes"), ("2026-11-08", "de ayer"), ("2026-11-09", "hoy"), ("2026-11-10", "mañana"),
                ("2026-11-12", "jueves"), ("2026-11-15", "domingo"), ("2026-11-16", "16 nov"), ("2027-01-03", "3 ene 2027")]
    try checks.check("The date at the right, in words", when.allSatisfy { TaskText.when(TaskDue(date: $0.0), today: today, calendar: calendar) == $0.1 }
        && TaskText.when(TaskDue(date: "2026-11-09", time: "09:30"), today: today, calendar: calendar) == "hoy 9:30"
        && TaskText.when(TaskDue(date: "2026-11-08", time: "17:00"), today: today, calendar: calendar) == "de ayer")
    let essay = items.first { $0.id == "essay" }!
    try checks.check("VoiceOver label carries every datum", TaskText.accessibility(essay, children: items.filter { $0.parentID == "essay" }, state: .undoRefused, today: today, calendar: calendar)
        == "Escribir el ensayo de historia económica. Todoist, Universidad. vence hoy 09:30. prioridad 1. 3 subtareas, 1 hecha. No se puede deshacer: cambió en Todoist")
}

/// Changing a date: what is offered, what it writes and when it cannot be done.
func dateChecks(_ checks: Checks) throws {
    func offered(_ day: Int, due: String? = "2026-11-20") -> [String] {
        let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: 10))!
        return TaskDateMenu.choices(due.map { TaskDue(date: $0) }, repeats: false, today: date, calendar: calendar).map { $0.title + ($0.date.map { " " + $0.suffix(5) } ?? "") }
    }
    try checks.check("Hoy, Mañana, Viernes, Lunes and «Quitar»; a day already offered is not repeated",
        offered(9) == ["Hoy 11-09", "Mañana 11-10", "Viernes 11-13", "Lunes 11-16", "Quitar fecha"] && offered(12, due: nil) == ["Hoy 11-12", "Mañana 11-13", "Lunes 11-16"]
        && offered(13, due: nil) == ["Hoy 11-13", "Mañana 11-14", "Viernes 11-20", "Lunes 11-16"] && offered(15, due: nil) == ["Hoy 11-15", "Mañana 11-16", "Viernes 11-20"])
    let items = Dictionary(uniqueKeysWithValues: dayItems().map { ($0.id, $0) })
    func changes(_ id: String, _ date: String?) -> [TaskChange] { TaskDateMenu.changes(items[id]!, to: date, now: today, calendar: calendar) }
    try checks.check("The new day keeps the hour, unless it has already passed today", changes("practice", "2026-11-10") == [.setDue(TaskDue(date: "2026-11-10", time: "17:00"))]
        && changes("gym", "2026-11-09") == [.setDue(TaskDue(date: "2026-11-09"))] && changes("gestor", "2026-11-09").isEmpty && changes("gestor", nil) == [.setDue(nil)])
    try checks.check("A date takes a task out of «Esperando» first (one status in Notion, the last write stays)",
        changes("quote", "2026-11-10") == [.setLabel(TaskLabels.waiting, add: false), .setDue(TaskDue(date: "2026-11-10"))])
    var daily = items["gestor"]!; daily.repeats = "every day"
    let blocked = TaskDateMenu.items(daily, due: daily.due, refusal: TaskDateMenu.refusal(daily, keepsDates: true), today: today, calendar: calendar, choose: { _ in }, other: {})
    try checks.check("What an origin cannot keep is said instead of offered", blocked.map(\.title) == ["Se repite: cambia su fecha en Todoist"] && !blocked[0].isEnabled
        && TaskDateMenu.refusal(items["roadmap"]!, keepsDates: false) == "Notion Bazar no guarda fechas: elige su propiedad de fecha en Ajustes")

    // The row's other actions.
    func actions(_ action: TaskAction, _ id: String) -> [TaskChange]? { TaskActions.changes(action, items[id]!) }
    try checks.check("«Sin fecha», «Algún día» and «Esperando»: the old bucket and the date leave before the new one arrives",
        actions(.inbox, "gym") == [.setDue(nil)] && actions(.someday, "later") == [.setDue(nil), .setLabel(TaskLabels.someday, add: true)]
        && actions(.someday, "quote") == [.setLabel(TaskLabels.waiting, add: false), .setLabel(TaskLabels.someday, add: true)])
    try checks.check("Only what changes something is offered", TaskActions.available(items["rust"]!) == [.date, .inbox, .priority(1), .priority(2), .priority(3), .edit, .delete]
        && TaskActions.available(items["mail"]!) == [.edit, .delete])
    try checks.check("Keys on a row", ["p", "f", "b", "a", "w", "e", "1", "4", "x"].map { TaskActions.action(forKey: $0, keyCode: 0) }
        == [.plan, .date, .inbox, .someday, .waiting, .edit, .priority(1), .priority(4), nil] && TaskActions.action(forKey: "", keyCode: 51) == .delete)
}
