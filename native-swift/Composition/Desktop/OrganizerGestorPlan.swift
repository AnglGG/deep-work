import Foundation
import CalendarDomain
import TasksDomain
import RoutinesDomain
import AssistantDomain
import AssistantUI

/// The day plan Gestor (OpenMausBot on the home server) publishes in the Syncthing folder
/// `organizador/omb/propuestas/plan-AAAA-MM-DD.json`. Untrusted data: it is checked whole here and only becomes a
/// proposal in ProposalList, so nothing is written to Todoist, Notion or Google before «Guardar».
/// Tasks are found by origin id, never by title; there is no delete or complete operation.
struct GestorPlan: Equatable {
    static let schema = "deep-work.plan/1", maxBytes = 256 * 1024, maxOperations = 60
    struct TaskRef: Equatable {
        var origin: String, workspace: String?, originID: String
        /// The task's day as Gestor read it: a different day now is pointed out, never fixed silently.
        var due: String?
        var label: String { origin == "notion" ? "notion:\(workspace ?? ""):\(originID)" : "\(origin):\(originID)" }
    }
    enum Action: Equatable {
        case block(start: Date, end: Date, title: String, task: TaskRef?)
        /// A new day for a task, only when the plan asks for it explicitly.
        case move(task: TaskRef, date: String)
    }
    struct Operation: Equatable { var id: String; var action: Action }

    var planID: String, revision: Int, generatedAt: Date, timeZone: TimeZone, planDate: String, expiresAt: Date
    var summary: String?, source: String
    var operations: [Operation]

    struct Invalid: Error, Equatable { let reason: String; init(_ reason: String) { self.reason = reason } }

    static func decode(_ data: Data) throws -> GestorPlan {
        guard data.count <= maxBytes else { throw Invalid("el archivo pasa de \(maxBytes / 1024) KB") }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Invalid("no es un objeto JSON") }
        try only(object, ["schema", "planId", "revision", "generatedAt", "timeZone", "planDate", "expiresAt", "summary", "source", "operations"], "plan")
        guard object["schema"] as? String == schema else { throw Invalid("schema debe ser \(schema)") }
        guard let zoneName = object["timeZone"] as? String, let zone = TimeZone(identifier: zoneName) else { throw Invalid("timeZone no válida") }
        guard let revision = integer(object["revision"]), revision >= 1 else { throw Invalid("revision debe ser un entero ≥ 1") }
        let planDate = try day(object["planDate"], "planDate")
        let generatedAt = try instant(object["generatedAt"], "generatedAt"), expiresAt = try instant(object["expiresAt"], "expiresAt")
        guard expiresAt > generatedAt else { throw Invalid("expiresAt debe ir después de generatedAt") }
        guard let raw = object["operations"] as? [Any] else { throw Invalid("operations debe ser una lista") }
        guard raw.count <= maxOperations else { throw Invalid("como máximo \(maxOperations) operaciones") }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
        var seen = Set<String>()
        let operations = try raw.enumerated().map { index, value -> Operation in
            let place = "operations[\(index)]"
            guard let operation = value as? [String: Any] else { throw Invalid("\(place) debe ser un objeto") }
            let id = try text(operation["operationId"], place + ".operationId", 100)
            guard seen.insert(id).inserted else { throw Invalid("operationId repetido: \(id)") }
            switch operation["action"] as? String {
            case "block":
                try only(operation, ["operationId", "action", "start", "end", "title", "task"], place)
                let start = try instant(operation["start"], place + ".start"), end = try instant(operation["end"], place + ".end")
                guard (5 * 60...720 * 60).contains(end.timeIntervalSince(start)) else { throw Invalid("\(place) debe durar entre 5 min y 12 h") }
                guard RoutineDays.key(start, calendar) == planDate else { throw Invalid("\(place) no es del \(planDate)") }
                let task = try operation["task"].flatMap { $0 is NSNull ? nil : $0 }.map { try ref($0, place + ".task") }
                return Operation(id: id, action: .block(start: start, end: end, title: try text(operation["title"], place + ".title", 200), task: task))
            case "move":
                try only(operation, ["operationId", "action", "task", "date"], place)
                let date = try day(operation["date"], place + ".date")
                guard date >= planDate else { throw Invalid("\(place).date (\(date)) es anterior al plan") }
                return Operation(id: id, action: .move(task: try ref(operation["task"] as Any, place + ".task"), date: date))
            default:
                throw Invalid("\(place).action debe ser block o move; no se borra ni se completa nada")
            }
        }
        let summary = try object["summary"].flatMap { $0 is NSNull ? nil : $0 }.map { try text($0, "summary", 500, allowEmpty: true) }
        return GestorPlan(planID: try text(object["planId"], "planId", 100), revision: revision, generatedAt: generatedAt, timeZone: zone,
            planDate: planDate, expiresAt: expiresAt, summary: summary.flatMap { $0.isEmpty ? nil : $0 },
            source: try object["source"].map { try text($0, "source", 60) } ?? "Gestor", operations: operations)
    }

    private static func ref(_ value: Any, _ place: String) throws -> TaskRef {
        guard let object = value as? [String: Any] else { throw Invalid("\(place) debe ser un objeto") }
        try only(object, ["origin", "workspace", "originID", "due"], place)
        let origin = object["origin"] as? String
        guard origin == "todoist" || origin == "notion", let origin else { throw Invalid("\(place).origin debe ser todoist o notion") }
        let workspace = try object["workspace"].flatMap { $0 is NSNull ? nil : $0 }.map { try text($0, place + ".workspace", 100) }
        guard (origin == "notion") == (workspace != nil) else { throw Invalid("\(place).workspace va solo, y siempre, con notion") }
        let due = try object["due"].flatMap { $0 is NSNull ? nil : $0 }.map { try day($0, place + ".due") }
        return TaskRef(origin: origin, workspace: workspace, originID: try text(object["originID"], place + ".originID", 200), due: due)
    }

    private static func only(_ object: [String: Any], _ allowed: Set<String>, _ place: String) throws {
        if let extra = object.keys.sorted().first(where: { !allowed.contains($0) }) { throw Invalid("campo no admitido en \(place): \(extra)") }
    }

    private static func text(_ value: Any?, _ name: String, _ limit: Int, allowEmpty: Bool = false) throws -> String {
        guard let raw = value as? String else { throw Invalid("\(name) debe ser texto") }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard allowEmpty || !trimmed.isEmpty else { throw Invalid("\(name) no puede estar vacío") }
        guard trimmed.count <= limit else { throw Invalid("\(name) admite como máximo \(limit) caracteres") }
        guard !trimmed.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { throw Invalid("\(name) no admite caracteres de control") }
        return trimmed
    }

    private static func day(_ value: Any?, _ name: String) throws -> String {
        guard let raw = value as? String, raw.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
              let date = RoutineDays.date(raw, utc), RoutineDays.key(date, utc) == raw else { throw Invalid("\(name) debe ser una fecha AAAA-MM-DD") }
        return raw
    }

    /// ISO 8601 with its offset (or Z): an hour without a zone would depend on the Mac's.
    private static func instant(_ value: Any?, _ name: String) throws -> Date {
        guard let raw = value as? String, let date = OriginTime.instant(raw) else { throw Invalid("\(name) debe ser una hora ISO 8601 con desfase") }
        return date
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.rounded() == number.doubleValue,
              abs(number.doubleValue) < 1e9 else { return nil }
        return number.intValue
    }

    private static let utc: Calendar = { var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!; return calendar }()
}

/// The fixed folder shared with the server: `propuestas/` is written only by the server, `recibos/` only by this Mac.
/// Only the exact `plan-<day>.json` is read (never temporaries or `*.sync-conflict*`), and no symbolic link is followed.
struct GestorPlanFolder: Sendable {
    let root: URL
    enum Read: Equatable { case none, file(Data, stamp: Date), refused(String) }

    func read(day: String) -> Read {
        let manager = FileManager.default
        let folder = root.appendingPathComponent("propuestas", isDirectory: true), file = folder.appendingPathComponent("plan-\(day).json")
        for (url, kind) in [(root, FileAttributeType.typeDirectory), (folder, .typeDirectory)] {
            guard let attributes = try? manager.attributesOfItem(atPath: url.path) else { return .none }
            guard attributes[.type] as? FileAttributeType == kind else { return .refused("\(url.lastPathComponent) no es una carpeta normal") }
        }
        guard let attributes = try? manager.attributesOfItem(atPath: file.path) else { return .none }
        guard attributes[.type] as? FileAttributeType == .typeRegular else { return .refused("\(file.lastPathComponent) no es un archivo normal") }
        guard let size = attributes[.size] as? Int, size <= GestorPlan.maxBytes else { return .refused("\(file.lastPathComponent) es demasiado grande") }
        guard let data = try? Data(contentsOf: file) else { return .none }
        return .file(data, stamp: attributes[.modificationDate] as? Date ?? .distantPast)
    }

    func writeReceipt(_ data: Data, day: String) throws {
        let folder = root.appendingPathComponent("recibos", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent("recibo-\(day).json"), options: .atomic)
    }
}

/// What became of each operation of a plan; kept in the organizer state so a new revision never re-applies one.
struct GestorPlanRecord: Codable, Equatable {
    enum Status: String, Codable { case pending, applying, applied, discarded, failed }
    struct Operation: Codable, Equatable { var status: Status; var detail: String? }
    var planDate: String
    var revision: Int
    var operations: [String: Operation] = [:]
}

extension DesktopOrganizer {
    /// After each refresh (tasks already synced): reads today's plan and offers its open operations once per revision.
    func checkGestorPlan() async {
        guard let root = services.planFolder, stateLoaded, !gestorChecking else { return }
        gestorChecking = true; defer { gestorChecking = false }
        let today = RoutineDays.key(now(), calendar), folder = GestorPlanFolder(root: root)
        let read = await Task.detached { folder.read(day: today) }.value
        switch read {
        case .none: return
        case let .refused(reason): refuseGestorPlan(reason, day: today, key: "\(today)#\(reason)")
        case let .file(data, stamp):
            let plan: GestorPlan
            do { plan = try GestorPlan.decode(data) } catch {
                refuseGestorPlan((error as? GestorPlan.Invalid)?.reason ?? "no válido", day: today, key: "\(today)#\(stamp.timeIntervalSince1970)")
                return
            }
            guard plan.planDate == today else { return refuseGestorPlan("planDate \(plan.planDate) no es hoy", day: today, key: "\(today)#\(plan.planDate)") }
            guard now() < plan.expiresAt else { return refuseGestorPlan("caducado", day: today, key: "\(plan.planID)#\(plan.revision)#caducado") }
            offerGestorPlan(plan)
        }
    }

    func refuseGestorPlan(_ reason: String, day: String, key: String) {
        guard gestorRefused != key else { return }
        gestorRefused = key
        writeGestorReceipt(["schema": "deep-work.plan-receipt/1", "planDate": day, "status": "rechazado", "error": reason,
                            "updatedAt": stamp(now())], day: day)
        if reason != "caducado" { shell?.notify("Plan de Gestor no válido: \(reason).", expiresAfter: 10) }
    }

    func offerGestorPlan(_ plan: GestorPlan) {
        var record = state.gestorPlans[plan.planID] ?? GestorPlanRecord(planDate: plan.planDate, revision: plan.revision)
        guard plan.revision >= record.revision else { return } // an older revision arriving late
        let before = record
        record.revision = plan.revision
        for operation in plan.operations {
            switch record.operations[operation.id]?.status {
            case nil: record.operations[operation.id] = .init(status: .pending)
            // A save that never reported back (not the one under way): done if its result is already there, otherwise offered again.
            case .applying? where composer.proposals.saving != .saving: record.operations[operation.id] = gestorAlreadyApplied(operation) ? .init(status: .applied, detail: "comprobado tras un guardado incompleto") : .init(status: .pending)
            default: break
            }
        }
        let open = plan.operations.filter { [.pending, .failed].contains(record.operations[$0.id]?.status) }
        guard !open.isEmpty else {
            if record != before { storeGestorRecord(record, plan: plan) }
            return
        }
        let (items, context, input) = gestorItems(open)
        let proposal = ProposalParser.parse(Self.itemsJSON(items), context: context).proposal
        // Why an operation cannot be offered now (a block already past or on top of an event, a task not found yet):
        // it stays pending and the receipt says why; one offered again loses its old reason.
        let reasons = Dictionary((proposal?.rejected ?? []).compactMap { rejection in rejection.id.map { ($0, rejection.reason) } }) { a, _ in a }
        for operation in open {
            let id = "g:" + operation.id
            let missing = items.contains { $0["id"] as? String == id && ($0["taskID"] as? String)?.hasPrefix("sin-encontrar:") == true }
            let current = record.operations[operation.id]
            record.operations[operation.id]?.detail = reasons[id].map { missing ? "la tarea no está en Deep Work (aún sin sincronizar o ya hecha)" : $0 }
                ?? (current?.status == .failed ? current?.detail : nil)
        }
        if record != before { storeGestorRecord(record, plan: plan) }
        // Offered once per revision and set of offerable operations: a task synced later brings the plan back.
        let offerable = proposal?.items.map(\.id) ?? []
        let key = "\(plan.planID)#\(plan.revision)#" + offerable.joined(separator: ",")
        guard !offerable.isEmpty, !gestorShown.contains(key) else { return }
        guard !gestorBusy else {
            if gestorWaiting != key { gestorWaiting = key; shell?.notify("Plan de Gestor esperando: termina antes la propuesta abierta.", expiresAfter: 10) }
            return
        }
        gestorShown.insert(key)
        proposalOrigins = [:]
        presentProposal(proposal, context: context, input: input, notice: "Plan de \(plan.source) recibido" + (plan.summary.map { ": " + $0 } ?? "."))
        gestorOnScreen = plan
    }

    /// A proposal (an earlier revision of the plan too) is being edited, saved or sits saved with its «Deshacer», or the
    /// AI is answering: the plan waits.
    var gestorBusy: Bool {
        if aiTurn != nil { return true }
        guard composer.proposals.proposal != nil else { return false }
        switch composer.proposals.saving {
        case .saving, .editing: return true
        case .saved: return screen.aiOpen
        }
    }

    /// The list on screen is the one built from `gestorOnScreen`.
    var gestorProposalOnScreen: Bool {
        guard gestorOnScreen != nil, let proposal = composer.proposals.proposal else { return false }
        return (proposal.items.map(\.id) + proposal.rejected.compactMap(\.id)).allSatisfy { $0.hasPrefix("g:") }
    }

    /// The open operations as proposal items («g:<operationId>»), checked against the inbox-shaped context an MCP
    /// proposal uses: every open task is addressable and times are checked against the free slots.
    func gestorItems(_ open: [GestorPlan.Operation]) -> ([[String: Any]], AssistantContext, AssistantInput) {
        var input = assistantInput(usage: usage)
        input.tasks = input.tasks.filter { !$0.done }.map { var task = $0; task.day = nil; return task }
        let context = AssistantContext(flow: .inbox, input: input)
        let dates = ISO8601DateFormatter(); dates.timeZone = calendar.timeZone
        let hours = DateFormatter(); hours.dateFormat = "HH:mm"; hours.timeZone = calendar.timeZone
        let items = open.map { operation -> [String: Any] in
            let id = "g:" + operation.id
            switch operation.action {
            case let .block(start, end, title, ref):
                var fields: [String: Any] = ["id": id, "kind": "createBlock", "start": dates.string(from: start), "end": dates.string(from: end),
                                             "destination": "Google Calendar"]
                let span = "\(hours.string(from: start))–\(hours.string(from: end))"
                if let ref {
                    let task = gestorTask(ref)
                    fields["taskID"] = task?.id ?? "sin-encontrar:" + ref.label
                    fields["summary"] = "Bloque «\(task?.title ?? title)» \(span)" + gestorFlags(ref, task)
                } else {
                    fields["title"] = title; fields["summary"] = "Bloque «\(title)» \(span)"
                }
                return fields
            case let .move(ref, date):
                let task = gestorTask(ref)
                return ["id": id, "kind": "setDue", "taskID": task?.id ?? "sin-encontrar:" + ref.label, "due": date,
                        "summary": "«\(task?.title ?? ref.label)» para el \(date)" + gestorFlags(ref, task),
                        "destination": task.map(OrganizerText.source) ?? "Origen"]
            }
        }
        return (items, context, input)
    }

    /// The task a reference names, by origin and origin id only (Notion ids with or without dashes).
    func gestorTask(_ ref: GestorPlan.TaskRef) -> TaskItem? {
        func plain(_ id: String) -> String { id.replacingOccurrences(of: "-", with: "").lowercased() }
        return tasks.items.first { item in
            guard !item.completed else { return false }
            switch item.origin {
            case .todoist: return ref.origin == "todoist" && item.originID == ref.originID
            case let .notion(workspace, _): return ref.origin == "notion" && workspace == ref.workspace && plain(item.originID) == plain(ref.originID)
            }
        }
    }

    func gestorFlags(_ ref: GestorPlan.TaskRef, _ task: TaskItem?) -> String {
        guard let task, let seen = ref.due, task.due?.date != seen else { return "" }
        return " · ojo: su fecha cambió desde el plan (ahora \(task.due?.date ?? "sin fecha"))"
    }

    /// Whether an operation whose save never reported back is already done (a block at those hours, the task's day).
    func gestorAlreadyApplied(_ operation: GestorPlan.Operation) -> Bool {
        switch operation.action {
        case let .block(start, end, title, ref):
            let taskID = ref.flatMap(gestorTask)?.id
            return freshEvents().contains { event in
                CalendarDates.parse(event.start) == start && CalendarDates.parse(event.end) == end
                    && (taskID.map { OrganizerPlan.taskID(url: event.url) == $0 } ?? (event.title == title))
            }
        case let .move(ref, date):
            return gestorTask(ref)?.due?.date == date
        }
    }

    /// Marks the operations of the plan on screen after «Guardar» (ticked: applying; left unticked: discarded).
    func gestorSaving(_ items: [ProposalItem]) -> GestorPlan? {
        guard gestorProposalOnScreen, let plan = gestorOnScreen, var record = state.gestorPlans[plan.planID] else { return nil }
        let ticked = Set(items.map(\.id))
        for item in composer.proposals.proposal?.items ?? [] where item.id.hasPrefix("g:") {
            record.operations[String(item.id.dropFirst(2))] = ticked.contains(item.id) ? .init(status: .applying) : .init(status: .discarded, detail: "sin marcar al guardar")
        }
        storeGestorRecord(record, plan: plan)
        return plan
    }

    func gestorSaved(_ plan: GestorPlan, _ results: [String: ProposalItemResult]) {
        guard var record = state.gestorPlans[plan.planID] else { return }
        var applied: [String] = []
        for (id, result) in results where id.hasPrefix("g:") {
            let key = String(id.dropFirst(2))
            switch result {
            case .applied: record.operations[key] = .init(status: .applied); applied.append(key)
            case .cannotUndo: record.operations[key] = .init(status: .applied)
            case let .failed(reason): record.operations[key] = .init(status: .failed, detail: reason)
            case let .waiting(on): record.operations[key] = .init(status: .failed, detail: "esperaba a \(on), que no se aplicó")
            }
        }
        gestorUndoable = (plan, applied)
        storeGestorRecord(record, plan: plan)
    }

    /// «Descartar» on the plan: what was offered is discarded; what could not be offered stays pending.
    func gestorDiscarded() {
        guard gestorProposalOnScreen, let plan = gestorOnScreen, var record = state.gestorPlans[plan.planID] else { return }
        for item in composer.proposals.proposal?.items ?? [] where item.id.hasPrefix("g:") {
            record.operations[String(item.id.dropFirst(2))] = .init(status: .discarded, detail: "descartado en Deep Work")
        }
        gestorOnScreen = nil
        storeGestorRecord(record, plan: plan)
    }

    /// «Deshacer» after saving the plan: those operations count as discarded (Ángel took them back).
    func gestorUndone() {
        guard let (plan, applied) = gestorUndoable, var record = state.gestorPlans[plan.planID] else { return }
        gestorUndoable = nil
        for key in applied { record.operations[key] = .init(status: .discarded, detail: "deshecho en Deep Work") }
        storeGestorRecord(record, plan: plan)
    }

    func storeGestorRecord(_ record: GestorPlanRecord, plan: GestorPlan) {
        let oldest = RoutineDays.key(calendar.date(byAdding: .day, value: -7, to: now())!, calendar)
        state.gestorPlans = state.gestorPlans.filter { $0.value.planDate >= oldest }
        state.gestorPlans[plan.planID] = record
        saveState()
        var counts = ["proposed": plan.operations.count, "applied": 0, "discarded": 0, "pending": 0, "failed": 0]
        let operations: [[String: Any]] = plan.operations.map { operation in
            let entry = record.operations[operation.id] ?? .init(status: .pending)
            let status = entry.status == .applying ? "pending" : entry.status.rawValue
            counts[status, default: 0] += 1
            var line: [String: Any] = ["operationId": operation.id, "status": status]
            line["detail"] = entry.detail ?? (entry.status == .applying ? "guardando" : nil)
            return line
        }
        writeGestorReceipt(["schema": "deep-work.plan-receipt/1", "planId": plan.planID, "revision": plan.revision, "planDate": plan.planDate,
                            "status": "recibido", "updatedAt": stamp(now()), "counts": counts, "operations": operations,
                            "errors": operations.filter { $0["status"] as? String == "failed" }.compactMap { $0["detail"] }], day: plan.planDate)
    }

    /// Receipts go out in order on one serial queue, off the main thread.
    func writeGestorReceipt(_ receipt: [String: Any], day: String) {
        guard let root = services.planFolder,
              let data = try? JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return }
        let folder = GestorPlanFolder(root: root)
        Self.receipts.async {
            guard (try? folder.writeReceipt(data, day: day)) == nil else { return }
            Task { @MainActor [weak self] in self?.shell?.notify("No se pudo escribir el recibo del plan de Gestor.") }
        }
    }
    private static let receipts = DispatchQueue(label: "deepwork.organizer.gestor-receipts", qos: .utility)

    func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter(); formatter.timeZone = calendar.timeZone
        return formatter.string(from: date)
    }
}
