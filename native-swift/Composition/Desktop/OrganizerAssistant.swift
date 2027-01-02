import Foundation
import Contracts
import CalendarDomain
import TasksDomain
import CaptureDomain
import RoutinesDomain
import PlannerUI
import DayDomain
import SyncDomain
import AppShell
import NativeApp

// The door for an AI outside the app (`integrations/mcp`): it reads the day and asks for changes over the local control
// channel. There is no AI here. Every change becomes the same orders the iPhone sends (`SyncOp`) and goes through the same
// executor (`OrganizerSync`): all of it or nothing, once, with one «Deshacer» in the app that the channel can use too.
// Titles are data: nothing here interprets them.
// Keys and texts of the answers are in Spanish because the AI reads them and repeats them to Ángel.

// MARK: Orders

private extension SyncDue {
    init(_ due: TaskDue) { self.init(day: due.date, time: due.time) }
}
private extension SyncSpan {
    init(_ span: DateInterval) { self.init(start: span.start, end: span.end) }
}

/// Why nothing was done: a code for the client and a sentence that says what to do next.
struct AssistantProblem: Error, Equatable {
    let code: String, message: String
    /// Why, for Ángel: without what the AI should do next.
    var reason: String?
    init(_ code: String, _ message: String, reason: String? = nil) { self.code = code; self.message = message; self.reason = reason }
    static let changed = AssistantProblem("dia_cambiado", "El día ha cambiado desde que lo leíste y no se ha tocado nada. Llama a ver_dia, rehaz el plan con lo nuevo y vuelve a pedir organizar.")
}

/// What a request carries besides its operation (every field optional: the handler says what is missing).
struct AssistantRequest: Decodable {
    var dia: String?, revision: String?, plan: String?, cambios: [Change]?
    /// The days of `assistant_time`, both of them in.
    var desde: String?, hasta: String?
    /// Blocks he did without measuring them.
    var bloques: [String]?
    var texto: String?, titulo: String?, fecha: String?, hora: String?, duracion_min: Int?, proyecto: String?, prioridad: Int?
    var tareas: [String]?, hecha: Bool?, accion: String?, bloque: String?, tarea: String?
    /// The same thing noted twice on purpose.
    var otra_igual: Bool?
    /// What to take back: the «cambio» its own thread was given.
    var cambio: String?
    struct Change: Decodable {
        var accion: String
        var dia: String?, bloque: String?, tarea: String?, tareas: [String]?, titulo: String?
        var inicio: String?, fin: String?, duracion_min: Int?, desde: String?, hasta: String?, fecha: String?
    }
}

/// `StoredValue` out of plain Swift values; nil entries are left out.
private func json(_ value: Any?) -> StoredValue {
    switch value {
    case let value as StoredValue: value
    case let value as Bool: .bool(value)
    case let value as Int: .integer(Int64(value))
    case let value as String: .string(value)
    case let value as [String: Any?]: .object(value.compactMapValues { $0 }.mapValues { json($0) })
    case let value as [Any]: .array(value.map { json($0) })
    default: .null
    }
}
/// nil for an empty list, so the answer does not carry it.
private func some<T>(_ list: [T]) -> [T]? { list.isEmpty ? nil : list }

// MARK: The day as it is

/// One local day: what takes time in it and what of it may move.
@MainActor private struct AssistantDay {
    let key: String, range: DateInterval, items: [PlannerItem], events: [String: CalendarEvent], reading: OrganizerReading, read: SyncReading
    /// Changes only when something of the day does (also when today is another day), never with the clock or the timer.
    let revision: String

    init(_ organizer: DesktopOrganizer, _ key: String, _ range: DateInterval) throws {
        self.key = key; self.range = range
        let reading = organizer.read(range)
        self.reading = reading
        items = OrganizerPlan.items(reading, now: organizer.now()).filter { $0.end > range.start && $0.start < range.end }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        events = Dictionary(reading.events.map { ($0.eventID, $0) }, uniquingKeysWith: { a, _ in a })
        // What the executor compares before touching anything, and which day today is.
        let span = SyncSpan(start: range.start, end: range.end)
        read = try organizer.orders().picture(of: span).reading(span, day: key)
        revision = key + "." + RoutineDays.key(organizer.now(), organizer.calendar).suffix(2) + read.version
    }

    func item(_ id: String) -> PlannerItem? { items.first { $0.id == id } }
    /// Ángel's own block, alone in it, not repeated and not worked yet: the only thing a plan may move or take away.
    func movable(_ item: PlannerItem) -> Bool { stretches(item) && !item.active && item.session == nil && item.start >= range.start }
    /// The block under way may also end earlier or later.
    func stretches(_ item: PlannerItem) -> Bool {
        guard item.kind == .block, let event = events[item.id] else { return false }
        return event.ownedWithoutGuests && !event.recurrent && event.meetURL.isEmpty && !event.isSegment && !reading.stale
            && (reading.worked[item.id] == nil || item.active) && !item.finished
    }
    /// Why it does not: the first reason, in words for the AI.
    func whyNot(_ item: PlannerItem) -> String {
        guard item.kind != .event, let event = events[item.id] else { return "es una reunión o un evento" }
        if item.finished { return "ya está trabajado" }
        if event.shared { return "tiene invitados: cámbialo en el Mac" }
        if event.hasRoom { return "tiene una sala reservada: cámbialo en el Mac" }
        if !event.meetURL.isEmpty { return "tiene una videollamada: cámbialo en el Mac" }
        if event.recurrent { return "se repite: cámbialo en el Mac" }
        return item.active ? "está en marcha: solo se puede estirar" : "ya tiene tiempo medido"
    }
    var slots: [DaySlot] {
        items.filter { $0.occupiedEnd > $0.start }.map { DaySlot(id: $0.id, start: $0.start, end: $0.occupiedEnd, fixed: !movable($0)) }
    }
}

// MARK: Assistant

/// Plans shown and not applied yet, and what was done with its undo. In memory: closing the app forgets both.
@MainActor final class OrganizerAssistant {
    fileprivate struct Plan {
        let id: String, title: String, ops: [SyncOp], summary: [String: Any?], revisions: [String: String], reading: [SyncReading]
        /// The first hour it writes: past it, the plan is stale.
        let earliest: Date?
        var done: Receipt?
        /// The same plan is the same order, however many times it is applied.
        let order = UUID().uuidString
    }
    /// One thing done, with its only undo (the app's button and the channel share it).
    @MainActor fileprivate final class Receipt {
        let id = String(UUID().uuidString.prefix(8)).lowercased(), title: String, order: String, token = UUID()
        /// What it was about, to say what is taken back.
        let about: String, ops: [SyncOp]
        private(set) var undone = false
        /// Its undo has not reached its origin yet.
        private(set) var waiting: String?
        private var running = false
        private let action: () async throws -> String?
        init(_ title: String, _ about: String, _ order: String, _ ops: [SyncOp], _ action: @escaping () async throws -> String?) { self.title = title; self.about = about; self.order = order; self.ops = ops; self.action = action }
        func withdraw() { undone = true }
        func undo() async -> AssistantProblem? {
            guard !undone else { return AssistantProblem("ya_deshecho", "«\(about)» ya estaba deshecho. No hay que hacer nada más.") }
            guard !running else { return AssistantProblem("ocupado", "Ya se está deshaciendo. Espera un momento y mira el día con ver_dia.") }
            running = true; defer { running = false }
            do { waiting = try await action(); undone = true; return nil }
            catch { return error as? AssistantProblem ?? AssistantProblem("no_deshecho", "No se ha podido deshacer. Mira el día con ver_dia.") }
        }
    }
    unowned let organizer: DesktopOrganizer
    private var plans: [Plan] = [], receipts: [Receipt] = [], busy = false
    /// How long an answer waits for Google before saying it is still on its way.
    var patience: TimeInterval = 10

    init(_ organizer: DesktopOrganizer) { self.organizer = organizer }

    private var now: Date { organizer.now() }
    private var calendar: Calendar { organizer.calendar }
    private var tasks: OrganizerTasks { organizer.tasks }

    func answer(_ operation: String, _ request: AssistantRequest) async throws -> StoredValue {
        for _ in 0..<100 where !organizer.ready || tasks.refreshedAt == nil { try? await Task.sleep(nanoseconds: 50_000_000) }
        guard organizer.ready else { throw AssistantProblem("arrancando", "Deep Work se está abriendo. Vuelve a intentarlo en unos segundos.") }
        switch operation {
        case "assistant_day": return json(try await day(request))
        case "assistant_search": return json(try search(request))
        case "assistant_time": return json(try await time(request))
        case "assistant_plan": return json(try await preview(request))
        default: break
        }
        // Everything below writes: one at a time, each in its turn (two threads of T3 may ask at once).
        for _ in 0..<400 where busy { try? await Task.sleep(nanoseconds: 50_000_000) }
        guard !busy else { throw AssistantProblem("ocupado", "Hay otro cambio en marcha. Espera un momento, mira el día con ver_dia y repite solo si no está hecho.") }
        busy = true; defer { busy = false }
        switch operation {
        case "assistant_apply": return json(try await apply(request))
        case "assistant_note": return json(try await note(request))
        case "assistant_gather": return json(try await gather(request))
        case "assistant_change": return json(try await amend(request))
        case "assistant_complete": return json(try await complete(request))
        case "assistant_work": return json(try await work(request))
        case "assistant_claim": return json(try await claim(request))
        case "assistant_undo": return json(try await undo(request))
        default: throw AssistantProblem("unknown_operation", "Operación desconocida.")
        }
    }

    // MARK: Reading

    private func dayKey(_ text: String?) throws -> String {
        let today = RoutineDays.key(now, calendar)
        guard let text = text?.trimmingCharacters(in: .whitespaces).lowercased(), !text.isEmpty, text != "hoy" else { return today }
        let offset = ["ayer": -1, "mañana": 1, "manana": 1, "pasado mañana": 2, "pasado manana": 2][text]
        if let offset { return RoutineDays.key(calendar.date(byAdding: .day, value: offset, to: now)!, calendar) }
        guard text.count == 10, let date = RoutineDays.date(text, calendar), RoutineDays.key(date, calendar) == text else {
            throw AssistantProblem("fecha_no_valida", "«\(text)» no es un día. Usa AAAA-MM-DD, «hoy» o «mañana».")
        }
        return text
    }

    /// Reads a day once the calendar has it (a day never seen may take a moment to arrive).
    private func load(_ key: String, writing: Bool = false) async throws -> (AssistantDay, String, lacks: String?) {
        let start = calendar.startOfDay(for: RoutineDays.date(key, calendar)!)
        let range = DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start)!), (status, lacks) = await arrived(range)
        if writing, status != "ready" {
            // The connection is fine: what is missing is this Mac's.
            if let lacks { throw AssistantProblem("calendario_no_disponible", "No se ha cambiado nada, porque el día no se ve entero. Calendarios del Mac: \(lacks).") }
            throw status == "signin" ? AssistantProblem("google_sin_sesion", "Google pide volver a entrar. Dile a Ángel que pulse «Reconectar Google» en Deep Work; hasta entonces no se puede cambiar el día.")
                : status == "loading" ? AssistantProblem("calendario_cargando", "El calendario de ese día aún se está cargando. Vuelve a intentarlo en unos segundos.")
                : AssistantProblem("calendario_no_disponible", "Deep Work no puede escribir en el calendario ahora. Dile a Ángel que mire la conexión en Ajustes.")
        }
        return (try AssistantDay(organizer, key, range), status, lacks)
    }
    /// How the calendar has those days, once it has answered, and what this Mac's calendars do not let it see.
    private func arrived(_ range: DateInterval) async -> (status: String, lacks: String?) {
        var status = "", lacks: String?
        for _ in 0..<80 {
            let query = organizer.runtime.calendar.events(in: CalendarRange(start: range.start, end: range.end))
            status = query.status; lacks = query.gap == nil ? nil : query.error
            guard status == "loading" else { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return (status, lacks)
    }

    private func clock(_ date: Date, in range: DateInterval? = nil) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let text = String(format: "%02d:%02d", parts.hour!, parts.minute!)
        // Another day than the one being read is said, except midnight at its end.
        guard let range, date < range.start || date > range.end else { return date == range?.end ? "24:00" : text }
        return RoutineDays.key(date, calendar) + " " + text
    }
    private func hours(_ span: DateInterval) -> String {
        let range = calendar.dateInterval(of: .day, for: span.start)
        return clock(span.start) + "–" + clock(span.end, in: range)
    }
    private func hours(_ slot: DaySlot) -> String { hours(DateInterval(start: slot.start, end: slot.end)) }

    /// Open tasks: overdue, today, upcoming, no date; same day by priority (PLAN, regla 7).
    private func sorted(_ items: [TaskItem]) -> [TaskItem] {
        func key(_ item: TaskItem) -> (String, Int, String, String) {
            (item.due?.date ?? "9999", (1...3).contains(item.priority) ? item.priority : 4, item.due?.time ?? "99", item.title)
        }
        return items.sorted { key($0) < key($1) }
    }
    private func value(_ item: TaskItem, today: String) -> [String: Any?] {
        ["tarea": item.id, "titulo": item.title, "proyecto": organizer.catalog.project(item) ?? item.project.nilIfEmpty, "origen": OrganizerText.source(item),
         "fecha": item.due?.date, "hora": item.due?.time, "atrasada": item.due.map { $0.date < today } == true && !item.completed ? true : nil,
         "prioridad": (1...3).contains(item.priority) ? item.priority : nil, "duracion_min": item.estimateMinutes, "hecha": item.completed ? true : nil,
         "pendiente": organizer.sync?.onItsWay(task: item.id) == true ? true : nil]
    }
    /// Blocks still ahead that already hold a task.
    private func placed() -> [String: (title: String, start: Date)] {
        var result: [String: (String, Date)] = [:]
        let ended = organizer.endedBlocks()
        for event in organizer.knownEvents where !ended.contains(event.eventID) {
            guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > now else { continue }
            for id in organizer.checklist(event) where result[id].map({ $0.1 > start }) ?? true { result[id] = (DesktopOrganizer.blockName(event, tasks), start) }
        }
        return result
    }

    /// Where work may be offered: 8:00–22:00, from the next five minutes if it is today. A block can still be asked for at any hour.
    private func bounds(_ range: DateInterval) -> DateInterval? {
        let open = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: range.start)!, close = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: range.start)!
        let soon = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 300).rounded(.up) * 300)
        let from = max(open, soon)
        return from < close ? DateInterval(start: from, end: close) : nil
    }

    private func day(_ request: AssistantRequest) async throws -> [String: Any?] {
        let (day, status, lacks) = try await load(try dayKey(request.dia))
        let today = RoutineDays.key(now, calendar), items = day.items
        let sessions = OrganizerPlan.sessions(day.reading, now: now, blockIDs: [:])
        func minutes(_ session: OrganizerPlan.Session) -> Int { Int(OrganizerPlan.clip(session.worked, day.range).reduce(0) { $0 + $1.duration } / 60) }

        let blocks = items.filter { $0.kind == .block }.map { item -> [String: Any?] in
            let list = (day.events[item.id].map(organizer.checklist) ?? []).map { id -> [String: Any?] in
                let task = tasks.item(id: id)
                return ["tarea": id, "titulo": task?.title ?? "(ya no está)", "hecha": task?.completed == true ? true : nil]
            }
            let state = item.active ? (organizer.openSession?.phase == "paused" ? "en_pausa" : "en_marcha") : item.finished ? "terminado"
                : item.end <= now ? "pasado_sin_medir" : item.start <= now ? "deberia_estar_en_marcha" : "previsto"
            return ["bloque": item.id, "titulo": item.title.nilIfEmpty ?? "Sin título", "inicio": clock(item.start, in: day.range), "fin": clock(item.end, in: day.range),
                    "minutos": Int(item.end.timeIntervalSince(item.start) / 60), "estado": state, "trabajado_min": item.realMinutes > 0 ? item.realMinutes : nil,
                    "proyecto": item.project, "tareas": some(list), "se_puede_mover": day.movable(item)]
        }
        let events = items.filter { $0.kind == .event }.map { item -> [String: Any?] in
            ["titulo": item.title.nilIfEmpty ?? "Sin título", "inicio": clock(item.start, in: day.range), "fin": clock(item.end, in: day.range), "calendario": item.account]
        }
        let gaps = bounds(day.range).map { DayGaps.free(in: day.slots, from: $0.start, to: $0.end) } ?? []

        var running: [String: Any?]?
        if let session = organizer.openSession {
            let snapshot = organizer.runtime.sessions.snapshot(), task = organizer.focusTask(session.id)
            running = ["titulo": session.objective, "bloque": organizer.sessionBlock(session), "tarea": task, "titulo_tarea": task.flatMap { tasks.item(id: $0)?.title },
                       "estado": session.phase == "paused" ? "en_pausa" : "en_marcha", "trabajado_min": Int(snapshot.elapsedMs / 60000),
                       "quedan_min": session.overtimeFromMs == nil && session.mode == "timer" ? Int((snapshot.remainingMs / 60000).rounded(.up)) : nil,
                       "pasado_de_su_hora": session.overtimeFromMs != nil ? true : nil]
        }
        let held = placed(), open = sorted(organizer.workTasks.filter { !$0.completed }), shown = open.prefix(80)
        let list = shown.map { item -> [String: Any?] in
            var row = value(item, today: today)
            if let block = held[item.id] { row["en_bloque"] = DesktopOrganizer.blockLabel(block.start, now: now, calendar: calendar) + " · " + block.title }
            return row
        }
        let limit = RoutineDays.key(calendar.date(byAdding: .day, value: 7, to: day.range.start)!, calendar)
        var notices = OrganizerPlan.allDayItems(day.reading).filter { $0.end > day.range.start && $0.start < day.range.end }.map { ["titulo": $0.title, "tipo": "todo_el_dia", "fecha": day.key] as [String: Any?] }
        for item in sorted(tasks.items.filter { !$0.completed }) {
            guard let date = OrganizerDeadlines.isDeadline(item) ? item.due?.date : item.deadline, date <= limit else { continue }
            notices.append(["titulo": item.title, "tipo": "entrega", "fecha": date, "hora": OrganizerDeadlines.isDeadline(item) ? item.due?.time : nil, "tarea": item.id,
                            "atrasada": date < today ? true : nil])
        }
        let done = tasks.items.filter { item in
            guard item.completed, let at = organizer.state.tasksDone[item.id] ?? item.completedAt.flatMap(CalendarDates.parse) else { return false }
            return day.range.contains(at) && at < day.range.end
        }
        let worked = sessions.filter { minutes($0) > 0 }.sorted { $0.start < $1.start }
        var problems = unread()
        if status == "signin" { problems.append("Google pide volver a entrar: los eventos son los últimos leídos y el día no se puede cambiar. Ángel tiene que pulsar «Reconectar Google» en Deep Work.") }
        else if status != "ready" { problems.append(lacks.map(Self.missing) ?? "El calendario no está disponible (\(status)): puede faltar algo en el día.") }
        if organizer.runtime.calendar.unsent { problems.append("Hay cambios del calendario que Google aún no tiene. Deep Work sigue con ellos.") }
        return ["ahora": RoutineDays.key(now, calendar) + " " + clock(now), "dia": day.key, "es_hoy": day.key == today, "revision": day.revision,
                "en_marcha": running, "bloques": blocks, "eventos": events,
                "huecos": gaps.map { ["inicio": clock($0.start), "fin": clock($0.end), "minutos": Int($0.duration / 60)] as [String: Any?] },
                "tareas": list, "tareas_sin_mostrar": open.count > shown.count ? open.count - shown.count : nil,
                "avisos": some(notices), "planes": some(ahead()), "antes_sin_medir": day.key == today ? lately() : nil,
                "hecho": ["tareas": done.map { ["tarea": $0.id, "titulo": $0.title] as [String: Any?] },
                          "sesiones": worked.map { ["titulo": $0.title, "inicio": clock($0.start, in: day.range), "minutos": minutes($0)] as [String: Any?] },
                          "trabajado_min": worked.reduce(0) { $0 + minutes($1) }] as [String: Any?],
                "problemas": some(problems)]
    }

    /// What is ahead in the calendar that takes days, and what each lacks: also weeks away, or it would be found out the week it comes.
    private func ahead() -> [[String: Any?]] {
        organizer.plans(now).prefix(20).compactMap { event in
            guard let plan = organizer.orderedPlan(event) else { return nil }
            return ["titulo": event.title, "fecha": plan.due.day, "hasta": plan.until, "falta": some((plan.tasks ?? []).filter { !$0.done }.map { ["tarea": $0.id, "titulo": $0.title] as [String: Any?] })]
        }
    }
    /// Which origins could not be read. Not read is not empty: the AI would say that there is nothing, or write a task down twice.
    private func unread() -> [String] {
        var problems = tasks.sourceErrors.sorted { $0.key < $1.key }.map { "\($0.key): no se pudo actualizar (\($0.value)); sus tareas pueden estar atrasadas." }
        for origin in organizer.services.origins ?? [] where origin.locked { problems.append("\(origin.name): \(origin.off ?? "no se pudo leer"). Sus tareas pueden faltar o estar atrasadas.") }
        if tasks.missing == nil { problems.append("Deep Work aún no ha leído las tareas: pueden faltar.") }
        return problems
    }

    /// What was worked in some days, by what it was, and always beside it what went by without measuring: the total alone would be false.
    private func time(_ request: AssistantRequest) async throws -> [String: Any?] {
        let today = RoutineDays.key(now, calendar), last = min(try dayKey(request.hasta), today)
        func start(_ key: String) -> Date { calendar.startOfDay(for: RoutineDays.date(key, calendar)!) }
        let first = try request.desde.map { try dayKey($0) } ?? RoutineDays.key(calendar.date(byAdding: .day, value: -6, to: start(last))!, calendar)
        guard first <= last else { throw AssistantProblem("rango_no_valido", first > today ? "Ese día aún no ha llegado: no hay tiempo que contar." : "«desde» va después de «hasta».") }
        let range = DateInterval(start: start(first), end: calendar.date(byAdding: .day, value: 1, to: start(last))!)
        guard calendar.dateComponents([.day], from: range.start, to: range.end).day! <= 31 else { throw AssistantProblem("rango_largo", "Pide como mucho 31 días de una vez.") }
        let (status, lacks) = await arrived(range), reading = organizer.read(range)
        let events = Dictionary(reading.events.map { ($0.eventID, $0) }, uniquingKeysWith: { a, _ in a })
        // What he marked as his own is not work, measured or not.
        func personal(_ block: String?) -> Bool { block.flatMap { reading.kinds[$0] }.map { ["personal", "hidden"].contains($0) } ?? false }
        let sessions = OrganizerPlan.sessions(reading, now: now, blockIDs: Dictionary(reading.events.map { ($0.planKey, $0.eventID) }, uniquingKeysWith: { a, _ in a }))
            .filter { !personal($0.blockID) }.map { ($0, OrganizerPlan.clip($0.worked, range)) }.filter { !$0.1.isEmpty }
        func minutes(_ parts: [DateInterval]) -> Int { Int((parts.reduce(0) { $0 + $1.duration } / 60).rounded()) }
        /// Only what its tasks say, and all of them the same: never taken from a title.
        func project(_ session: OrganizerPlan.Session?, _ block: String?) -> String? {
            let list = [session?.taskID].compactMap { $0 } + (session.flatMap { organizer.state.focusSwitches[$0.id] } ?? []).compactMap(\.taskID) + (block.flatMap { events[$0] }.map(organizer.checklist) ?? [])
            let names = Set(list.compactMap { tasks.item(id: $0) }.map { organizer.catalog.project($0) ?? $0.project })
            return names.count == 1 ? names.first?.nilIfEmpty : nil
        }
        struct Kind: Hashable { var title: String, project: String? }
        var worked: [Kind: [DateInterval]] = [:]
        for (session, parts) in sessions { worked[Kind(title: session.title.nilIfEmpty ?? "Sin título", project: project(session, session.blockID)), default: []] += parts }
        func days(_ parts: [DateInterval]) -> [String] {
            // A stretch over midnight is of both days.
            Set(parts.flatMap { [RoutineDays.key($0.start, calendar), RoutineDays.key($0.end.addingTimeInterval(-1), calendar)] }).sorted()
        }
        let measured = sessions.flatMap(\.1), byHand = minutes(sessions.filter(\.0.manual).flatMap(\.1))
        let missed = unmeasured(range, reading)
        let total = minutes(measured), lost = missed.count, waste = minutes(missed.flatMap(\.1)), trouble = trouble(status, lacks)
        func said(_ minutes: Int) -> String { minutes == 0 ? "nada" : OrganizerText.duration(minutes) }
        // With days that could not be read, none is not «ninguno».
        let gone = lost == 0 ? trouble.isEmpty ? "Ningún bloque pasado sin medir." : "No se sabe cuántos bloques pasaron sin medir: el calendario no se ha podido leer bien."
            : (trouble.isEmpty ? "" : "Al menos ") + (lost == 1 ? "1 bloque pasado sin medir" : "\(lost) bloques pasados sin medir") + " (\(said(waste)))."
        return ["desde": first, "hasta": last, "resumen": "Medido: \(said(total)). " + gone,
                "medido_min": total, "de_eso_apuntado_a_mano_min": byHand > 0 ? byHand : nil,
                "medido": worked.sorted { (-minutes($0.value), $0.key.title) < (-minutes($1.value), $1.key.title) }.map { kind, parts -> [String: Any?] in
                    ["titulo": kind.title, "proyecto": kind.project, "minutos": minutes(parts), "dias": days(parts)] },
                "sin_medir_bloques": trouble.isEmpty ? lost : nil, "sin_medir_min": trouble.isEmpty ? waste : nil,
                "sin_medir": missed.prefix(60).map { item, parts -> [String: Any?] in
                    ["bloque": item.id, "titulo": item.title.nilIfEmpty ?? "Sin título", "proyecto": project(nil, item.id), "dia": RoutineDays.key(item.start, calendar),
                     "inicio": clock(item.start), "fin": clock(item.end), "minutos": minutes(parts)] },
                "en_marcha": organizer.openSession != nil && last == today ? "Lo medido incluye lo que lleva el bloque de ahora." : nil,
                "como_contarlo": "Di siempre lo medido y, al lado, cuántos bloques pasaron sin medir. No los sumes ni los des por hechos: pueden ser trabajo sin medir u otra cosa. "
                    + "Las reuniones y lo que se repite no salen, así que lo que falte no es tiempo libre. «proyecto» solo sale cuando lo dicen sus tareas; si agrupas por el título, di que es una suposición tuya.",
                "problemas": some(trouble + unread())]
    }
    /// Past blocks of work with nothing measured, each with its hours but those another session has: counted already.
    private func unmeasured(_ range: DateInterval, _ reading: OrganizerReading) -> [(item: PlannerItem, free: [DateInterval])] {
        let taken = OrganizerPlan.sessions(reading, now: now, blockIDs: [:]).flatMap(\.worked).sorted { $0.start < $1.start }
        return OrganizerPlan.items(reading, now: now).compactMap { item in
            guard item.kind == .block, !["personal", "hidden"].contains(reading.kinds[item.id] ?? ""), !item.active, !item.finished, item.session == nil,
                  item.end <= now, item.end > range.start, item.start < range.end else { return nil }
            var parts: [DateInterval] = [], cursor = max(item.start, range.start)
            for span in taken where span.end > cursor && span.start < item.end {
                if span.start > cursor { parts.append(DateInterval(start: cursor, end: span.start)) }
                cursor = max(cursor, span.end)
            }
            if cursor < min(item.end, range.end) { parts.append(DateInterval(start: cursor, end: min(item.end, range.end))) }
            parts.removeAll { $0.duration < 60 }
            return parts.isEmpty ? nil : (item, parts)
        }
    }
    /// The last of the three days before today with blocks that went by without measuring. Only what is known already: nothing waits for it.
    private func lately() -> [String: Any?]? {
        let today = calendar.startOfDay(for: now), range = DateInterval(start: calendar.date(byAdding: .day, value: -3, to: today)!, end: today)
        guard organizer.runtime.calendar.events(in: CalendarRange(start: range.start, end: range.end)).status == "ready" else { return nil }
        let missed = unmeasured(range, organizer.read(range)).map { ($0.item, $0.free, RoutineDays.key($0.item.start, calendar)) }
        guard let last = missed.map(\.2).max() else { return nil }
        let own = missed.filter { $0.2 == last }
        return ["dia": last, "cuantos": own.count,
                "bloques": own.prefix(12).map { ["bloque": $0.0.id, "titulo": $0.0.title.nilIfEmpty ?? "Sin título", "inicio": clock($0.0.start), "fin": clock($0.0.end)] as [String: Any?] },
                "siguiente": "Solo si estáis repasando u organizando el día: pregunta una vez cuáles hizo, de los que parezcan trabajo, y cuenta con lo_hice los que diga. En otras preguntas no lo saques."]
    }
    /// What the calendar may lack, in words.
    private func trouble(_ status: String, _ lacks: String?) -> [String] {
        if status == "signin" { return ["Google pide volver a entrar: los bloques son los últimos leídos y puede faltar alguno."] }
        return status == "ready" ? [] : [lacks.map(Self.missing) ?? "El calendario no está disponible (\(status)): pueden faltar bloques sin medir."]
    }
    /// One of Google's may be missing too: chosen by the id this Mac gave it, it is not known by another.
    private static func missing(_ lacks: String) -> String { "Calendarios del Mac: \(lacks). Aquí sale lo que se ha podido leer; puede faltar algo, también de Google." }

    private func search(_ request: AssistantRequest) throws -> [String: Any?] {
        let words = OrganizerDeadlines.folded(request.texto ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { throw AssistantProblem("falta_texto", "Di qué palabras buscar en «texto».") }
        func matches(_ text: String) -> Bool { let text = OrganizerDeadlines.folded(text); return words.allSatisfy(text.contains) }
        let today = RoutineDays.key(now, calendar), held = placed()
        let found = tasks.items.filter { matches([$0.title, $0.project, organizer.catalog.project($0) ?? "", $0.notes ?? ""].joined(separator: " ")) }
        func rows(_ items: [TaskItem]) -> [[String: Any?]] {
            items.prefix(20).map { item in
                var row = value(item, today: today)
                row["notas"] = item.notes.flatMap(\.nilIfEmpty).map { String($0.prefix(300)) }
                if let block = held[item.id] { row["en_bloque"] = DesktopOrganizer.blockLabel(block.start, now: now, calendar: calendar) + " · " + block.title }
                return row
            }
        }
        let blocks = organizer.knownEvents.filter { !$0.isSegment && !$0.cancelled && !$0.declined && matches($0.title) }
            .compactMap { event in CalendarDates.parse(event.start).flatMap { start in CalendarDates.parse(event.end).map { (event, start, $0) } } }
            .sorted { abs($0.1.timeIntervalSince(now)) < abs($1.1.timeIntervalSince(now)) }.prefix(20)
            .map { event, start, end -> [String: Any?] in
                let own = OrganizerPlan.isBlock(event, kind: organizer.runtime.calendar.workKind(event))
                return ["titulo": event.title, "tipo": own ? "bloque" : "evento", "bloque": own ? event.eventID : nil, "dia": RoutineDays.key(start, calendar),
                        "inicio": event.allDay ? nil : clock(start), "fin": event.allDay ? nil : clock(end)]
            }
        let sessions = organizer.runtime.sessions.records().filter { $0.phase == "finished" && matches($0.objective + " " + ($0.result ?? "")) }
            .sorted { $0.startedAt > $1.startedAt }.prefix(20).map { record -> [String: Any?] in
                ["titulo": record.objective, "dia": CalendarDates.parse(record.startedAt).map { RoutineDays.key($0, calendar) }, "minutos": Int(record.elapsedMs / 60000),
                 "nota": record.result.flatMap(\.nilIfEmpty).map { String($0.prefix(300)) }]
            }
        let open = sorted(found.filter { !$0.completed }), done = found.filter(\.completed)
        return ["tareas": rows(open), "tareas_hechas": rows(done), "calendario": Array(blocks), "sesiones_hechas": Array(sessions),
                "hay_mas": max(open.count, done.count) > 20 ? true : nil,
                "problemas": some(unread()),
                "alcance": "Tareas abiertas y las hechas que Deep Work guarda, calendario de los días ya leídos y todas las sesiones de trabajo."]
    }

    // MARK: Planning

    private func moment(_ text: String, _ range: DateInterval, _ what: String) throws -> Date {
        if text == "24:00" { return range.end }
        guard let minutes = OrganizerDeadlines.minutes(text), let date = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: range.start) else {
            throw AssistantProblem("hora_no_valida", "\(what): «\(text)» no es una hora. Usa HH:MM en 24 h, por ejemplo 16:30.")
        }
        return date
    }
    private func length(_ minutes: Int?, _ what: String) throws -> TimeInterval? {
        guard let minutes else { return nil }
        guard (5...720).contains(minutes) else { throw AssistantProblem("duracion_no_valida", "\(what): la duración va de 5 a 720 minutos.") }
        return TimeInterval(minutes * 60)
    }
    private func openTask(_ id: String, _ what: String) throws -> TaskItem {
        guard let item = tasks.item(id: id) else { throw AssistantProblem("tarea_desconocida", "\(what): no existe la tarea «\(id)». Usa el valor «tarea» que dan ver_dia o buscar, no el título.") }
        guard !item.completed else { throw AssistantProblem("tarea_hecha", "\(what): «\(item.title)» ya está hecha. Quítala del plan.") }
        return item
    }

    /// Works out a whole plan without touching anything: what is asked for by hour takes its place first (jumping over
    /// meetings and what is under way), the rest of the day is pushed once by `DayPush`, and tasks without an hour go last,
    /// into the gaps that are left.
    private func preview(_ request: AssistantRequest) async throws -> [String: Any?] {
        let key = try dayKey(request.dia), today = RoutineDays.key(now, calendar)
        guard let changes = request.cambios, !changes.isEmpty else { throw AssistantProblem("sin_cambios", "Falta «cambios»: una lista con al menos un cambio.") }
        guard changes.count <= 40 else { throw AssistantProblem("demasiados_cambios", "Como mucho 40 cambios por plan. Divide el plan.") }
        guard key >= today else { throw AssistantProblem("dia_pasado", "El \(key) ya pasó: solo se organizan hoy y los días siguientes.") }
        guard let revision = request.revision, !revision.isEmpty else { throw AssistantProblem("falta_revision", "Falta «revision»: llama antes a ver_dia con ese día y copia su «revision».") }
        var days: [String: AssistantDay] = [key: try await load(key, writing: true).0]
        guard days[key]!.revision == revision else { throw AssistantProblem.changed }
        for change in changes { let other = try change.dia.map(dayKey) ?? key; if days[other] == nil, change.accion != "fecha" {
            guard other >= today else { throw AssistantProblem("dia_pasado", "El \(other) ya pasó: solo se organizan hoy y los días siguientes.") }
            days[other] = try await load(other, writing: true).0
        } }
        let home = days[key]!, held = placed(), minute = calendar.dateInterval(of: .minute, for: now)!.start

        struct Wanted { var id: String, title: String, day: String, start: Date, length: TimeInterval, tasks: [String]; var isNew: Bool }
        var wanted: [Wanted] = [], stretched: [(id: String, end: Date)] = [], later: [(title: String, tasks: [String], day: String, length: TimeInterval, exact: Bool, from: Date?, to: Date?, what: String)] = []
        var removed: Set<String> = [], touched: Set<String> = [], dues: [SyncOp] = [], clashes: [String] = [], placedNow: Set<String> = [], notes: [String] = []
        var lines: [[String: Any?]] = []

        func block(_ change: AssistantRequest.Change, _ what: String, stretching: Bool = false) throws -> PlannerItem {
            guard let id = change.bloque, let item = home.item(id), item.kind != .session else {
                throw AssistantProblem("bloque_desconocido", "\(what): no hay ese bloque el \(key). Usa el valor «bloque» que da ver_dia de ese día.")
            }
            guard stretching ? home.stretches(item) : home.movable(item) else {
                throw AssistantProblem("no_se_toca", "\(what): «\(item.title)» no se puede cambiar (\(home.whyNot(item))). Quita ese cambio y organiza alrededor.")
            }
            guard touched.insert(id).inserted else { throw AssistantProblem("repetido", "\(what): «\(item.title)» ya tiene otro cambio en este plan. Deja solo uno.") }
            return item
        }
        func ahead(_ date: Date, _ what: String) throws {
            guard date >= minute else { throw AssistantProblem("hora_pasada", "\(what): esa hora ya pasó; son las \(clock(now)). Elige una hora posterior.") }
        }
        func take(_ ids: [String], _ what: String) throws -> [TaskItem] {
            try ids.map { id in
                let item = try openTask(id, what)
                guard placedNow.insert(id).inserted else { throw AssistantProblem("repetido", "\(what): «\(item.title)» aparece dos veces en el plan. Déjala una vez.") }
                if let block = held[id], !removed.contains(where: { home.events[$0].map(organizer.checklist)?.contains(id) == true }) {
                    clashes.append("«\(item.title)» ya estaba en «\(block.title)» (\(DesktopOrganizer.blockLabel(block.start, now: now, calendar: calendar))): quedará en los dos.")
                }
                return item
            }
        }

        // Removals first, so the rest sees their time free whatever the order asked.
        for (index, change) in changes.enumerated() where change.accion == "quitar" {
            let item = try block(change, "Cambio \(index + 1) (quitar)"); removed.insert(item.id)
        }
        for (index, change) in changes.enumerated() {
            let what = "Cambio \(index + 1) (\(change.accion))", target = try change.dia.map(dayKey) ?? key
            switch change.accion {
            case "quitar": break
            case "mover":
                let item = try block(change, what), range = days[target]!.range
                // Without an hour it keeps its own, on the other day.
                guard change.inicio != nil || target != key else { throw AssistantProblem("falta_hora", "\(what): falta «inicio» (HH:MM) o un «dia» distinto.") }
                let start = try moment(change.inicio ?? clock(item.start), range, what); try ahead(start, what)
                wanted.append(Wanted(id: item.id, title: item.title, day: target, start: start, length: try length(change.duracion_min, what) ?? item.end.timeIntervalSince(item.start),
                                     tasks: home.events[item.id].map(organizer.checklist) ?? [], isNew: false))
            case "estirar":
                let item = try block(change, what, stretching: true)
                guard let end = try change.fin.map({ try moment($0, home.range, what) }) ?? length(change.duracion_min, what).map({ item.start.addingTimeInterval($0) }) else {
                    throw AssistantProblem("falta_fin", "\(what): falta «fin» (HH:MM) o «duracion_min».")
                }
                try ahead(end, what)
                guard end.timeIntervalSince(item.start) >= 300 else { throw AssistantProblem("hora_no_valida", "\(what): el fin tiene que ir al menos 5 min después del inicio (\(clock(item.start))).") }
                stretched.append((item.id, end))
            case "crear":
                let range = days[target]!.range, list = try take((change.tareas ?? []) + (change.tarea.map { [$0] } ?? []), what)
                guard let text = change.inicio else { throw AssistantProblem("falta_hora", "\(what): falta «inicio» (HH:MM). Para que Deep Work elija el hueco usa «colocar».") }
                let start = try moment(text, range, what); try ahead(start, what)
                let title = try name(change.titulo ?? (list.isEmpty ? nil : organizer.automaticBlockName(for: list.map(\.id))), what)
                let end = try change.fin.map { try moment($0, range, what) }
                if let end, end.timeIntervalSince(start) < 300 { throw AssistantProblem("hora_no_valida", "\(what): el fin tiene que ir después del inicio.") }
                wanted.append(Wanted(id: UUID().uuidString, title: title, day: target, start: start, length: try end.map { $0.timeIntervalSince(start) } ?? length(change.duracion_min, what) ?? 3600,
                                     tasks: list.map(\.id), isNew: true))
            case "colocar":
                let ids = (change.tareas ?? []) + (change.tarea.map { [$0] } ?? [])
                guard !ids.isEmpty else { throw AssistantProblem("falta_tarea", "Elige al menos una tarea para el bloque.") }
                let range = days[target]!.range
                _ = try take(ids, what)
                let title = try name(change.titulo ?? organizer.automaticBlockName(for: ids), what)
                later.append((title, ids, target, try length(change.duracion_min, what) ?? 3600, change.duracion_min != nil,
                              try change.desde.map { try moment($0, range, what) }, try change.hasta.map { try moment($0, range, what) }, what))
            case "fecha":
                guard let id = change.tarea else { throw AssistantProblem("falta_tarea", "\(what): falta «tarea».") }
                let task = try openTask(id, what)
                guard let text = change.fecha else { throw AssistantProblem("falta_fecha", "\(what): falta «fecha» (AAAA-MM-DD, «hoy», «mañana» o «sin fecha»).") }
                let date = ["sin fecha", "ninguna", ""].contains(text.lowercased()) ? nil : try dayKey(text)
                if let date, date < today { throw AssistantProblem("dia_pasado", "\(what): el \(date) ya pasó.") }
                guard !dues.contains(where: { if case .setDue(id, _, _) = $0 { true } else { false } }) else { throw AssistantProblem("repetido", "\(what): esa tarea ya cambia de fecha en este plan.") }
                let to = date.map { TaskDue(date: $0, time: task.due?.date == $0 ? task.due?.time : nil) }
                guard to != task.due else { notes.append("«\(task.title)» ya tenía esa fecha."); continue }
                dues.append(.setDue(task: id, from: task.due.map(SyncDue.init), to: to.map(SyncDue.init)))
                lines.append(["que": "cambia_fecha", "tarea": id, "titulo": task.title, "antes": task.due?.date ?? "sin fecha", "despues": date ?? "sin fecha"])
            default: throw AssistantProblem("accion_desconocida", "\(what): las acciones son crear, colocar, mover, estirar, quitar y fecha.")
            }
        }

        // Each day on its own: hours asked for, one push, then the gaps.
        var ops: [SyncOp] = [], result: [String: [DaySlot]] = [:], names: [String: String] = [:], finals: [Wanted] = [], earliest: Date?
        for day in days.values { for item in day.items { names[item.id] = item.title.nilIfEmpty ?? "Sin título" } }
        for want in wanted { names[want.id] = want.title }
        for (dayKey, day) in days.sorted(by: { $0.key < $1.key }) {
            let moved = Set(wanted.map(\.id)), original = day.slots
            var slots = original.filter { !removed.contains($0.id) && !moved.contains($0.id) }
            var held = slots.filter(\.fixed)
            func clash(_ start: Date, _ end: Date) -> String? {
                held.filter { $0.start < end && $0.end > start }.min { $0.start < $1.start }.map { "«\(names[$0.id] ?? "otro bloque")» (\(hours($0)))" }
            }
            // A stretched block keeps its start: it is settled before the ones that look for a place.
            for (id, end) in stretched where dayKey == key {
                guard let index = slots.firstIndex(where: { $0.id == id }) else { continue }
                var slot = slots[index]; slot.fixed = false
                let others = held.filter { $0.id != id }
                guard let new = DayPush.resize(id, to: end, in: others + [slot], now: now, dayEnd: day.range.end, minimum: 300)?.slots.first(where: { $0.id == id }) else {
                    throw AssistantProblem("no_cabe", "«\(names[id]!)» no se puede estirar hasta las \(clock(end)).")
                }
                if new.end < end { clashes.append("«\(names[id]!)» solo llega hasta las \(clock(new.end, in: day.range)): después está \(clash(new.end, end) ?? "el final del día").") }
                slots[index] = DaySlot(id: id, start: new.start, end: new.end, fixed: true)
                held.removeAll { $0.id == id }; held.append(slots[index])
            }
            for want in wanted.filter({ $0.day == dayKey }).sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
                let end = want.start.addingTimeInterval(want.length), hit = clash(want.start, end)
                let slot = DaySlot(id: want.id, start: want.start, end: end)
                guard let new = DayPush.move(want.id, to: want.start, in: held + [slot], now: minute, dayEnd: day.range.end)?.slots.first(where: { $0.id == want.id }) else {
                    throw AssistantProblem("no_cabe", "«\(want.title)» no cabe el \(dayKey) desde las \(clock(want.start)) antes de medianoche. Acórtalo, ponlo antes o pásalo a otro día.")
                }
                if let hit { clashes.append("«\(want.title)» se pidió a las \(clock(want.start)) y queda a las \(clock(new.start)): choca con \(hit).") }
                held.append(DaySlot(id: want.id, start: new.start, end: new.end, fixed: true)); slots.append(held.last!)
            }
            // The rest of the day makes room once.
            if let anchor = slots.last(where: { slot in slot.fixed && (wanted.contains { $0.id == slot.id } || stretched.contains { $0.id == slot.id }) }) {
                let free = slots.map { $0.id == anchor.id ? DaySlot(id: $0.id, start: $0.start, end: $0.end) : $0 }
                guard let arranged = DayPush.resize(anchor.id, to: anchor.end, in: free, now: minute, dayEnd: day.range.end, minimum: 300) else { throw AssistantProblem.changed }
                slots = arranged.slots
                // Nothing is taken out of the day for it: only «quitar» does that.
                for id in arranged.overflow {
                    guard let item = day.item(id), let slot = original.first(where: { $0.id == id }) else { continue }
                    clashes.append("«\(item.title)» (\(hours(slot))) no cabe más tarde y se queda a su hora: se pisa con otro.")
                }
            }
            for place in later where place.day == dayKey {
                let bound = bounds(day.range), from = max(place.from ?? bound?.start ?? day.range.end, minute), to = place.to ?? bound?.end ?? day.range.end
                let gaps = from < to ? DayGaps.free(in: slots, from: from, to: to, minimum: 900) : []
                // A length asked for is respected; without one, an hour or what the gap gives.
                let least = place.exact ? place.length : min(place.length, 1800)
                guard let span = DayGaps.place(in: gaps, after: from, lasting: place.length, minimum: least) else {
                    throw AssistantProblem("no_cabe", "\(place.what): no queda un hueco de \(Int(least / 60)) min para «\(place.title)» el \(dayKey) entre las \(clock(from)) y las \(clock(to, in: day.range)). Acórtala, quita algo o pásala a otro día.")
                }
                let id = UUID().uuidString
                names[id] = place.title
                slots.append(DaySlot(id: id, start: span.start, end: span.end, fixed: true))
                finals.append(Wanted(id: id, title: place.title, day: dayKey, start: span.start, length: span.duration, tasks: place.tasks, isNew: true))
            }
            result[dayKey] = slots.sorted { ($0.start, $0.id) < ($1.start, $1.id) }

            // What differs from the day as it is.
            for slot in result[dayKey]! {
                let span = DateInterval(start: slot.start, end: slot.end)
                if let want = (wanted + finals).first(where: { $0.id == slot.id && $0.isNew }) {
                    ops.append(.createBlock(id: want.id, title: want.title, span: SyncSpan(span), tasks: blockTasks(want.tasks)))
                    lines.append(["que": "crea", "titulo": want.title, "dia": dayKey, "despues": hours(span), "tareas": some(want.tasks)])
                    earliest = min(earliest ?? slot.start, slot.start)
                } else if let item = home.item(slot.id) ?? day.item(slot.id), case let old = DateInterval(start: item.start, end: item.end), old != span, original.first(where: { $0.id == slot.id }).map({ $0.start != slot.start || $0.end != slot.end }) ?? true {
                    ops.append(.changeBlock(id: slot.id, from: SyncSpan(old), to: SyncSpan(span)))
                    let asked = touched.contains(slot.id)
                    lines.append(["que": asked ? (old.start == span.start ? "estira" : "mueve") : "empuja", "bloque": slot.id, "titulo": names[slot.id], "dia": dayKey == key ? nil : dayKey,
                                  "antes": hours(old), "despues": hours(span)])
                    if old.start != span.start { earliest = min(earliest ?? slot.start, slot.start) }
                    // A task's day follows its block to another day, as when it is dragged there.
                    let list = home.events[slot.id].map(organizer.checklist) ?? []
                    if dayKey != key { for task in list.compactMap({ tasks.item(id: $0) }) where task.due?.date == key && !task.completed {
                        if !dues.contains(where: { if case .setDue(task.id, _, _) = $0 { true } else { false } }) { dues.append(.setDue(task: task.id, from: task.due.map(SyncDue.init), to: SyncDue(day: dayKey, time: task.due?.time))) }
                    } }
                }
            }
        }
        for item in home.items where removed.contains(item.id) {
            let span = DateInterval(start: item.start, end: item.end)
            ops.append(.removeBlock(id: item.id, title: item.title, span: SyncSpan(span), tasks: blockTasks(home.events[item.id].map(organizer.checklist) ?? [])))
            lines.append(["que": "quita", "bloque": item.id, "titulo": item.title, "antes": hours(span)])
        }
        // The origins of the tasks first: if one refuses, the calendar has not been touched.
        ops = dues + ops
        guard !ops.isEmpty else { throw AssistantProblem("sin_cambios", "Ese plan deja el día como está. No hay nada que aplicar.") }

        let id = String(UUID().uuidString.prefix(8)).lowercased()
        var summary: [String: Any?] = ["cambios": lines, "choques": some(clashes), "notas": some(notes)]
        summary["como_queda"] = result.sorted { $0.key < $1.key }.map { dayKey, slots -> [String: Any?] in
            ["dia": dayKey, "horas": slots.map { hours($0) + " " + (names[$0.id] ?? "") }]
        }
        plans.append(Plan(id: id, title: ops.count == 1 ? "Día organizado: 1 cambio." : "Día organizado: \(ops.count) cambios.", ops: ops, summary: summary,
                          revisions: days.mapValues(\.revision), reading: days.values.map(\.read), earliest: earliest))
        if plans.count > 20 { plans.removeFirst(plans.count - 20) }
        summary["plan"] = id
        summary["aplicado"] = false
        summary["siguiente"] = "Nada ha cambiado todavía. Enseña a Ángel cómo queda y, con su visto bueno, llama a aplicar_plan con este «plan»."
        return summary
    }

    private func blockTasks(_ ids: [String]) -> [SyncBlockTask] {
        ids.map { id in let item = tasks.item(id: id); return SyncBlockTask(id: id, title: item?.title ?? "", done: item?.completed == true) }
    }
    private func name(_ text: String?, _ what: String) throws -> String {
        let title = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw AssistantProblem("falta_titulo", "\(what): falta «titulo».") }
        guard title.count <= 180 else { throw AssistantProblem("titulo_largo", "\(what): el título no puede pasar de 180 caracteres.") }
        return title
    }

    private func apply(_ request: AssistantRequest) async throws -> [String: Any?] {
        guard let index = plans.firstIndex(where: { $0.id == request.plan }) else {
            throw AssistantProblem("plan_desconocido", "Ese plan no existe o Deep Work se ha reiniciado. Llama a ver_dia y vuelve a pedir organizar.")
        }
        let plan = plans[index]
        if let done = plan.done {
            guard !done.undone else { throw AssistantProblem("plan_deshecho", "Ese plan se aplicó y luego se deshizo. Si Ángel lo quiere de nuevo, llama a ver_dia y a organizar otra vez.") }
            if organizer.sync?.going(plan.order) == true {
                return plan.summary.merging(["aplicado": true, "repetido": true, "cambio": done.id, "pendiente": Self.stillGoing, "siguiente": Self.onItsWay]) { $1 }
            }
            return plan.summary.merging(["aplicado": true, "repetido": true, "cambio": done.id, "siguiente": "Ya estaba aplicado: no se ha hecho dos veces."]) { $1 }
        }
        // The executor compares the days again right before writing.
        for (key, revision) in plan.revisions { guard try await load(key, writing: true).0.revision == revision else { throw AssistantProblem.changed } }
        if let earliest = plan.earliest, earliest < now.addingTimeInterval(-300) {
            throw AssistantProblem("hora_pasada", "El plan empezaba a las \(clock(earliest)) y ya son las \(clock(now)). Llama a ver_dia y vuelve a pedir organizar.")
        }
        let (receipt, waiting) = try await run(plan.ops, id: plan.order, reading: plan.reading, title: plan.title)
        if let index = plans.firstIndex(where: { $0.id == plan.id }) { plans[index].done = receipt }
        return plan.summary.merging(["aplicado": true, "cambio": receipt.id, "pendiente": waiting,
            "siguiente": waiting != nil ? Self.onItsWay : "Hecho. Ángel ve «Deshacer» en Deep Work; también puedes llamar a deshacer."]) { $1 }
    }

    // MARK: Noting

    private static let stillGoing = "Aún no ha llegado a su sitio. Deep Work sigue con ello."
    private static let onItsWay = "Guardado en el Mac, pero aún no ha llegado a su sitio: dilo así. No lo repitas ni lo lleves a otro sitio: Deep Work sigue con ello."

    /// The same thing asked again soon (an answer that never arrived, also with the app closed in between) is written once,
    /// and it is said. What was noted is in the order's own id, which the log on disk remembers, and the task («id») and the
    /// block («id-b») it made are named after it: taken away since by any other way, it is not a repetition.
    private func again(_ key: String, _ name: String, _ request: AssistantRequest, listed: Bool = true, at start: Date? = nil) throws -> [String: Any?]? {
        let sync = try organizer.orders()
        guard request.otra_igual != true, let (id, at, waiting) = sync.desk.last(Self.noteID(key), since: now.addingTimeInterval(-600)) else { return nil }
        let made = String(id.dropFirst(Self.noteID(key).count)), task = listed && sync.task(made) != nil
        let block = start.map { sync.block(made + "-b", near: $0) != nil } ?? false
        // Sent, and its answer lost: it is not in the list, and asked for again it would be twice.
        let going = waiting || sync.going(id) || listed && sync.onItsWay(task: made)
        if !going {
            guard task || block else { return nil }
            if task, start != nil, !block {
                return ["apuntado": name, "repetido": true, "tarea": made, "siguiente": "Su tarea ya está en la lista, pero no tiene bloque: se quitó. Si Ángel lo quiere otra vez, ponlo con organizar y esa tarea."]
            }
        }
        if going || block && organizer.runtime.calendar.unsent {
            return ["apuntado": name, "repetido": true, "pendiente": Self.stillGoing, "siguiente": Self.onItsWay]
        }
        return ["apuntado": name, "repetido": true, "apuntado_a_las": clock(at),
                "siguiente": "Ya estaba apuntado a las \(clock(at)) y no se ha escrito otra vez: díselo a Ángel. Si quiere dos iguales, repite con otra_igual."]
    }
    private static func noteID(_ key: String) -> String {
        // FNV-1a: the same in every launch.
        "apuntar-" + String(key.utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }, radix: 16) + "-"
    }

    /// Something that takes days, with what has to be done for it; or more to do for one that is there already, by its name.
    private func gather(_ request: AssistantRequest) async throws -> [String: Any?] {
        let what = "Apuntar un plan", name = try name(request.titulo, what), said = try (request.tareas ?? []).map { try self.name($0, what) }, today = RoutineDays.key(now, calendar)
        // A task there is already, by its «tarea»: it goes inside as it is, and is not written again.
        var seen = Set<String>()
        let there = said.compactMap { organizer.tasks.item(id: $0) }.filter { seen.insert($0.id).inserted }, things = said.filter { organizer.tasks.item(id: $0) == nil }
        let first = try request.fecha.map(dayKey), last = try request.hasta.map(dayKey), known = organizer.plans(now).first { CaptureSense.same($0.title, name) }
        guard said.count <= 30 else { throw AssistantProblem("demasiadas", "\(what): como mucho 30 tareas.") }
        guard first != nil || known != nil else { throw AssistantProblem("falta_fecha", "No hay ningún plan «\(name)» en el calendario: di «fecha» para crearlo.") }
        if let first, max(first, last ?? "") < today { throw AssistantProblem("dia_pasado", "El \(first) ya pasó. Di un día de hoy en adelante.") }
        if let first, let last, last < first { throw AssistantProblem("fechas_al_reves", "«hasta» no puede ser antes que «fecha».") }
        guard things.isEmpty || organizer.services.createIn != nil else { throw AssistantProblem("sin_origen", "No hay dónde guardar tareas. Dile a Ángel que conecte Todoist, Notion o Recordatorios en Ajustes.") }
        // Asked again because its answer was lost: what is inside already is not written twice.
        let plan = known.flatMap(organizer.orderedPlan), inside = plan?.tasks?.map(\.title) ?? [], fresh = things.filter { thing in !inside.contains { CaptureSense.same($0, thing) } }
        let sense = CaptureSense(plans: first.map { [.init(name: known?.title ?? name, day: $0, until: last)] } ?? [], tasks: fresh.map { .init(title: $0, plan: known?.title ?? name) })
        let brought = there.filter { task in plan?.tasks?.contains { $0.id == task.id } != true }
        let ops = organizer.ops(sense, into: known?.title ?? name, brought.map { SyncBlockTask(id: $0.id, title: $0.title) })
        guard !ops.isEmpty else { return ["apuntado": known?.title ?? name, "repetido": true, "siguiente": "Ya estaba así: no se ha escrito otra vez."] }
        let (receipt, waiting) = try await run(ops, title: "«\(known?.title ?? name)» en el calendario", about: known?.title ?? name)
        return ["apuntado": known?.title ?? name, "donde": "calendario, todo el día", "fecha": first, "hasta": last, "dentro": some(brought.map(\.title) + fresh), "ya_estaban": some(there.filter { task in !brought.contains { $0.id == task.id } }.map(\.title) + things.filter { !fresh.contains($0) }), "pendiente": waiting, "cambio": receipt.id,
                "siguiente": waiting != nil ? Self.onItsWay : "Hecho. El iPhone le recordará lo que falta antes de ese día. Para quitarlo, deshacer."]
    }

    /// One field, as in the app: with an hour it goes to the calendar; with a day, to the list with its date; with neither, to the list.
    private func note(_ request: AssistantRequest) async throws -> [String: Any?] {
        let today = RoutineDays.key(now, calendar), what = "Apuntar"
        var title = request.titulo, day = try request.fecha.map(dayKey), time = request.hora.map { $0.count == 4 ? "0" + $0 : $0 }, minutes = request.duracion_min, project: CaptureProject?, repeats: String?, priority = request.prioridad
        let context = organizer.captureContext()
        if let text = request.texto?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            let parse = CaptureParser.parse(text, context: context)
            switch parse.intent {
            case let .createTask(task):
                // The hour came in its own field: the text is still a block's, and its «30 min» is how long it lasts.
                if time != nil, let said = CaptureParser.timed(text, context: context) {
                    title = title ?? said.title; day = day ?? said.day; minutes = minutes ?? said.durationMinutes
                }
                title = title ?? task.title; day = day ?? task.day; project = task.project; priority = priority ?? task.priority; repeats = task.repeats
            case let .createBlock(block):
                title = title ?? block.title; day = day ?? block.day; time = time ?? block.time; minutes = minutes ?? block.durationMinutes
            case .none: throw AssistantProblem("no_entendido", (parse.notice ?? "No se entiende el texto") + ". Prueba con los campos titulo, fecha y hora.")
            case let .createBirthday(birthday):
                let key = "cumple\u{1F}" + birthday.title + "\u{1F}" + birthday.day
                if let same = try again(key, birthday.title, request) { return same }
                let id = UUID().uuidString
                let (receipt, waiting) = try await run([.addReminder(SyncReminder(id: id, title: birthday.title, due: SyncDue(day: birthday.day), yearly: true))], id: Self.noteID(key) + id, title: "Te lo recordaré cada año.", about: birthday.title, code: "no_guardado")
                return ["apuntado": birthday.title, "donde": "Que no se te olvide (Recordatorios)", "fecha": birthday.day, "cada_ano": true, "pendiente": waiting, "cambio": receipt.id, "siguiente": waiting != nil ? Self.onItsWay : "Hecho. Para quitarlo, deshacer."]
            default: throw AssistantProblem("no_admitido", "Eso es una búsqueda, no algo que apuntar. Usa buscar, o apunta una tarea con «titulo» y «fecha».")
            }
        }
        let name = try name(title, what)
        if let priority, !(1...4).contains(priority) { throw AssistantProblem("prioridad_no_valida", "La prioridad va de 1 (urgente) a 4 (ninguna).") }
        if let wanted = request.proyecto?.trimmingCharacters(in: .whitespaces), !wanted.isEmpty {
            // A thread knows it by its folder's name: «mi-proyecto» is «Mi proyecto».
            func bare(_ name: String) -> String { OrganizerDeadlines.folded(name).filter { $0.isLetter || $0.isNumber } }
            let asked = bare(wanted), known = context.projects
            guard let found = known.first(where: { bare($0.name) == asked }) else {
                // Part of a name is only proposed: in the wrong project a task is worse than in none.
                let near = asked.isEmpty ? [] : known.filter { bare($0.name).contains(asked) }, hint = near.count == 1 ? " ¿«\(near[0].name)»?" : ""
                throw AssistantProblem("proyecto_desconocido", "No hay un proyecto «\(wanted)».\(hint) Los que hay: \(known.map(\.name).joined(separator: ", ")). No se ha apuntado nada: repite con uno de ellos solo si está claro que es ese; si no, sin proyecto.")
            }
            project = found
        }
        _ = try length(minutes, what)
        if time != nil, day == nil { day = today }
        if let day, day < today { throw AssistantProblem("dia_pasado", "El \(day) ya pasó. Di un día de hoy en adelante.") }

        let key = [name, day ?? "", time ?? "", project?.name ?? "", String(priority ?? 4), String(minutes ?? 0)].joined(separator: "\u{1F}")
        // A block carries no list or priority: when they are asked for, the task is written and the block is its time.
        let listed = project != nil || (1...3).contains(priority ?? 4), hour = try time.map { try moment($0, calendar.dateInterval(of: .day, for: RoutineDays.date(day ?? today, calendar)!)!, what) }
        if let same = try again(key, name, request, listed: time == nil || listed, at: hour) { return same }

        var ops: [SyncOp] = [], made: String?, clash: [String] = [], span: DateInterval?
        let id = UUID().uuidString
        if time == nil || listed {
            guard organizer.services.createIn != nil || project != nil else { throw AssistantProblem("sin_origen", "No hay dónde guardar tareas. Dile a Ángel que conecte Todoist, Notion o Recordatorios en Ajustes.") }
            made = id
            // How long is the block's: as a task's estimate it goes only when it was asked for (a Notion board may have nowhere to keep it).
            ops.append(.createTask(id: id, title: name, due: day.map { SyncDue(day: $0) }, detail: SyncTaskDetail(project: project?.name, priority: priority, minutes: request.duracion_min, repeats: repeats)))
        }
        if let time, let day {
            let read = try await load(day, writing: true).0, start = try moment(time, read.range, what)
            guard start >= calendar.dateInterval(of: .minute, for: now)!.start else { throw AssistantProblem("hora_pasada", "Las \(time) del \(day) ya pasaron; son las \(clock(now)). Di otra hora.") }
            let whole = DateInterval(start: start, duration: TimeInterval((minutes ?? 60) * 60)); span = whole
            clash = read.items.filter { $0.kind != .session && $0.start < whole.end && $0.occupiedEnd > whole.start }.map { "Coincide con «\($0.title)» (\(clock($0.start))–\(clock($0.end)))." }
            ops.append(.createBlock(id: id + "-b", title: name, span: SyncSpan(whole), tasks: made.map { [SyncBlockTask(id: $0, title: name)] } ?? []))
        }
        let place = project.map { "\($0.name) · \($0.destination.label)" } ?? organizer.services.createIn?.label ?? ""
        let (receipt, waiting) = try await run(ops, id: Self.noteID(key) + id, title: span == nil ? "Apuntada en \(place)." : "Apuntado en el calendario.", about: name), lacks = organizer.sync?.lacks(Self.noteID(key) + id)
        return ["apuntado": name, "donde": span == nil ? "lista · " + place : listed ? "calendario y lista · " + place : "calendario", "fecha": day ?? "sin fecha", "horas": span.map { hours($0) },
            "proyecto": project?.name, "tarea": made, "choques": some(clash), "pendiente": waiting, "falta": lacks, "cambio": receipt.id,
            "siguiente": waiting != nil ? Self.onItsWay
                : lacks != nil ? "Apuntado, pero falta algo: dilo con «falta»."
                : clash.isEmpty ? "Hecho. Para quitarlo, deshacer." : "Hecho, pero coincide con algo: dilo y, si Ángel quiere, muévelo con organizar."]
    }

    // MARK: Changing a task

    /// What he says once it is noted: «ponla urgente», «mejor el viernes», «a las cinco». Only what is asked for; all of it in one order.
    private func amend(_ request: AssistantRequest) async throws -> [String: Any?] {
        let what = "Cambiar", today = RoutineDays.key(now, calendar)
        guard let id = request.tarea else { throw AssistantProblem("falta_tarea", "Falta «tarea»: el valor que dan apuntar, ver_dia o buscar, no el título.") }
        let task = try openTask(id, what)
        var ops: [SyncOp] = [], before: [String: Any?] = [:], after: [String: Any?] = [:], clash: [String] = [], title = task.title
        if request.titulo != nil {
            let asked = try name(request.titulo, what)
            if asked != task.title { ops.append(.setTitle(task: id, from: task.title, to: asked)); before["titulo"] = task.title; after["titulo"] = asked; title = asked }
        }
        if let priority = request.prioridad {
            guard (1...4).contains(priority) else { throw AssistantProblem("prioridad_no_valida", "La prioridad va de 1 (urgente) a 4 (ninguna).") }
            if priority != task.priority { ops.append(.setPriority(task: id, title: title, from: task.priority, to: priority)); before["prioridad"] = task.priority; after["prioridad"] = priority }
        }
        let undated = request.fecha.map { ["sin fecha", "ninguna"].contains($0.trimmingCharacters(in: .whitespaces).lowercased()) } ?? false
        if undated, request.hora != nil { throw AssistantProblem("hora_sin_dia", "Con hora hace falta un día: di «fecha», o quita «hora».") }
        // An hour alone is for the day it already has, unless that day went by.
        let day = undated ? nil : try request.fecha.map(dayKey) ?? (request.hora == nil ? task.due?.date : task.due.map { max($0.date, today) } ?? today)
        if request.fecha != nil || request.hora != nil {
            if let day, day < today { throw AssistantProblem("dia_pasado", "El \(day) ya pasó. Di un día de hoy en adelante.") }
            let to = day.map { TaskDue(date: $0, time: task.due?.date == $0 ? task.due?.time : nil) }
            if to != task.due {
                ops.append(.setDue(task: id, from: task.due.map(SyncDue.init), to: to.map(SyncDue.init)))
                before["fecha"] = task.due?.date ?? "sin fecha"; after["fecha"] = day ?? "sin fecha"
            }
        }
        if let hour = request.hora, let day {
            if let held = placed()[id] { throw AssistantProblem("ya_tiene_bloque", "«\(task.title)» ya tiene un bloque, «\(held.title)», a las \(clock(held.start)) del \(RoutineDays.key(held.start, calendar)). No se ha cambiado nada: muévelo con organizar.") }
            let read = try await load(day, writing: true).0, start = try moment(hour, read.range, what)
            guard start >= calendar.dateInterval(of: .minute, for: now)!.start else { throw AssistantProblem("hora_pasada", "Las \(hour) del \(day) ya pasaron; son las \(clock(now)). Di otra hora.") }
            let span = DateInterval(start: start, duration: try length(request.duracion_min, what) ?? 3600)
            clash = read.items.filter { $0.kind != .session && $0.start < span.end && $0.occupiedEnd > span.start }.map { "Coincide con «\($0.title)» (\(clock($0.start))–\(clock($0.end)))." }
            ops.append(.createBlock(id: UUID().uuidString + "-b", title: organizer.automaticBlockName(for: [id]), span: SyncSpan(span), tasks: [SyncBlockTask(id: id, title: title)]))
            after["horas"] = hours(span)
        }
        guard request.titulo != nil || request.prioridad != nil || request.fecha != nil || request.hora != nil else {
            throw AssistantProblem("falta_cambio", "Di qué cambia: titulo, fecha, hora o prioridad.")
        }
        guard !ops.isEmpty else { return ["tarea": id, "titulo": title, "repetido": true, "siguiente": "Ya estaba así: no había nada que cambiar."] }
        let (receipt, waiting) = try await run(ops, title: "«\(title)» cambiada.", about: title, code: "no_guardado")
        return ["tarea": id, "titulo": title, "antes": before.isEmpty ? nil : before, "ahora": after, "choques": some(clash), "pendiente": waiting, "cambio": receipt.id,
                "siguiente": waiting != nil ? Self.onItsWay : clash.isEmpty ? "Hecho. Para volver a como estaba, deshacer." : "Hecho, pero coincide con algo: dilo."]
    }

    // MARK: Completing and working

    private func complete(_ request: AssistantRequest) async throws -> [String: Any?] {
        let ids = (request.tareas ?? []) + (request.tarea.map { [$0] } ?? []), done = request.hecha ?? true
        guard !ids.isEmpty, ids.count <= 30 else { throw AssistantProblem("falta_tarea", "Di qué tareas en «tareas» (de 1 a 30 valores «tarea» de ver_dia o buscar).") }
        let items = try Array(NSOrderedSet(array: ids)).compactMap { $0 as? String }.map { id -> TaskItem in
            guard let item = tasks.item(id: id) else { throw AssistantProblem("tarea_desconocida", "No existe la tarea «\(id)» y no se ha tocado ninguna. Usa el valor «tarea» que dan ver_dia o buscar, no el título.") }
            return item
        }
        // What is still on its way is not seen yet: the opposite of it does change something, and the same again does not.
        let sync = try organizer.orders()
        func going(_ item: TaskItem, _ done: Bool) -> Bool {
            tasks.moving.contains { $0.writes.contains { $0.taskID == item.id && $0.change == (done ? .complete : .uncomplete) && $0.undo == nil } } || !sync.desk.asking(for: .completeTask(id: item.id, done: done)).isEmpty
        }
        // One that repeats is open again once done, so asked for again (an answer that never came) it would skip a date.
        let recent = done && request.otra_igual != true ? items.compactMap { item -> (TaskItem, Date)? in
            // Since it got there, not since it was asked for; and not one whose date he has put back.
            guard !going(item, true), let unit = tasks.wentOn(item.id), let write = unit.writes.last(where: { $0.taskID == item.id && $0.change == .complete }), write.sentFrom.map({ $0.due != item.due }) ?? true,
                  let at = write.appliedAt ?? write.sentAt ?? unit.confirmedAt, at > now.addingTimeInterval(-600) else { return nil }
            return (item, at)
        } : []
        let asked = items.filter { going($0, done) }, pending = items.filter { item in !recent.contains { $0.0.id == item.id } && (going(item, !done) || item.completed != done && !going(item, done)) }
        // Nor can it be opened again.
        let gone = done ? [] : items.filter { item in !pending.contains { $0.id == item.id } && sync.stays(item.id) != nil }.map(\.title)
        let same = items.filter { item in !(pending + asked + recent.map(\.0)).contains { $0.id == item.id } }.map(\.title).filter { !gone.contains($0) }
        let notes = [gone.isEmpty ? nil : gone.map { "«\($0)»" }.joined(separator: ", ") + (gone.count == 1 ? " ya está abierta: se repite, y cada vez que se completa pasa" : " ya están abiertas: se repiten, y cada vez que se completan pasan") + " a su siguiente fecha. La anterior no vuelve; si Ángel la quiere, tiene que ponérsela él en su lista.", recent.isEmpty ? nil : recent.map { "«\($0.0.title)» ya se completó a las \(clock($0.1)) y pasó a su siguiente fecha; no se ha hecho otra vez." }.joined(separator: " ")
            + " Si Ángel quiere completar también esa fecha, repite con otra_igual."].compactMap { $0 }.joined(separator: " ")
        func said(_ next: String) -> String { notes.isEmpty ? next : next + " " + notes }
        guard !pending.isEmpty else {
            if !asked.isEmpty { return ["tareas": asked.map(\.title), "ya_estaban": some(same), "no_vuelve": some(gone), "hecha": done, "repetido": true, "pendiente": Self.stillGoing, "siguiente": said(Self.onItsWay)] }
            guard gone.isEmpty else { throw AssistantProblem("no_vuelve", notes) }
            if !recent.isEmpty { return ["tareas": recent.map(\.0.title), "ya_estaban": some(same), "hecha": done, "repetido": true, "siguiente": notes] }
            return ["tareas": same, "hecha": done, "repetido": true, "siguiente": "Ya estaban así: no había nada que cambiar."]
        }
        // Regretted while its order waits: it leaves that order, and nothing else of it is touched. As an order of its own it would wait behind, and
        // be done first and reopened after: a task that repeats would have gone on to its next day.
        var left: [TaskItem] = [], still: [String] = []
        for item in pending {
            let op = SyncOp.completeTask(id: item.id, done: !done)
            var out = false
            for order in sync.desk.asking(for: op) {
                guard try await sync.desk.drop(op, of: order) else { continue }
                out = true
                if let rest = sync.desk.asked(order) { still += rest.compactMap { if case let .completeTask(id, _) = $0 { tasks.item(id: id)?.title } else { nil } } }
                else if let receipt = receipts.first(where: { $0.order == order }) { receipt.withdraw(); organizer.shell?.dropUndo(receipt.token) }
            }
            if !out { left.append(item) }
        }
        organizer.render()
        still = Array(NSOrderedSet(array: still.filter { title in !pending.contains { $0.title == title } })) as? [String] ?? []
        guard !left.isEmpty else {
            // One that may have left is looked for when the origin answers.
            let late = pending.contains { item in sync.onItsWay(task: item.id) }
            return ["tareas": pending.map(\.title), "ya_estaban": some(same), "hecha": done, "sigue_pedido": some(still), "no_vuelve": some(gone), "pendiente": late ? Self.stillGoing : nil,
                    "siguiente": said(late ? Self.onItsWay : "Hecho: aún no había salido y ya no saldrá.")]
        }
        let word = done ? "hecha" : "reabierta"
        let (receipt, asking) = try await run(left.map { .completeTask(id: $0.id, done: done) },
            title: left.count == 1 ? "«\(left[0].title)» \(word)." : "\(left.count) tareas \(word)s.", about: left.count == 1 ? left[0].title : "\(left.count) tareas", code: "no_guardado")
        // One of them may be going back still, though the rest is there.
        let waiting = asking ?? (pending.contains { item in sync.onItsWay(task: item.id) } ? Self.stillGoing : nil)
        return ["tareas": pending.map(\.title), "ya_estaban": some(same), "de_camino": some(asked.map(\.title)), "hecha": done, "cambio": receipt.id, "sigue_pedido": some(still), "no_vuelve": some(gone),
                "pendiente": waiting, "siguiente": said(waiting != nil ? Self.onItsWay : done && left.contains { $0.repeats != nil } ? "Hecho. Una que se repite pasa a su siguiente fecha y no vuelve al deshacer." : "Hecho. Para volver atrás, deshacer.")]
    }

    private func work(_ request: AssistantRequest) async throws -> [String: Any?] {
        let open = organizer.openSession
        func named(_ title: String) -> String { title.isEmpty ? "Sin título" : title }
        let session = try organizer.orders().work(), block = session?.block ?? ""
        var receipt: Receipt?, extra: String?
        func selectedTasks() throws -> [String] {
            var seen = Set<String>()
            let ids = ((request.tareas ?? []) + (request.tarea.map { [$0] } ?? [])).filter { seen.insert($0).inserted }
            guard ids.count <= 30 else { throw AssistantProblem("demasiadas_tareas", "Elige hasta 30 tareas para el bloque.") }
            for id in ids { _ = try openTask(id, "Bloque de trabajo") }
            return ids
        }
        switch request.accion ?? "" {
        case "empezar":
            if let open {
                throw AssistantProblem("ya_en_marcha", "«\(named(open.objective))» ya está \(open.phase == "paused" ? "en pausa: usa «seguir»" : "en marcha"). Para cambiar, pregunta a Ángel y termina antes ese bloque con «terminar».")
            }
            let minutes = Int(try length(request.duracion_min, "Empezar").map { $0 / 60 } ?? 0)
            let today = try await load(RoutineDays.key(now, calendar)).0
            let ids = try selectedTasks()
            if let id = request.bloque {
                guard ids.isEmpty else { throw AssistantProblem("elige_bloque", "Empieza el bloque por su identificador y usa «añadir» para incluir más tareas.") }
                guard let item = today.item(id), item.kind == .block, let event = today.events[id] else { throw AssistantProblem("bloque_desconocido", "Ese bloque no está en el día de hoy. Usa el valor «bloque» de ver_dia, o prepara un bloque nuevo.") }
                guard !item.finished else { throw AssistantProblem("bloque_terminado", "«\(item.title)» ya está terminado. Abre otro bloque con sus tareas o un título.") }
                guard item.end > now else { throw AssistantProblem("bloque_pasado", "«\(item.title)» acabó a las \(clock(item.end)). Muévelo con organizar o abre un nuevo bloque con sus tareas.") }
                try await order([.startWork(block: event.eventID, at: now)], title: item.title, code: "no_hecho")
            } else {
                let planned = placed()
                let later = ids.compactMap { planned[$0] }.filter { $0.start > now }
                if let first = later.first {
                    extra = "Se conserva la planificación posterior, incluido «\(first.title)» (\(DesktopOrganizer.blockLabel(first.start, now: now, calendar: calendar)))."
                }
                if let first = ids.first, let own = organizer.currentBlock(containing: ids, in: today.items.compactMap { today.events[$0.id] }) {
                    try await order([.startWork(block: own.eventID, at: now)], title: own.title, code: "no_hecho")
                    if organizer.runningBlock?.eventID == own.eventID { organizer.switchFocus(to: first) }
                } else {
                    let title = try name(request.titulo ?? (ids.isEmpty ? nil : organizer.automaticBlockName(for: ids)), "Empezar")
                    // Without a length: an hour, or up to the next thing of the day.
                    let next = today.items.filter { $0.kind != .session && $0.start > now }.map { Int($0.start.timeIntervalSince(now) / 60) }.min() ?? 60
                    let from = calendar.dateInterval(of: .minute, for: now)!.start, length = minutes > 0 ? minutes : next >= 15 ? min(60, next) : 60, id = UUID().uuidString
                    try await order([.createBlock(id: id, title: title, span: SyncSpan(start: from, end: from.addingTimeInterval(TimeInterval(length * 60))), tasks: blockTasks(ids)),
                                     .startWork(block: id, at: now)], title: title, code: "no_hecho")
                }
            }
            guard organizer.openSession != nil else { throw AssistantProblem("no_hecho", "El bloque no ha empezado. Mira el día con ver_dia.") }
        case "añadir":
            guard let event = organizer.runningBlock, event.ownedEditable, !event.allDay,
                  request.bloque == nil || request.bloque == event.eventID,
                  OrganizerPlan.isBlock(event, kind: organizer.runtime.calendar.workKind(event)),
                  let at = CalendarDates.parse(event.start) else {
                throw AssistantProblem("nada_en_marcha", "No encuentro ese bloque de trabajo en marcha.")
            }
            let ids = try selectedTasks()
            guard !ids.isEmpty else { throw AssistantProblem("falta_tarea", "Elige qué tareas añadir al bloque.") }
            let list = organizer.checklist(event), additions = ids.filter { !list.contains($0) }
            if additions.isEmpty { extra = "Las tareas ya están en el bloque."; break }
            let before = SyncBlockText(title: event.title, tasks: blockTasks(list))
            let after = SyncBlockText(title: event.title, tasks: blockTasks(list + additions))
            receipt = try await run([.editBlock(id: event.eventID, at: at, from: before, to: after)],
                                    title: "Añadir tareas a «\(event.title)»", code: "no_hecho").0
        case "pausar":
            guard open?.phase == "running" else { throw AssistantProblem("nada_en_marcha", open == nil ? "No hay ningún bloque en marcha." : "El bloque ya está en pausa.") }
            try await order([.pauseWork(block: block, title: session?.title ?? "", since: nil, at: now)], title: "Pausar", code: "no_hecho")
        case "seguir":
            guard open?.phase == "paused" else { throw AssistantProblem("nada_en_pausa", open == nil ? "No hay ningún bloque en pausa. Usa «empezar»." : "El bloque ya está en marcha.") }
            try await order([.startWork(block: block, at: now)], title: "Seguir", code: "no_hecho")
        case "terminar":
            guard let open else { throw AssistantProblem("nada_en_marcha", "No hay ningún bloque en marcha.") }
            receipt = try await run([.finishWork(block: block, title: open.objective, since: nil, at: now)], title: "Terminar «\(named(open.objective))»", code: "no_hecho").0
            extra = "Terminado. Si alguna de sus tareas está acabada, pregunta a Ángel y usa completar."
        default: throw AssistantProblem("accion_desconocida", "Las acciones son empezar, añadir, pausar, seguir y terminar.")
        }
        organizer.render()
        let active = organizer.openSession, snapshot = organizer.runtime.sessions.snapshot()
        return ["accion": request.accion, "titulo": named((active ?? open)?.objective ?? ""), "estado": active.map { $0.phase == "paused" ? "en_pausa" : "en_marcha" } ?? "terminado",
                "bloque": active.flatMap(organizer.sessionBlock), "trabajado_min": Int((active != nil ? snapshot.elapsedMs : organizer.runtime.sessions.records().first { $0.id == open?.id }?.elapsedMs ?? 0) / 60000),
                "quedan_min": active.flatMap { $0.overtimeFromMs == nil ? Int((snapshot.remainingMs / 60000).rounded(.up)) : nil }, "cambio": receipt?.id, "siguiente": extra]
    }

    /// «Lo de ayer sí lo hice»: past blocks with nothing measured count at their planned hours, as «Lo hice» does. All of them or none.
    private func claim(_ request: AssistantRequest) async throws -> [String: Any?] {
        let ids = Array(NSOrderedSet(array: request.bloques ?? [])).compactMap { $0 as? String }
        guard !ids.isEmpty, ids.count <= 30 else { throw AssistantProblem("falta_bloque", "Di qué bloques en «bloques» (de 1 a 30 valores «bloque» de ver_tiempo o ver_dia).") }
        let records = organizer.runtime.sessions.records().compactMap(PlannedEvents.event)
        var left: [(event: CalendarEvent, span: SyncSpan, title: String)] = [], same: [String] = []
        for id in ids {
            guard let event = organizer.knownEvents.first(where: { $0.eventID == id }), let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > start else {
                throw AssistantProblem("bloque_desconocido", "No conozco el bloque «\(id)» y no se ha contado ninguno. Usa el valor «bloque» de ver_tiempo, no el título.")
            }
            let title = DesktopOrganizer.blockName(event, tasks)
            guard end <= now else { throw AssistantProblem("aun_no_ha_pasado", "«\(title)» aún no ha acabado y no se ha contado ninguno. Si lo está haciendo ahora, usa bloque_en_marcha.") }
            // Only what `ver_tiempo` gives: not a whole day, nor what is his own, nor the one under way.
            let range = DateInterval(start: calendar.startOfDay(for: start), end: end)
            guard let item = unmeasured(range, organizer.read(range)).first(where: { $0.item.id == id })?.item else {
                guard organizer.openSession.flatMap(organizer.sessionBlock) != id, records.contains(where: { $0.planKey == event.planKey || $0.eventID == id }) else {
                    throw AssistantProblem("no_se_cuenta", "«\(title)» no es un bloque de trabajo sin medir y no se ha contado ninguno. Usa solo los de «sin_medir» de ver_tiempo.")
                }
                same.append(title); continue
            }
            left.append((event, SyncSpan(start: item.start, end: item.end), title))
        }
        guard !left.isEmpty else { return ["ya_contados": same, "repetido": true, "siguiente": "Ya tenían su tiempo: no había nada que cambiar."] }
        let one = left.count == 1 ? left[0].title : "\(left.count) bloques"
        let (receipt, waiting) = try await run(left.map { .logWork(block: $0.event.eventID, title: $0.title, span: $0.span) },
            title: left.count == 1 ? "Contado: «\(one)»." : "Contados \(one).", about: one, code: "no_contado")
        // What was written down, not what was planned: another session may have some of those hours.
        let made = left.indices.map { index in organizer.runtime.sessions.records().filter { $0.id.hasPrefix(receipt.order + "/\(index)@") } }
        for (block, records) in zip(left, made) { if let task = OrganizerPlan.taskID(url: block.event.url) { for record in records { organizer.state.sessionTasks[record.id] = task } } }
        organizer.saveState(); organizer.scheduleLog()
        return ["contados": zip(left, made).map { ["titulo": $0.title, "dia": RoutineDays.key($0.span.start, calendar), "minutos": Int(($1.reduce(0) { $0 + $1.elapsedMs } / 60000).rounded())] as [String: Any?] },
                "ya_contados": some(same), "cambio": receipt.id, "pendiente": waiting, "siguiente": "Contados a sus horas previstas, sin las que ya tenía otra sesión. Para volver atrás, deshacer."]
    }

    /// Several threads write at once, and Ángel too: only what that thread did, by the «cambio» it was given, and never «the last one».
    private func undo(_ request: AssistantRequest) async throws -> [String: Any?] {
        guard let id = request.cambio else { throw AssistantProblem("falta_cambio", "No se ha deshecho nada: di qué quitar con «cambio», el valor que te dio la herramienta al hacerlo.") }
        guard let receipt = receipts.first(where: { $0.id == id }) else {
            throw AssistantProblem("cambio_desconocido", "No se ha deshecho nada: ese «cambio» no existe o Deep Work ya lo ha olvidado (al cerrarse, o tras 20 cambios). Dile a Ángel que lo quite en la app.")
        }
        let gone = receipt.undone ? [] : wentOn(receipt.ops, by: receipt.order).map(\.title)
        let counted = receipt.ops.contains { if case .logWork = $0 { true } else { false } }
        if let problem = await receipt.undo() { throw problem }
        organizer.shell?.dropUndo(receipt.token)
        organizer.render()
        return ["deshecho": receipt.about, "no_vuelve": some(gone), "pendiente": receipt.waiting,
                "siguiente": !gone.isEmpty ? (receipt.waiting != nil ? "Lo demás aún no ha vuelto en su sitio; Deep Work sigue con ello. " : "Lo demás se ha deshecho. ") + Self.noWayBack(gone) : receipt.waiting != nil ? Self.onItsWay : counted ? "Ese tiempo ya no cuenta: di de qué era, con su nombre. El bloque se verá otra vez cuando el calendario conteste." : "Todo ha vuelto a como estaba. Di qué has quitado, con su nombre. Para seguir organizando, llama antes a ver_dia."]
    }

    /// Those of `ops` that repeat and that this very order did: they went to their next date, and opening them again is not possible. Done before by
    /// another, they say nothing of this one, which may not have left yet.
    private func wentOn(_ ops: [SyncOp], by order: String) -> [TaskItem] {
        ops.enumerated().compactMap { index, op in
            guard case let .completeTask(id, true) = op, organizer.sync?.stays(id) != nil, tasks.units.contains(where: { $0.id == order + "/\(index)" && $0.movedOn(id) }) else { return nil }
            return tasks.item(id: id)
        }
    }
    private static func noWayBack(_ titles: [String]) -> String {
        titles.map { "«\($0)»" }.joined(separator: ", ") + (titles.count == 1 ? " se repite y ya ha pasado a su siguiente fecha" : " se repiten y ya han pasado a su siguiente fecha") + ". Dilo así: si Ángel quiere la anterior, tiene que ponérsela él en su lista."
    }

    // MARK: One change, one undo

    private func keep(_ receipt: Receipt) {
        receipts.append(receipt)
        if receipts.count > 20 { receipts.removeFirst(receipts.count - 20) }
    }
    /// The notice stays two minutes (a gesture's lasts 8 s): Ángel is talking to the AI, not looking at the app.
    private func finish(_ title: String, _ about: String, _ order: String, _ ops: [SyncOp], _ undo: @escaping () async throws -> String?) -> Receipt {
        let receipt = Receipt(title, about, order, ops, undo), token = receipt.token, organizer = organizer
        keep(receipt)
        let action = { [weak self] in _ = self?.takeBack(receipt, title) }
        organizer.liveUndo = (token, action, now.addingTimeInterval(120))
        organizer.shell?.offer(title, button: "Deshacer", seconds: 120, id: token, action: action)
        return receipt
    }
    /// The app's own «Deshacer» of what a thread did. Refused with nothing touched, it stays on ⌘Z: he can put it right himself.
    private func takeBack(_ receipt: Receipt, _ title: String) {
        let organizer = organizer
        if organizer.liveUndo?.token == receipt.token { organizer.liveUndo = nil }
        // A thread did it, and he is the one who takes it back here.
        if let running = organizer.runningBlock?.eventID, receipt.ops.contains(where: { if case .changeBlock(running, _, _) = $0 { true } else { false } }) { organizer.stillHere() }
        Task { @MainActor [weak organizer] in
            if let problem = await receipt.undo(), let shell = organizer?.shell {
                let said = problem.reason.map { "No se ha deshecho. " + $0.replacingOccurrences(of: " en el Mac", with: " tú") + "." } ?? problem.message
                if problem.code == "no_deshecho" {
                    shell.offer(said, button: "Deshacer", id: receipt.token) { [weak self] in self?.takeBack(receipt, title) }
                    shell.fillUndo(receipt.token, title)
                } else { shell.forgetUndo(); shell.notify(said) }
            }
            organizer?.render()
        }
    }

    /// The one executor, the iPhone's too, with its answer in words for the AI. nil: it is done; a text: it is on its way.
    @discardableResult
    private func order(_ ops: [SyncOp], id: String = UUID().uuidString, reading: [SyncReading] = [], undoes: String? = nil, title: String, code: String) async throws -> String? {
        let sync = try organizer.orders(); sync.patience = patience
        let answer = try await sync.desk.submit(ops, id: id, reading: reading, undoes: undoes, title: title)
        switch answer.outcome {
        case .done: return sync.going(id) ? "Guardado en el Mac; falta que llegue a su sitio. Deep Work sigue con ello." : nil
        case nil: return "Guardado en el Mac, pendiente: \(answer.waiting ?? "aún no se ha podido hacer"). Deep Work sigue con ello."
        case let .conflict(reason): throw AssistantProblem("dia_cambiado", "\(reason), así que no se ha tocado nada. Llama a ver_dia y rehazlo con lo nuevo.", reason: reason)
        case let .refused(reason):
            throw reason.contains("Una parte") ? AssistantProblem("plan_a_medias", reason + ". Dile a Ángel que lo revise y llama a ver_dia.", reason: reason)
                : AssistantProblem(code, "No se ha cambiado nada: \(reason). Llama a ver_dia antes de volver a intentarlo.", reason: reason)
        }
    }
    /// `about`: what it is, for a notice that comes later; `title` is what the app says now.
    private func run(_ ops: [SyncOp], id: String = UUID().uuidString, reading: [SyncReading] = [], title: String, about: String? = nil, code: String = "plan_no_aplicado") async throws -> (Receipt, String?) {
        let waiting = try await order(ops, id: id, reading: reading, title: about ?? title, code: code)
        organizer.render()
        let receipt = finish(title, about ?? title, id, ops) { [weak self] in
            if let self, case let gone = wentOn(ops, by: id), !gone.isEmpty {
                guard gone.count < ops.count else { throw AssistantProblem("no_vuelve", "No se ha deshecho: " + Self.noWayBack(gone.map(\.title))) }
                // The executor takes back all or nothing: the others go back by themselves, and those still waiting just leave the order.
                var rest: [SyncOp] = []
                for op in ops where !gone.contains(where: { op == .completeTask(id: $0.id, done: true) }) {
                    if try await organizer.orders().desk.drop(op, of: id) { continue }
                    rest.append(op)
                }
                var waiting: String?
                if !rest.isEmpty, let back = SyncOrder(device: "", number: 0, at: now, ops: rest).undoing(at: now) {
                    waiting = try await order(back, id: id + "-u" + UUID().uuidString.prefix(8), title: about ?? title, code: "no_deshecho")
                }
                // One that left and whose answer was lost is still being taken back.
                let sync = try organizer.orders()
                return waiting ?? (ops.contains { op in if case let .completeTask(id, _) = op { sync.onItsWay(task: id) } else { false } } ? Self.stillGoing : nil)
            }
            guard let self, let back = SyncOrder(device: "", number: 0, at: now, ops: ops).undoing(at: now) else { return nil }
            do { return try await order(back, id: id + "-u" + UUID().uuidString.prefix(8), undoes: id, title: about ?? title, code: "no_deshecho") }
            catch let problem as AssistantProblem where problem.code == "dia_cambiado" {
                throw AssistantProblem(problem.message.contains("está en marcha") ? "en_marcha" : "cambio_despues", "No se ha deshecho nada: " + problem.message, reason: problem.reason)
            }
        }
        return (receipt, waiting)
    }
    /// An order given as done, or left waiting, was refused in the end: the executor already took all of it back, and Ángel is told. Also when
    /// the app was closed in between and nothing here remembers it.
    func refusedLate(_ order: String, _ reason: String) {
        if let receipt = receipts.first(where: { $0.order == order }) {
            guard !receipt.undone else { organizer.sync?.desk.heard(order); return }
            receipt.withdraw(); organizer.shell?.dropUndo(receipt.token)
            if organizer.liveUndo?.token == receipt.token { organizer.liveUndo = nil }
        }
        guard let title = organizer.sync?.desk.title(order) else { return }
        // Kept until he has read it (`tellRefusals`): with another one being read, it waits its turn.
        if !organizer.tellingRefusal { organizer.shell?.notify(DesktopOrganizer.words(order: order, title: title, reason: reason)) }
        organizer.render()
    }
}

// MARK: Channel

extension LocalHistoryMailbox {
    /// `assistant_*` answer once their writes end, off the scan that found them (as `focus_sync`).
    func handleAssistantRequest(_ request: Request) async -> Response {
        guard request.token == token else { return Response(ok: false, error: "unauthorized", record: nil) }
        guard let organizer = focusOrganizer as? DesktopOrganizer else { return Response(ok: false, error: "no_organizer", record: nil) }
        do { return Response(ok: true, error: nil, record: nil, assistant: try await organizer.assistant.answer(request.operation, request.assistant ?? AssistantRequest())) }
        catch let problem as AssistantProblem { return Response(ok: false, error: problem.code, record: nil, assistant: .string(problem.message)) }
        catch {
            onDiagnostic(request.operation, (error as NSError).code)
            return Response(ok: false, error: "failed", record: nil)
        }
    }
}
