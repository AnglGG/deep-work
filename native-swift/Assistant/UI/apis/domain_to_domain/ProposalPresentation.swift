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
    /// «vence hoy», «atrasada · del jueves»: what keeps it from moving lightly.
    var badge: String? = nil
    /// What ticking it does: «→ mañana · quedan 25 min», «→ mañana, sin hora».
    var change: String = "→ mañana"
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
        if let value = context.inbox?.first(where: { $0.id == id }) {
            return Task(title: value.title, source: value.source, project: value.project)
        }
        return context.done?.first(where: { $0.id == id }).map { Task(title: $0.title, source: $0.source, project: $0.project) }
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
        let task = task(item.kind == .noteDone ? item.taskID : block?.taskID ?? item.taskID)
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
        case .createEvent:
            if let start = item.start, let end = item.end {
                result.append(google(places.newBlocks, "crea el evento «" + (item.title ?? "") + "» " + dated(start, end)))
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
        case .rename:
            add(origin: "título → «" + (item.title ?? "") + "»")
            result.append(google(nil, nil))
        case .setEstimate:
            add(origin: "estimación → " + Self.duration(item.minutes ?? 0))
            result.append(google(nil, nil))
        case .reopen:
            add(origin: "vuelve a pendiente")
            result.append(google(nil, nil))
        case .deleteTask:
            add(origin: task?.source.hasPrefix("Notion") == true ? "va a la papelera" : "se borra")
            result.append(google(nil, nil))
        case .noteDone:
            add(origin: nil)
            result.append(google(blockCalendar, "apunta «" + (task?.title ?? "") + "» en Tareas hechas" + blockName(block)))
        case .noteWork:
            result.append(google(blockCalendar, "apunta «" + (item.title ?? "") + "» en Trabajo hecho" + blockName(block)))
        }
        return result
    }

    /// « del bloque «Budky» (10:00–12:30)».
    func blockName(_ block: AssistantContext.Block?) -> String {
        guard let block else { return "" }
        return " del bloque «" + block.title + "»" + (interval(block).map { " (" + span($0.0, $0.1) + ")" } ?? "")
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
            let own = (context.blocks ?? []).filter { $0.taskID == value.id }
            let blocks = own.compactMap(interval)
            let note = value.overdue ? "atrasada" : dueToday ? "vence hoy"
                : blocks.first.map { span($0.0, $0.1) } ?? "sin hora"
            let badge = value.overdue ? "atrasada" + ((value.day ?? value.due).map { " · " + overdue($0) } ?? "") : dueToday ? "vence hoy" : nil
            var change = "→ mañana"
            if dueToday { change += ": pasaría la fecha límite" }
            else if value.overdue {}
            else if blocks.isEmpty { change += ", sin hora" }
            else if let estimate = value.estimateMinutes {
                change += " · quedan " + Self.duration(max(0, estimate - own.compactMap(\.realMinutes).reduce(0, +)))
            } else { change += " · " + span(blocks[0].0, blocks[0].1) }
            return PendingTask(id: value.id, title: value.title, source: value.source, project: value.project,
                               note: note, checked: moved.contains(value.id) && !value.overdue && !dueToday,
                               badge: badge, change: change)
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

extension ProposalWording {
    /// «25 min», «1 h», «1 h 05».
    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : minutes % 60 == 0 ? "\(minutes / 60) h" : String(format: "%d h %02d", minutes / 60, minutes % 60)
    }
    /// «de ayer», «del jueves» (this week), «del 4 nov».
    func overdue(_ day: String) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return "" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: places.now)).day ?? 0
        if days == 1 { return "de ayer" }
        let names = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"]
        if days < 7 { return "del " + names[calendar.component(.weekday, from: date) - 1] }
        let months = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sept", "oct", "nov", "dic"]
        return "del \(parts[2]) " + months[parts[1] - 1]
    }

    /// The row's right column: a type mark and the new time or state — «＋ 15:00–16:00», «→ 10:00 → 11:30»,
    /// «✕ borrar tarea». Another day adds it («＋ mañana 9:00–10:00»).
    func brief(_ item: ProposalItem) -> String {
        func when(_ start: Date, _ end: Date) -> String { sameDay(start, places.now) ? span(start, end) : dated(start, end) }
        switch item.kind {
        case .createBlock:
            guard let start = item.start, let end = item.end else { return "＋ bloque" }
            return "＋ " + when(start, end)
        case .moveBlock:
            guard let start = item.start, let end = item.end else { return "→ mover" }
            if let old = block(item.blockID).flatMap(interval), sameDay(old.0, start) {
                // Same length: the start says it all; otherwise both spans, so a longer or shorter block shows.
                return old.1.timeIntervalSince(old.0) == end.timeIntervalSince(start) ? "→ " + time(old.0) + " → " + time(start)
                    : "→ " + span(old.0, old.1) + " → " + span(start, end)
            }
            return "→ " + when(start, end)
        case .deleteOwnBlock:
            return "✕ quitar " + (block(item.blockID).flatMap(interval).map { span($0.0, $0.1) } ?? "bloque")
        case .setDue: return "→ " + day(text: item.due ?? "")
        case .setLabel: return item.label == .waiting ? "→ Esperando" : "→ Algún día"
        case .split: return "÷ \(item.into.count) partes"
        case .complete: return "✓ hecha"
        case .createTask: return "＋ tarea nueva"
        case .createEvent:
            guard let start = item.start, let end = item.end else { return "＋ evento" }
            return "＋ evento " + when(start, end)
        case .rename: return "✎ → «" + (item.title ?? "") + "»"
        case .setEstimate: return "≈ " + Self.duration(item.minutes ?? 0)
        case .reopen: return "↺ reabrir"
        case .deleteTask: return "✕ borrar tarea"
        case .noteDone, .noteWork:
            return "✎ en " + (block(item.blockID).flatMap(interval).map { span($0.0, $0.1) } ?? "el bloque")
        }
    }

    /// What a row is about: its task, or the new task / block title.
    func title(_ item: ProposalItem) -> String {
        let block = block(item.blockID)
        if item.kind == .noteWork { return item.title ?? item.summary }
        if let task = task(item.kind == .noteDone ? item.taskID : block?.taskID ?? item.taskID) { return task.title }
        return item.title ?? block?.title ?? item.summary
    }

    /// The line under a row: the change it requires, else in the Bandeja how often its task was postponed.
    func badge(_ item: ProposalItem, in proposal: Proposal) -> String? {
        if let needs = needs(item, in: proposal) { return needs }
        guard let count = context.inbox?.first(where: { $0.id == item.taskID })?.postponedCount, count > 1 else { return nil }
        return "aplazada \(count) veces"
    }

    /// «necesita mover «Diseño del organizador»»: the change this one requires.
    func needs(_ item: ProposalItem, in proposal: Proposal) -> String? {
        guard let id = item.dependsOn.first, let other = proposal.items.first(where: { $0.id == id }) else { return nil }
        let name = "«" + title(other) + "»"
        switch other.kind {
        case .moveBlock: return "necesita mover " + name
        case .createBlock: return "necesita el bloque de " + name
        case .deleteOwnBlock: return "necesita quitar el bloque de " + name
        case .setDue: return "necesita pasar " + name + " a " + day(text: other.due ?? "")
        case .setLabel: return "necesita pasar " + name + " a " + (other.label == .waiting ? "Esperando" : "Algún día")
        case .split: return "necesita dividir " + name
        case .complete: return "necesita marcar " + name + " como hecha"
        case .createTask, .createEvent: return "necesita crear " + name
        case .rename: return "necesita renombrar " + name
        case .setEstimate: return "necesita estimar " + name
        case .reopen: return "necesita reabrir " + name
        case .deleteTask: return "necesita borrar " + name
        case .noteDone, .noteWork: return "necesita apuntar " + name
        }
    }

    /// One sentence per place: what is written in each Google calendar and origin, what does not change, and that
    /// it can be undone. Built from the same facts as `targets`, for the changes that would be sent.
    func destination(_ items: [ProposalItem]) -> String {
        struct Calendar { var created = 0, linked = 0, moved = 0, removed: [String] = [], events: [String] = [], noted = 0 }
        var calendars: [String: Calendar] = [:], origins: [String: [String]] = [:], involved: [String] = []
        func involve(_ source: String) { if !involved.contains(source) { involved.append(source) } }
        func name(_ value: ProposalCalendar?) -> String { value.map { "Google «" + $0.name + "»" } ?? "Google Calendar" }
        var onlyDates = true
        for item in items {
            let block = block(item.blockID)
            let task = task(item.kind == .noteDone ? item.taskID : block?.taskID ?? item.taskID)
            if let task, item.kind != .noteDone { involve(task.source) }
            switch item.kind {
            case .createBlock:
                calendars[name(places.newBlocks), default: Calendar()].created += 1
                if item.taskID != nil { calendars[name(places.newBlocks), default: Calendar()].linked += 1 }
                onlyDates = false
            case .split:
                calendars[name(places.newBlocks), default: Calendar()].created += item.into.count
                if let task { origins[task.source, default: []].append(plural(item.into.count, "subtarea nueva", "subtareas nuevas") + " en «" + task.title + "»") }
                onlyDates = false
            case .moveBlock:
                calendars[name(item.blockID.flatMap { places.blockCalendars[$0] }), default: Calendar()].moved += 1; onlyDates = false
            case .deleteOwnBlock:
                calendars[name(item.blockID.flatMap { places.blockCalendars[$0] }), default: Calendar()].removed.append(block?.title ?? ""); onlyDates = false
            case .setDue:
                if let task { origins[task.source, default: []].append("«" + task.title + "» pasa a " + day(text: item.due ?? "")) }
                for stale in ownBlocks(of: item.taskID).filter({ $0.start > places.now && dayString($0.start) != item.due }) {
                    calendars[name(places.blockCalendars[stale.id]), default: Calendar()].removed.append(task?.title ?? "")
                    onlyDates = false
                }
            case .setLabel:
                if let task {
                    origins[task.source, default: []].append("«" + task.title + "» pasa a " + (item.label == .waiting ? "Esperando" : "Algún día"))
                }
                onlyDates = false
            case .complete:
                if let task { origins[task.source, default: []].append("«" + task.title + "» queda hecha") }
                onlyDates = false
            case .rename:
                if let task { origins[task.source, default: []].append("«" + task.title + "» pasa a llamarse «" + (item.title ?? "") + "»") }
                onlyDates = false
            case .setEstimate:
                if let task { origins[task.source, default: []].append("«" + task.title + "» se estima en " + Self.duration(item.minutes ?? 0)) }
                onlyDates = false
            case .reopen:
                if let task { origins[task.source, default: []].append("«" + task.title + "» vuelve a pendiente") }
                onlyDates = false
            case .deleteTask:
                if let task {
                    origins[task.source, default: []].append(task.source.hasPrefix("Notion") ? "«" + task.title + "» va a la papelera"
                        : "«" + task.title + "» se borra; «Deshacer» la vuelve a crear sin comentarios")
                }
                onlyDates = false
            case .createEvent:
                calendars[name(places.newBlocks), default: Calendar()].events.append(item.title ?? ""); onlyDates = false
            case .createTask:
                involve(item.destination)
                origins[item.destination, default: []].append("se crea «" + (item.title ?? "") + "»"); onlyDates = false
            case .noteDone, .noteWork:
                calendars[name(item.blockID.flatMap { places.blockCalendars[$0] }), default: Calendar()].noted += 1; onlyDates = false
            }
        }
        func list(_ values: [String]) -> String {
            values.count < 2 ? values.joined() : values.dropLast().joined(separator: ", ") + " y " + values.last!
        }
        var sentences: [String] = []
        if onlyDates && !origins.isEmpty {
            sentences.append("Se cambia la fecha en " + list(involved.filter { origins[$0] != nil }) + ".")
        } else {
            for key in calendars.keys.sorted() {
                let value = calendars[key]!
                var parts: [String] = []
                if value.created > 0 {
                    parts.append(plural(value.created, "bloque nuevo", "bloques nuevos")
                        + (value.linked == value.created ? (value.created == 1 ? ", enlazado a su tarea" : ", cada uno enlazado a su tarea") : ""))
                }
                if value.events.count == 1 { parts.append("se crea el evento «" + value.events[0] + "»") }
                else if value.events.count > 1 { parts.append("se crean \(value.events.count) eventos") }
                if value.moved > 0 { parts.append(plural(value.moved, "movido", "movidos")) }
                if value.noted > 0 { parts.append(plural(value.noted, "línea apuntada", "líneas apuntadas") + " en bloques que ya empezaron") }
                if value.removed.count == 1 { parts.append("se quita el bloque de «" + value.removed[0] + "»") }
                else if value.removed.count > 1 { parts.append("se quitan \(value.removed.count) bloques") }
                sentences.append(key + ": " + list(parts) + ".")
            }
            for source in involved where origins[source] != nil { sentences.append(source + ": " + list(origins[source]!) + ".") }
            let unchanged = involved.filter { origins[$0] == nil }
            if !unchanged.isEmpty { sentences.append(list(unchanged) + ": sin cambios.") }
        }
        if sentences.isEmpty { return "Nada que guardar." }
        return (sentences + ["Puedes deshacerlo justo después."]).joined(separator: " ")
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
        case .replan: return "Planificar mi día"
        case .question: return "Preguntar"
        case .review: return "Repaso"
        case .chat: return "Claude"
        }
    }
    /// Flows offered as entries in the panel (the Repaso lives in the Semana panel).
    public static let entries: [AssistantFlow] = [.organizeTomorrow, .closeDay, .inbox, .replan, .question]

    /// The row of «Qué recibe la IA» in docs/ORGANIZER-VERIFICATION.md.
    var sends: String {
        switch self {
        case .organizeTomorrow, .replan:
            return "Tareas (también las atrasadas), bloques, eventos y rutinas del día; profundo real por franja "
                + "horaria de las últimas 4 semanas, sin el iPhone (totales, sin apps); horas de foco reales (con 10 sesiones "
                + "en 5 días) y desvío de estimación por proyecto (con 5 tareas cerradas)"
        case .closeDay:
            return "Tareas pendientes de hoy y atrasadas; bloques y lo real de hoy; intervalos de uso de apps del Mac "
                + "y del iPhone de hoy (app, inicio, fin); desvío de estimación por proyecto"
        case .inbox: return "Tareas de la bandeja (título, proyecto, origen, veces aplazada) y huecos libres de la semana"
        case .review: return "Totales de la semana o el mes y de las 3 anteriores; minutos de iPhone por franja horaria; desvío de estimación por proyecto"
        case .question: return "Lo anterior, solo del periodo preguntado"
        case .chat:
            return "Tareas de hoy a una semana, la bandeja y hasta 30 tareas hechas; bloques con lo real y lo apuntado, eventos y "
                + "rutinas de esos días; uso de apps del Mac y del iPhone de hoy; huecos libres; profundo real por franja, horas de foco, desvío de estimación por proyecto y totales "
                + "de las últimas semanas; hilos de T3 Code de ayer y hoy (tus mensajes y el principio de la última respuesta)"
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
            part(context.focusHours?.windows.count, "franja de foco", "franjas de foco"),
            part(context.estimateDrift?.count, "desvío de estimación por proyecto", "desvíos de estimación por proyecto"),
            part(context.appIntervals?.count, "intervalo de uso de apps", "intervalos de uso de apps"),
            part(context.freeSlots?.count, "hueco libre", "huecos libres"),
            part(context.periods?.count, "periodo", "periodos"),
            part(messages, "mensaje del chat", "mensajes del chat"),
        ].compactMap { $0 }
        return "Ahora se envía: " + (parts.isEmpty ? "nada más que el chat" : parts.joined(separator: ", ")) + "."
    }
}
