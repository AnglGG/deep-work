import AppKit

/// A Google calendar as the panel names it («Google · Trabajo») with its own colour.
public struct ProposalCalendar: Equatable {
    public var name: String
    public var color: NSColor
    public init(name: String, color: NSColor) { self.name = name; self.color = color }
}

/// What the composition knows beyond the AI context: where each block lives and where new blocks go.
public struct ProposalPlaces {
    /// Calendar of each block in the context, by block id.
    public var blockCalendars: [String: ProposalCalendar]
    /// Calendar that receives created blocks (also the blocks of a split).
    public var newBlocks: ProposalCalendar
    public var now: Date
    public var timeZone: TimeZone
    /// Blocks a change of day may remove (a task's own blocks on any day; their calendars go in `blockCalendars`).
    /// Not sent to the AI: «Organizar mañana» only sends tomorrow's blocks. `nil` uses the context's blocks.
    public var blocks: [AssistantBlock]?
    public init(blockCalendars: [String: ProposalCalendar] = [:], newBlocks: ProposalCalendar, now: Date,
                timeZone: TimeZone = .current, blocks: [AssistantBlock]? = nil) {
        self.blockCalendars = blockCalendars; self.newBlocks = newBlocks; self.now = now; self.timeZone = timeZone
        self.blocks = blocks
    }
}

/// Result of one saved proposal, as Sync reports it.
public enum ProposalItemResult: Equatable {
    case applied
    /// Per-item error; the others keep going.
    case failed(String)
    /// Not sent because its requirement (id) failed or is still pending.
    case waiting(on: String)
    /// Applied, but undo is no longer possible because the origin changed afterwards («Todoist»).
    case cannotUndo(origin: String)
}

public enum ProposalSaving: Equatable {
    case editing
    case saving
    /// Results of what was sent: by item id for «Guardar», by task id for «Pasar a mañana».
    case saved([String: ProposalItemResult])
}

/// One line «● Todoist · Personal — día → mañana»: what a proposal writes in one origin or calendar, or that it
/// does not change it.
struct ProposalTarget: Equatable {
    let place: String
    let color: NSColor
    let change: String?
    var text: String { change ?? "no cambia" }
    var spoken: String { place + ": " + text }
}

/// A pending task of today in the Cierre, with why it is listed.
struct PendingTask: Equatable {
    let id: String, title: String, source: String, project: String
    let note: String
    let checked: Bool
}

/// Turns the validated proposal into the exact Spanish the list shows. Pure: no writes, no I/O.
struct ProposalWording {
    let context: AssistantContext
    let places: ProposalPlaces
    let calendar: Calendar
    let iso = ISO8601DateFormatter()

    init(context: AssistantContext, places: ProposalPlaces) {
        self.context = context; self.places = places
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = places.timeZone
        self.calendar = calendar
    }

    struct Task { let title: String, source: String, project: String }
    func task(_ id: String?) -> Task? {
        guard let id else { return nil }
        if let value = context.tasks?.first(where: { $0.id == id }) {
            return Task(title: value.title, source: value.source, project: value.project)
        }
        return context.inbox?.first(where: { $0.id == id }).map { Task(title: $0.title, source: $0.source, project: $0.project) }
    }
    func block(_ id: String?) -> AssistantContext.Block? { context.blocks?.first { $0.id == id } }

    // MARK: Dates

    func day(_ date: Date) -> String {
        let today = calendar.startOfDay(for: places.now), target = calendar.startOfDay(for: date)
        switch calendar.dateComponents([.day], from: today, to: target).day {
        case 0: return "hoy"
        case 1: return "mañana"
        default:
            let format = DateFormatter(); format.locale = Locale(identifier: "es_ES"); format.timeZone = places.timeZone
            format.dateFormat = "EEE d MMM"
            return format.string(from: date).replacingOccurrences(of: ".", with: "")
        }
    }
    func day(text: String) -> String {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return text }
        return day(date)
    }
    func time(_ date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
    func span(_ start: Date, _ end: Date) -> String { time(start) + "–" + time(end) }
    func dated(_ start: Date, _ end: Date) -> String { day(start) + " " + span(start, end) }
    func interval(_ block: AssistantContext.Block) -> (Date, Date)? {
        guard let start = iso.date(from: block.start), let end = iso.date(from: block.end) else { return nil }
        return (start, end)
    }
    func sameDay(_ a: Date, _ b: Date) -> Bool { calendar.isDate(a, inSameDayAs: b) }
    func minutes(_ parts: [ProposalItem.Part]) -> String {
        let values = parts.map { "\($0.minutes) min" }
        return values.count < 2 ? values.joined() : values.dropLast().joined(separator: ", ") + " y " + values.last!
    }
    func plural(_ count: Int, _ one: String, _ many: String) -> String { "\(count) " + (count == 1 ? one : many) }

    // MARK: Targets

    func origin(_ task: Task, _ change: String?) -> ProposalTarget {
        ProposalTarget(place: task.source + " · " + task.project, color: AssistantStyle.origin(task.source), change: change)
    }
    func google(_ calendar: ProposalCalendar?, _ change: String?) -> ProposalTarget {
        ProposalTarget(place: calendar.map { "Google · " + $0.name } ?? "Google Calendar",
                       color: calendar?.color ?? AssistantStyle.google, change: change)
    }

    /// Origin line first, then the calendar line; each says what is written there or «no cambia».
    func targets(_ item: ProposalItem) -> [ProposalTarget] {
        let block = block(item.blockID)
        let task = task(block?.taskID ?? item.taskID)
        let blockCalendar = item.blockID.flatMap { places.blockCalendars[$0] }
        var result: [ProposalTarget] = []
        func add(origin change: String?) { if let task { result.append(origin(task, change)) } }
        switch item.kind {
        case .moveBlock:
            let old = block.flatMap(interval)
            if let start = item.start, let end = item.end {
                let newDay = old.map { !sameDay($0.0, start) } ?? true
                add(origin: newDay && old != nil ? "día → " + day(start) : nil)
                let from = old.map { " de " + (newDay ? dated($0.0, $0.1) : span($0.0, $0.1)) } ?? ""
                let title = block.map { " «" + $0.title + "»" } ?? ""
                result.append(google(blockCalendar, "mueve el bloque" + title + from + " a "
                    + (newDay ? dated(start, end) : span(start, end))))
            }
        case .createBlock:
            add(origin: nil)
            if let start = item.start, let end = item.end {
                let title = item.taskID == nil ? item.title.map { " «" + $0 + "» sin tarea" } ?? "" : ""
                result.append(google(places.newBlocks, "crea un bloque" + title + " " + dated(start, end)))
            }
        case .createTask:
            let when = item.due.map { ", día " + day(text: $0) } ?? ""
            let estimate = item.minutes.map { ", \($0) min" } ?? ""
            result.append(ProposalTarget(place: item.destination, color: AssistantStyle.origin(item.destination),
                change: "crea la tarea «" + (item.title ?? "") + "»" + when + estimate))
            result.append(google(nil, nil))
        case .deleteOwnBlock:
            add(origin: nil)
            let when = block.flatMap(interval).map { " de " + dated($0.0, $0.1) } ?? ""
            result.append(google(blockCalendar, "quita el bloque" + (block.map { " «" + $0.title + "»" } ?? "") + when
                + " (creado por Deep Work)"))
        case .setDue:
            let due = item.due ?? ""
            add(origin: "día → " + day(text: due))
            // A list that changes a task's day also removes its own unstarted blocks of the old day.
            let stale = ownBlocks(of: item.taskID).filter { $0.start > places.now && dayString($0.start) != due }
            if stale.isEmpty { result.append(google(nil, nil)) }
            for (_, blocks) in Dictionary(grouping: stale, by: { places.blockCalendars[$0.id]?.name ?? "" })
                .sorted(by: { $0.key < $1.key }) {
                let spans = blocks.map { dated($0.start, $0.end) }.joined(separator: ", ")
                let what = blocks.count == 1 ? "quita el bloque sin empezar de " : "quita \(blocks.count) bloques sin empezar: "
                result.append(google(places.blockCalendars[blocks[0].id], what + spans))
            }
        case .setLabel:
            let notion = task?.source.hasPrefix("Notion") ?? false
            switch item.label {
            case .someday: add(origin: notion ? "estado Algún día" : "pasa a Algún día (etiqueta algun-dia)")
            case .waiting: add(origin: notion ? "estado Esperando" : "pasa a Esperando (etiqueta esperando)")
            case nil: add(origin: nil)
            }
            result.append(google(nil, nil))
        case .split:
            let titles = item.into.map { "«" + $0.title + "»" }
            let list = titles.count < 2 ? titles.joined() : titles.dropLast().joined(separator: ", ") + " y " + titles.last!
            add(origin: "crea " + plural(item.into.count, "subtarea", "subtareas") + ": " + list)
            result.append(google(places.newBlocks, "crea " + plural(item.into.count, "bloque", "bloques")
                + " (" + minutes(item.into) + ")"))
        case .complete:
            add(origin: "marca la tarea como hecha")
            result.append(google(nil, nil))
        }
        return result
    }

    /// A task's blocks created by Deep Work: from `places.blocks` when given, else from the context.
    func ownBlocks(of taskID: String?) -> [(id: String, start: Date, end: Date)] {
        if let blocks = places.blocks {
            return blocks.filter { $0.taskID == taskID && $0.own }.map { ($0.id, $0.start, $0.end) }
        }
        return (context.blocks ?? []).filter { $0.taskID == taskID && $0.own }.compactMap { value in
            interval(value).map { (value.id, $0.0, $0.1) }
        }
    }

    func dayString(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    // MARK: Cierre

    /// Everything pending today (also without a time, overdue and due today). Ticked only what the AI proposes to
    /// move to tomorrow, never what is overdue or due today.
    func pending(_ proposal: Proposal?) -> [PendingTask] {
        let today = dayString(places.now)
        let tomorrow = dayString(calendar.date(byAdding: .day, value: 1, to: places.now) ?? places.now)
        let moved = Set((proposal?.items ?? []).filter { $0.kind == .setDue && $0.due == tomorrow }.compactMap(\.taskID))
        return (context.tasks ?? []).map { value in
            let dueToday = value.due == today
            let blocks = (context.blocks ?? []).filter { $0.taskID == value.id }.compactMap(interval)
            let note = value.overdue ? "atrasada" : dueToday ? "vence hoy"
                : blocks.first.map { span($0.0, $0.1) } ?? "sin hora"
            return PendingTask(id: value.id, title: value.title, source: value.source, project: value.project,
                               note: note, checked: moved.contains(value.id) && !value.overdue && !dueToday)
        }
    }

    /// The proposal items the Cierre folds into its pending list (moving a listed task to tomorrow).
    func folded(_ proposal: Proposal) -> Set<String> {
        guard context.flow == .closeDay else { return [] }
        let tomorrow = dayString(calendar.date(byAdding: .day, value: 1, to: places.now) ?? places.now)
        let listed = Set((context.tasks ?? []).map(\.id))
        return Set(proposal.items.filter { $0.kind == .setDue && $0.due == tomorrow && listed.contains($0.taskID ?? "") }
            .map(\.id))
    }
}

/// The Cierre reply split into its two-sentence summary and the open question (the last «¿…?»).
func closingParts(_ text: String) -> (summary: String, question: String?) {
    guard let end = text.lastIndex(of: "?") else { return (text, nil) }
    let start = text[..<end].lastIndex(of: "¿") ?? text[..<end].lastIndex(where: { ".!\n".contains($0) })
        .map { text.index(after: $0) } ?? text.startIndex
    let question = String(text[start...end]).trimmingCharacters(in: .whitespacesAndNewlines)
    let summary = (String(text[..<start]) + String(text[text.index(after: end)...]))
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return (summary, question)
}

extension AssistantFlow {
    /// Name of the flow entry and of the opening message it sends.
    public var title: String {
        switch self {
        case .organizeTomorrow: return "Organizar mañana"
        case .closeDay: return "Cerrar el día"
        case .inbox: return "Ordenar bandeja"
        case .replan: return "Replanificar"
        case .question: return "Preguntar"
        case .review: return "Repaso"
        }
    }
    /// Flows offered as entries in the panel (the Repaso lives in the Semana panel).
    public static let entries: [AssistantFlow] = [.organizeTomorrow, .closeDay, .inbox, .replan, .question]

    /// The row of «Qué recibe la IA» in docs/ORGANIZER-VERIFICATION.md.
    var sends: String {
        switch self {
        case .organizeTomorrow, .replan:
            return "Tareas (también las atrasadas), bloques, eventos y rutinas del día; profundo real por franja "
                + "horaria de las últimas 3 semanas (totales, sin apps)"
        case .closeDay:
            return "Tareas pendientes de hoy y atrasadas; bloques y lo real de hoy; intervalos de uso de apps del Mac "
                + "y del iPhone de hoy (app, inicio, fin)"
        case .inbox: return "Tareas de la bandeja (título, proyecto, origen, veces aplazada) y huecos libres de la semana"
        case .review: return "Totales de la semana o el mes y de las 3 anteriores; minutos de iPhone por franja horaria"
        case .question: return "Lo anterior, solo del periodo preguntado"
        }
    }
}

enum AssistantDisclosure {
    static let always = "Siempre: lo escrito en el chat. Nunca: títulos de ventana, webs, notas de tareas, credenciales, archivos."

    /// Counts of what this context carries, in words.
    static func summary(_ context: AssistantContext, messages: Int) -> String {
        func part(_ count: Int?, _ one: String, _ many: String) -> String? {
            guard let count, count > 0 else { return nil }
            return "\(count) " + (count == 1 ? one : many)
        }
        let parts = [
            part(context.tasks?.count, "tarea", "tareas"),
            part(context.inbox?.count, "tarea de la bandeja", "tareas de la bandeja"),
            part(context.blocks?.count, "bloque", "bloques"),
            part(context.events?.count, "evento", "eventos"),
            part(context.routines?.count, "rutina", "rutinas"),
            part(context.deepRealByHour?.count, "franja de profundo real", "franjas de profundo real"),
            part(context.appIntervals?.count, "intervalo de uso de apps", "intervalos de uso de apps"),
            part(context.freeSlots?.count, "hueco libre", "huecos libres"),
            part(context.periods?.count, "periodo", "periodos"),
            part(messages, "mensaje del chat", "mensajes del chat"),
        ].compactMap { $0 }
        return "Ahora se envía: " + (parts.isEmpty ? "nada más que el chat" : parts.joined(separator: ", ")) + "."
    }
}
