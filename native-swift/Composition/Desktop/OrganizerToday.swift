import Foundation
import TasksDomain
import TasksUI
import RoutinesDomain

/// The day's list Gestor (the bot on the home server) leaves in the Syncthing folder:
/// `<planFolder>/propuestas/dia-AAAA-MM-DD.json`. Untrusted data, checked whole: Deep Work only shows it (section
/// «Hoy» of the column) and writes nothing because of it. The items' order is their priority; tasks are found by
/// origin and origin id, never by title (the title is shown only while the task is not loaded).
struct GestorDay: Equatable {
    static let schema = "deep-work.day/1", maxBytes = 256 * 1024, maxItems = 60, maxEstimate = 720
    struct TaskRef: Equatable, Hashable {
        var origin: String, workspace: String?, originID: String
        /// What the log writes back for this task.
        var json: [String: Any] {
            var value: [String: Any] = ["origin": origin, "originID": originID]
            value["workspace"] = workspace
            return value
        }
        var key: String { origin + ":" + (workspace ?? "") + ":" + GestorDay.plain(originID) }
    }
    struct Item: Equatable { var task: TaskRef; var title: String; var estimateMinutes: Int? }

    var day: String, revision: Int, generatedAt: Date
    var items: [Item]

    struct Invalid: Error, Equatable { let reason: String; init(_ reason: String) { self.reason = reason } }

    /// `day` is the day the file name says: a list of another day is refused whole.
    static func decode(_ data: Data, day expected: String) throws -> GestorDay {
        guard data.count <= maxBytes else { throw Invalid("el archivo pasa de \(maxBytes / 1024) KB") }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Invalid("no es un objeto JSON") }
        try only(object, ["schema", "day", "revision", "generatedAt", "items"], "lista")
        guard object["schema"] as? String == schema else { throw Invalid("schema debe ser \(schema)") }
        let day = try self.day(object["day"], "day")
        guard day == expected else { throw Invalid("day \(day) no es el del archivo (\(expected))") }
        guard let revision = integer(object["revision"]), revision >= 1 else { throw Invalid("revision debe ser un entero ≥ 1") }
        guard let raw = object["generatedAt"] as? String, let generatedAt = OriginTime.instant(raw), hasOffset(raw) else {
            throw Invalid("generatedAt debe ser una hora ISO 8601 con desfase")
        }
        guard let list = object["items"] as? [Any] else { throw Invalid("items debe ser una lista") }
        guard list.count <= maxItems else { throw Invalid("como máximo \(maxItems) tareas") }
        var seen = Set<String>(), items: [Item] = []
        for (index, value) in list.enumerated() {
            let place = "items[\(index)]"
            guard let entry = value as? [String: Any] else { throw Invalid("\(place) debe ser un objeto") }
            try only(entry, ["task", "title", "estimateMinutes"], place)
            let task = try ref(entry["task"] as Any, place + ".task")
            let title = try text(entry["title"], place + ".title", 200)
            var estimate: Int?
            if let value = entry["estimateMinutes"], !(value is NSNull) {
                guard let minutes = integer(value), (1...maxEstimate).contains(minutes) else {
                    throw Invalid("\(place).estimateMinutes debe ser un entero entre 1 y \(maxEstimate)")
                }
                estimate = minutes
            }
            // The same task twice keeps its first place.
            guard seen.insert(task.key).inserted else { continue }
            items.append(Item(task: task, title: title, estimateMinutes: estimate))
        }
        return GestorDay(day: day, revision: revision, generatedAt: generatedAt, items: items)
    }

    static func plain(_ id: String) -> String { id.replacingOccurrences(of: "-", with: "").lowercased() }

    private static func ref(_ value: Any, _ place: String) throws -> TaskRef {
        guard let object = value as? [String: Any] else { throw Invalid("\(place) debe ser un objeto") }
        try only(object, ["origin", "workspace", "originID"], place)
        let origin = object["origin"] as? String
        guard origin == "todoist" || origin == "notion" || origin == "reminders", let origin else {
            throw Invalid("\(place).origin debe ser todoist, notion o reminders")
        }
        let workspace = try object["workspace"].flatMap { $0 is NSNull ? nil : $0 }.map { try text($0, place + ".workspace", 100) }
        guard origin == "notion" || workspace == nil else { throw Invalid("\(place).workspace va solo con notion") }
        return TaskRef(origin: origin, workspace: workspace, originID: try text(object["originID"], place + ".originID", 200))
    }

    private static func only(_ object: [String: Any], _ allowed: Set<String>, _ place: String) throws {
        if let extra = object.keys.sorted().first(where: { !allowed.contains($0) }) { throw Invalid("campo no admitido en \(place): \(extra)") }
    }

    private static func text(_ value: Any?, _ name: String, _ limit: Int) throws -> String {
        guard let raw = value as? String else { throw Invalid("\(name) debe ser texto") }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Invalid("\(name) no puede estar vacío") }
        guard trimmed.count <= limit else { throw Invalid("\(name) admite como máximo \(limit) caracteres") }
        guard !trimmed.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { throw Invalid("\(name) no admite caracteres de control") }
        return trimmed
    }

    private static func day(_ value: Any?, _ name: String) throws -> String {
        guard let raw = value as? String, raw.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
              let date = RoutineDays.date(raw, utc), RoutineDays.key(date, utc) == raw else { throw Invalid("\(name) debe ser una fecha AAAA-MM-DD") }
        return raw
    }

    /// «…Z» or «…±HH:MM»: an hour without a zone would depend on the Mac's.
    private static func hasOffset(_ raw: String) -> Bool {
        raw.hasSuffix("Z") || raw.range(of: #"[+-]\d{2}:?\d{2}$"#, options: .regularExpression) != nil
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.rounded() == number.doubleValue,
              abs(number.doubleValue) < 1e9 else { return nil }
        return number.intValue
    }

    private static let utc: Calendar = { var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!; return calendar }()
}

/// The folder shared with the server: `propuestas/` is written only by Gestor, `registro/` only by this Mac.
/// Only the exact `dia-<day>.json` is read (never temporaries, `*.sync-conflict*` or the old `plan-*.json`), and no
/// symbolic link is followed. Nothing is written outside `registro/`, and nothing at all while the folder is missing.
struct GestorFolder: Sendable {
    let root: URL
    enum Read: Equatable { case none, file(Data), refused(String) }

    func read(day: String) -> Read {
        let manager = FileManager.default
        let folder = root.appendingPathComponent("propuestas", isDirectory: true), file = folder.appendingPathComponent("dia-\(day).json")
        for url in [root, folder] {
            guard let attributes = try? manager.attributesOfItem(atPath: url.path) else { return .none }
            guard attributes[.type] as? FileAttributeType == .typeDirectory else { return .refused("\(url.lastPathComponent) no es una carpeta normal") }
        }
        guard let attributes = try? manager.attributesOfItem(atPath: file.path) else { return .none }
        guard attributes[.type] as? FileAttributeType == .typeRegular else { return .refused("\(file.lastPathComponent) no es un archivo normal") }
        guard let size = attributes[.size] as? Int, size <= GestorDay.maxBytes else { return .refused("\(file.lastPathComponent) es demasiado grande") }
        guard let data = try? Data(contentsOf: file) else { return .none }
        return .file(data)
    }

    /// The list of `day`, or why it was refused (nil: there is none).
    func list(day: String) -> Result<GestorDay, GestorDay.Invalid>? {
        switch read(day: day) {
        case .none: return nil
        case let .refused(reason): return .failure(GestorDay.Invalid(reason))
        case let .file(data):
            do { return .success(try GestorDay.decode(data, day: day)) }
            catch { return .failure(error as? GestorDay.Invalid ?? GestorDay.Invalid("no válido")) }
        }
    }

    /// Days back a list still stands in for a day without its own.
    static let carryDays = 7

    /// The list of `day`; without one, the most recent valid list of the `carryDays` before it, so Gestor's order stays
    /// until the new one arrives. `days` are the earlier keys, newest first. A refused list of `day` is reported, not skipped.
    func latest(day: String, before days: [String]) -> Result<GestorDay, GestorDay.Invalid>? {
        if let own = list(day: day) { return own }
        for earlier in days.prefix(Self.carryDays) {
            if case let .success(list)? = list(day: earlier) { return .success(list) }
        }
        return nil
    }

    /// `registro/registro-<day>.json`, atomically. Refused while `root` is not a real folder.
    func writeLog(_ data: Data, day: String) throws {
        let manager = FileManager.default
        guard (try? manager.attributesOfItem(atPath: root.path))?[.type] as? FileAttributeType == .typeDirectory else { throw CocoaError(.fileNoSuchFile) }
        let folder = root.appendingPathComponent("registro", isDirectory: true)
        if let type = (try? manager.attributesOfItem(atPath: folder.path))?[.type] as? FileAttributeType {
            guard type == .typeDirectory else { throw CocoaError(.fileWriteInvalidFileName) }
        } else {
            try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        }
        try data.write(to: folder.appendingPathComponent("registro-\(day).json"), options: .atomic)
    }
}

extension DesktopOrganizer {
    /// After each task refresh: today's list, read off the main thread. A missing file means no section; an invalid
    /// one too, noted discreetly in the sync detail («Gestor»), never with an alert.
    func readToday() async {
        guard let root = services.planFolder else { gestorToday = nil; gestorProblem = nil; return }
        let day = RoutineDays.key(now(), calendar), folder = GestorFolder(root: root)
        let start = calendar.startOfDay(for: now())
        let earlier = (1...GestorFolder.carryDays).compactMap { calendar.date(byAdding: .day, value: -$0, to: start) }.map { RoutineDays.key($0, calendar) }
        let result = await Task.detached { folder.latest(day: day, before: earlier) }.value
        switch result {
        case nil: gestorToday = nil; gestorProblem = nil
        case let .success(list)?: gestorToday = list; gestorProblem = nil
        case let .failure(invalid)?:
            gestorToday = nil
            if gestorProblem != invalid.reason { NSLog("Deep Work: dia-%@.json de Gestor no válido: %@", day, invalid.reason) }
            gestorProblem = invalid.reason
        }
    }

    /// The task a reference names, by origin and origin id only (Notion ids with or without dashes; a Notion reference
    /// without workspace matches any). An open task wins over a done copy.
    func gestorTask(_ ref: GestorDay.TaskRef) -> TaskItem? {
        let matches = tasks.candidates(for: ref).filter { item in
            switch item.origin {
            case .todoist: return ref.origin == "todoist" && item.originID == ref.originID
            case .reminders: return ref.origin == "reminders" && item.originID == ref.originID
            case let .notion(workspace, _):
                return ref.origin == "notion" && (ref.workspace.map { $0.lowercased() == workspace.lowercased() } ?? true)
                    && GestorDay.plain(item.originID) == GestorDay.plain(ref.originID)
            }
        }
        return matches.first { !$0.completed } ?? matches.first
    }

    /// The list as the column shows it (nil: no list). A task not loaded is a dimmed placeholder. An earlier day's list
    /// (none for today yet) keeps only its tasks still open and not moved to a later day, without placeholders.
    func todayColumn() -> TaskToday? {
        let key = RoutineDays.key(now(), calendar)
        guard let list = gestorToday, list.day <= key else { return nil }
        let carried = list.day < key
        var today = TaskToday()
        if carried { today.carriedFrom = list.day }
        for item in list.items {
            if let task = gestorTask(item.task) {
                guard !today.order.contains(task.id) else { continue }
                if carried, task.completed || (task.due?.date).map({ $0 > key }) == true { continue }
                today.order.append(task.id)
                if let minutes = item.estimateMinutes { today.estimates[task.id] = minutes }
            } else if !carried {
                let id = "gestor:" + item.task.key
                let origin: TaskOrigin = item.task.origin == "todoist" ? .todoist : item.task.origin == "reminders" ? .reminders
                    : .notion(workspace: item.task.workspace ?? "", database: "")
                today.order.append(id)
                today.missing.append(TaskItem(id: id, origin: origin, originID: item.task.originID, title: item.title,
                                              estimateMinutes: item.estimateMinutes, version: ""))
            }
        }
        return today
    }

    /// Minutes still pending in the list: each open task's estimate (the list's, else the task's).
    func todayPendingMinutes(_ today: TaskToday) -> Int {
        today.order.reduce(0) { total, id in
            if let item = tasks.item(id: id) {
                guard !item.completed else { return total }
                return total + (today.estimates[id] ?? item.estimateMinutes ?? 0)
            }
            return total + (today.missing.first { $0.id == id }?.estimateMinutes ?? 0)
        }
    }
}
