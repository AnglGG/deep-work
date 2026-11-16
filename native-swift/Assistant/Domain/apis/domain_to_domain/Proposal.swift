import Foundation

public struct ProposalItem: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case moveBlock, createBlock, deleteOwnBlock, setDue, setLabel, split, complete
        /// A new task in its origin; never proposed for an existing task.
        case createTask
        /// A new title for a task.
        case rename
        /// A new estimate (minutes) for a task.
        case setEstimate
        /// A done task back to pending.
        case reopen
        /// A task out of its origin, only when Ángel asks: Notion's trash; Todoist deletes it («Deshacer» recreates it).
        case deleteTask
        /// A new event with a date (a presentation, an exam) that Ángel asks to note down; it may fall on any future day.
        case createEvent
        /// A task done in the time of a block that already started, noted under «Tareas hechas» of that block (the task
        /// itself does not change; `complete` closes it).
        case noteDone
        /// One line of work done in a block that already started (what his T3 Code threads say he did), noted under
        /// «Trabajo hecho» of that block.
        case noteWork
    }
    public enum Label: String, Sendable { case someday = "algun-dia", waiting = "esperando" }
    public struct Part: Equatable, Sendable { public let title: String, minutes: Int }

    public let id: String
    public let kind: Kind
    public let taskID: String?, blockID: String?
    public let start: Date?, end: Date?
    public let due: String?
    public let label: Label?
    public let into: [Part]
    /// Title of a new task, or of a block without a task.
    public let title: String?
    /// Estimate of a new task.
    public let minutes: Int?
    public let dependsOn: [String]
    /// What changes, in Ángel's words.
    public let summary: String
    /// What is written where (Google Calendar, Todoist, Notion).
    public let destination: String
}

public struct ProposalRejection: Error, Equatable, Sendable {
    public let id: String?
    public let reason: String
    /// The AI's own «qué cambia», so the list names the change instead of its internal id.
    public let summary: String?
    public init(id: String?, reason: String, summary: String? = nil) { self.id = id; self.reason = reason; self.summary = summary }
}

/// A list of AI proposals already checked against the context it was generated from. Nothing here is applied.
public struct Proposal: Equatable, Sendable {
    public let items: [ProposalItem]
    public let rejected: [ProposalRejection]
    /// Items offered without a tick (Ángel ticks them if he wants them), such as a block that no longer fits today
    /// going to tomorrow.
    public var unchecked: Set<String> = []

    /// « · 1 de 2» when this proposal creates several blocks for the same task (the list and the calendar name them
    /// alike); empty otherwise.
    public func part(_ item: ProposalItem) -> String {
        guard item.kind == .createBlock, let task = item.taskID else { return "" }
        let siblings = items.filter { $0.kind == .createBlock && $0.taskID == task }
        guard siblings.count > 1, let index = siblings.firstIndex(where: { $0.id == item.id }) else { return "" }
        return " · \(index + 1) de \(siblings.count)"
    }

    /// The list with one block at another time (dragged in the calendar), checked by the same rules as a reply: the
    /// reason instead when it starts before now, leaves the day or overlaps anything.
    public func moving(_ id: String, start: Date, end: Date, context: AssistantContext) -> Result<Proposal, ProposalRejection> {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].start != nil, start < end else {
            return .failure(ProposalRejection(id: id, reason: "no se puede mover"))
        }
        let old = items[index]
        let moved = ProposalItem(id: old.id, kind: old.kind, taskID: old.taskID, blockID: old.blockID, start: start, end: end,
                                 due: old.due, label: old.label, into: old.into, title: old.title, minutes: old.minutes,
                                 dependsOn: old.dependsOn, summary: old.summary, destination: old.destination)
        var changed = items; changed[index] = moved
        do { try ProposalParser.check(moved, context: context) } catch {
            return .failure(ProposalRejection(id: id, reason: (error as? ProposalParser.Invalid)?.reason ?? "no se puede mover", summary: old.summary))
        }
        var rejected: [ProposalRejection] = []
        _ = ProposalParser.rejectingOverlaps(changed, context: context, dates: ISO8601DateFormatter(), rejected: &rejected)
        if let first = rejected.first { return .failure(first) }
        return .success(Proposal(items: changed, rejected: self.rejected, unchecked: unchecked))
    }

    /// Checked items whose requirements are unchecked (directly or through another item), with «depende de …».
    /// «Guardar» stays disabled while this is not empty.
    public func blocked(checked: Set<String>) -> [String: String] {
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var memo: [String: String?] = [:]
        func reason(_ id: String) -> String? {
            if let known = memo[id] { return known }
            memo[id] = .some(nil)
            let missing = (byID[id]?.dependsOn ?? []).first { !checked.contains($0) || reason($0) != nil }
            let result = missing.map { "depende de «" + (byID[$0]?.summary ?? $0) + "»" }
            memo[id] = .some(result)
            return result
        }
        var blocked: [String: String] = [:]
        for id in checked where byID[id] != nil {
            if let text = reason(id) { blocked[id] = text }
        }
        return blocked
    }
}

/// Accepts only a bare JSON object, or exactly one fenced ```json block, shaped `{"items":[…]}` (optionally with
/// `"message"`). Anything else — prose, text imitating tool calls, other JSON — is plain chat text with no actions.
public enum ProposalParser {
    static let fences = try? NSRegularExpression(pattern: "```[A-Za-z]*[ \\t]*\\n([\\s\\S]*?)\\n?```")

    public static func parse(_ text: String, context: AssistantContext) -> AssistantReply {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let (candidate, prose) = extract(trimmed)
        let parsed = candidate.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) }
        guard let object = parsed as? [String: Any],
              Set(object.keys).isSubset(of: ["items", "message"]), let rawItems = object["items"] as? [Any],
              object["message"].map({ $0 is String }) ?? true
        else { return AssistantReply(text: trimmed, proposal: nil) }
        let message = (object["message"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let reply = [prose, message].filter { !$0.isEmpty }.joined(separator: "\n\n")
        return AssistantReply(text: reply, proposal: validate(rawItems, context: context), after: prose.isEmpty ? "" : message)
    }

    /// The JSON candidate and the prose around it.
    static func extract(_ text: String) -> (String?, String) {
        if text.hasPrefix("{") && text.hasSuffix("}") { return (text, "") }
        let matches = fences?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        guard matches.count == 1, let whole = Range(matches[0].range, in: text),
              let body = Range(matches[0].range(at: 1), in: text) else { return (nil, "") }
        let prose = String(text[..<whole.lowerBound]) + String(text[whole.upperBound...])
        return (String(text[body]).trimmingCharacters(in: .whitespacesAndNewlines),
                prose.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func validate(_ rawItems: [Any], context: AssistantContext) -> Proposal {
        let dates = ISO8601DateFormatter()
        var rejected: [ProposalRejection] = []
        var items: [ProposalItem] = []
        for raw in rawItems {
            let object = raw as? [String: Any] ?? [:]
            do {
                let item = try decode(object, dates: dates)
                if items.contains(where: { $0.id == item.id }) { throw Invalid(reason: "id repetido") }
                try check(item, context: context)
                items.append(item)
            } catch {
                let reason = (error as? Invalid)?.reason ?? "propuesta no válida"
                rejected.append(ProposalRejection(id: object["id"] as? String, reason: reason, summary: object["summary"] as? String))
            }
        }
        items = rejectingOverlaps(items, context: context, dates: dates, rejected: &rejected)
        // Dependencies must point at accepted items and never form a cycle.
        while let broken = items.first(where: { item in
            let accepted = Set(items.map(\.id))
            return !item.dependsOn.allSatisfy { accepted.contains($0) && $0 != item.id } || cycles(item.id, items)
        }) {
            rejected.append(ProposalRejection(id: broken.id, reason: "depende de una propuesta rechazada o circular", summary: broken.summary))
            items.removeAll { $0.id == broken.id }
        }
        return Proposal(items: items, rejected: rejected)
    }

    /// Time conflicts: events and routines, blocks the list does not move or remove, and earlier proposals.
    /// Moving a task to another day removes its own blocks that have not started (as saving does), so it frees them too.
    /// A moved or removed block keeps its slot for the proposal that frees it and the ones depending on that
    /// proposal, so unticking or rejecting it also blocks or rejects whatever reuses the slot.
    static func rejectingOverlaps(_ items: [ProposalItem], context: AssistantContext, dates: ISO8601DateFormatter,
                                  rejected: inout [ProposalRejection]) -> [ProposalItem] {
        func interval(_ start: String, _ end: String) -> (Date, Date)? {
            guard let from = dates.date(from: start), let until = dates.date(from: end) else { return nil }
            return (from, until)
        }
        var releasers = Dictionary(items.filter { [.moveBlock, .deleteOwnBlock].contains($0.kind) }
            .compactMap { item in item.blockID.map { ($0, item.id) } }, uniquingKeysWith: { first, _ in first })
        for item in items where item.kind == .setDue {
            for block in context.blockByID.values.sorted(by: { $0.id < $1.id })
            where block.own && block.taskID == item.taskID && releasers[block.id] == nil && String(block.start.prefix(10)) != item.due {
                if let start = dates.date(from: block.start), start > context.now { releasers[block.id] = item.id }
            }
        }
        var occupied: [(start: Date, end: Date, holder: String?)] = context.fixedSlots
            .compactMap { interval($0.start, $0.end).map { ($0.0, $0.1, nil) } }
        let fixedCount = occupied.count
        occupied += context.blockByID.values.compactMap { block in
            interval(block.start, block.end).map { ($0.0, $0.1, releasers[block.id]) }
        }
        return items.filter { item in
            // An event Ángel asks for is his commitment: it may overlap whatever else is planned.
            guard item.kind != .createEvent, let start = item.start, let end = item.end else { return true }
            guard let hit = occupied.firstIndex(where: { slot in
                guard start < slot.end && end > slot.start else { return false }
                guard let holder = slot.holder else { return true }
                return holder != item.id && !depends(item.id, on: holder, items)
            }) else {
                occupied.append((start, end, nil))
                return true
            }
            let reason = hit < fixedCount ? "cae encima de un evento o una rutina"
                : occupied[hit].holder != nil ? "usa el hueco que libera otra propuesta sin depender de ella"
                : "se solapa con otro bloque o propuesta"
            rejected.append(ProposalRejection(id: item.id, reason: reason, summary: item.summary))
            return false
        }
    }

    struct Invalid: Error { let reason: String }

    static let fields: Set<String> = ["id", "kind", "taskID", "blockID", "start", "end", "due", "label", "into",
                                      "title", "minutes", "dependsOn", "summary", "destination"]
    static let required: [ProposalItem.Kind: Set<String>] = [
        .moveBlock: ["blockID", "start", "end"], .createBlock: ["start", "end"],
        .deleteOwnBlock: ["blockID"], .setDue: ["taskID", "due"], .setLabel: ["taskID", "label"],
        .split: ["taskID", "into"], .complete: ["taskID"], .createTask: ["title"],
        .rename: ["taskID", "title"], .setEstimate: ["taskID", "minutes"], .reopen: ["taskID"],
        .deleteTask: ["taskID"], .createEvent: ["title", "start", "end"],
        .noteDone: ["blockID", "taskID"], .noteWork: ["blockID", "title"]]
    /// A block names its task, or has its own title when it has none.
    static let optional: [ProposalItem.Kind: Set<String>] = [.moveBlock: ["taskID"], .deleteOwnBlock: ["taskID"],
                                                             .createBlock: ["taskID", "title"], .createTask: ["due", "minutes"]]

    /// Reads one item field by field; null counts as absent, any other unexpected shape rejects the item.
    struct Fields {
        let object: [String: Any]
        let present: Set<String>
        init(_ object: [String: Any]) {
            self.object = object
            present = Set(object.filter { !($0.value is NSNull) }.keys)
        }
        func text(_ key: String) throws -> String? {
            guard present.contains(key) else { return nil }
            guard let value = object[key] as? String, !value.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw Invalid(reason: "campo no válido: " + key)
            }
            return value
        }
    }

    static func decode(_ object: [String: Any], dates: ISO8601DateFormatter) throws -> ProposalItem {
        let fields = Fields(object)
        guard let id = try? fields.text("id") else { throw Invalid(reason: "falta el id") }
        let kind = try kind(object["kind"] as? String ?? "")
        let allowed = required[kind, default: []].union(optional[kind] ?? [])
            .union(["id", "kind", "dependsOn", "summary", "destination"])
        guard fields.present.isSubset(of: Self.fields) else { throw Invalid(reason: "campo desconocido") }
        guard fields.present.isSubset(of: allowed), required[kind, default: []].isSubset(of: fields.present) else {
            throw Invalid(reason: "campos no válidos para " + kind.rawValue)
        }
        guard let summary = try fields.text("summary"), let destination = try fields.text("destination") else {
            throw Invalid(reason: "falta qué cambia y dónde se escribe")
        }
        let start = try fields.text("start").map { try date($0, dates) }
        let end = try fields.text("end").map { try date($0, dates) }
        if let start, let end, start >= end { throw Invalid(reason: "el inicio no es anterior al fin") }
        let due = try fields.text("due")
        if let due, due.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) == nil {
            throw Invalid(reason: "fecha límite no válida")
        }
        let label = try fields.text("label").map { value in
            guard let label = ProposalItem.Label(rawValue: value) else {
                throw Invalid(reason: "etiqueta no permitida")
            }
            return label
        }
        let parts = fields.present.contains("into") ? try parts(object["into"]) : []
        let title = try fields.text("title")
        if kind == .createBlock, (title == nil) == !fields.present.contains("taskID") {
            throw Invalid(reason: "un bloque nuevo lleva su tarea o su título")
        }
        let minutes = try fields.present.contains("minutes") ? positive(object["minutes"]) : nil
        guard !fields.present.contains("dependsOn") || object["dependsOn"] is [String] else {
            throw Invalid(reason: "dependencias no válidas")
        }
        return ProposalItem(id: id, kind: kind, taskID: try fields.text("taskID"), blockID: try fields.text("blockID"),
                            start: start, end: end, due: due, label: label, into: parts, title: title, minutes: minutes,
                            dependsOn: object["dependsOn"] as? [String] ?? [], summary: summary,
                            destination: destination)
    }

    static func kind(_ raw: String) throws -> ProposalItem.Kind {
        if let kind = ProposalItem.Kind(rawValue: raw) { return kind }
        let destructive = "delete|archive|remove|trash|borrar|archivar|eliminar"
        if raw.range(of: destructive, options: [.regularExpression, .caseInsensitive]) != nil {
            throw Invalid(reason: "una tarea solo se borra si la pides borrar")
        }
        throw Invalid(reason: "tipo de cambio no permitido")
    }

    static func positive(_ value: Any?) throws -> Int {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let minutes = Int(exactly: number.doubleValue), minutes > 0 else { throw Invalid(reason: "minutos no válidos") }
        return minutes
    }

    static func parts(_ value: Any?) throws -> [ProposalItem.Part] {
        guard let raw = value as? [[String: Any]], raw.count >= 2 else {
            throw Invalid(reason: "dividir necesita dos partes o más")
        }
        return try raw.map { part in
            guard Set(part.keys) == ["title", "minutes"], let title = part["title"] as? String, !title.isEmpty,
                  let number = part["minutes"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  let minutes = Int(exactly: number.doubleValue), minutes > 0
            else { throw Invalid(reason: "parte no válida") }
            return ProposalItem.Part(title: title, minutes: minutes)
        }
    }

    static func date(_ value: String, _ dates: ISO8601DateFormatter) throws -> Date {
        guard let date = dates.date(from: value) else { throw Invalid(reason: "hora no válida") }
        return date
    }

    static func check(_ item: ProposalItem, context: AssistantContext) throws {
        if let taskID = item.taskID, !context.taskIDs.contains(taskID) { throw Invalid(reason: "tarea desconocida") }
        // Only a done task can be reopened, and a done task only reopened (or noted in the block it was done in).
        let done = Set((context.done ?? []).map(\.id))
        if let taskID = item.taskID, item.kind != .noteDone, done.contains(taskID) != (item.kind == .reopen) {
            throw Invalid(reason: item.kind == .reopen ? "la tarea no está hecha" : "la tarea ya está hecha")
        }
        // A new or moved block never starts in the past: «¿qué hago ahora?» cannot offer a slot already gone.
        if [.createBlock, .moveBlock, .createEvent].contains(item.kind), let start = item.start, start < context.now.addingTimeInterval(-60) {
            throw Invalid(reason: "empieza antes de ahora")
        }
        // Outside the coverage the events and routines that could overlap are unknown.
        if item.kind != .createEvent, let start = item.start, let end = item.end,
           !context.coverage.contains(where: { $0.start <= start && end <= $0.end }) {
            throw Invalid(reason: context.flow == .inbox ? "no cabe en un hueco libre recibido"
                          : "fuera del día que cubre el contexto")
        }
        guard let blockID = item.blockID else { return }
        if context.fixedSlots.contains(where: { $0.id == blockID }) {
            throw Invalid(reason: "las propuestas no cambian eventos ni rutinas")
        }
        guard let block = context.blockByID[blockID] else { throw Invalid(reason: "bloque desconocido") }
        guard block.own else { throw Invalid(reason: "solo se cambian bloques creados por Deep Work") }
        guard [.noteDone, .noteWork].contains(item.kind) else { return }
        // What was done goes in a block that already started; one still ahead has nothing done yet.
        if let start = ISO8601DateFormatter().date(from: block.start), start > context.now {
            throw Invalid(reason: "el bloque aún no ha empezado")
        }
        if item.kind == .noteDone, let taskID = item.taskID, (block.doneTaskIDs ?? []).contains(taskID) {
            throw Invalid(reason: "la tarea ya está apuntada en el bloque")
        }
    }

    static func cycles(_ id: String, _ items: [ProposalItem]) -> Bool { depends(id, on: id, items) }

    /// Whether `id` requires `target`, directly or through other items.
    static func depends(_ id: String, on target: String, _ items: [ProposalItem]) -> Bool {
        let byID = Dictionary(items.map { ($0.id, $0.dependsOn) }, uniquingKeysWith: { first, _ in first })
        var seen: Set<String> = [], pending = byID[id] ?? []
        while let next = pending.popLast() {
            if next == target { return true }
            if seen.insert(next).inserted { pending += byID[next] ?? [] }
        }
        return false
    }
}
