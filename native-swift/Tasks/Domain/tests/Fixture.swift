import Foundation
import TasksDomain

final class Checks {
    var values: [[String: Any]] = []
    func check(_ name: String, _ result: @autoclosure () throws -> Bool) throws {
        advanced(); let value = try result(); values.append(["name": name, "passed": value])
        if !value { throw NSError(domain: name, code: 1) }
    }
}

/// In-memory origin with the measured Todoist semantics: an operation id applied twice is applied once.
final class FakeSource: TaskSource {
    var cursorKey = "fake", origin = TaskOrigin.todoist
    var remote: [String: TaskItem] = [:]
    var changedAt: [String: Int] = [:]
    var deleted: [(String, Int)] = []
    var counter = 0, prefix = "r"
    var appliedOps: [String: String] = [:]
    var log: [String] = []
    var applyCalls = 0
    /// Thrown before the server applies anything.
    var applyErrors: [TaskSourceError] = []
    /// Thrown after the server applied the write (lost response).
    var lostResponses: [TaskSourceError] = []
    var readErrors: [TaskSourceError] = []
    /// Runs between the engine's read and its write (an edit on the phone).
    var beforeApply: (() -> Void)?
    /// Accepts estimate writes without storing them (Todoist durations on this account, measured live).
    var ignoreEstimates = false
    /// Todoist semantics by default; false models Notion, where a second create with the same id is a second copy.
    var idempotentCreates = true
    var doubtsCreates = false

    func handles(_ origin: TaskOrigin) -> Bool { origin == self.origin }

    func seed(_ id: String, title: String, due: TaskDue? = nil, labels: [String] = [], completed: Bool = false) {
        remote[id] = TaskItem(origin: .todoist, originID: id, title: title, labels: labels, due: due, completed: completed, version: "")
        touch(id)
    }

    func touch(_ id: String) { counter += 1; remote[id]?.version = "v\(counter)"; changedAt[id] = counter }
    func edit(_ id: String, _ change: (inout TaskItem) -> Void) { change(&remote[id]!); touch(id) }
    func delete(_ id: String) { remote[id] = nil; counter += 1; deleted.append((id, counter)) }

    func pull(cursor: String?) async throws -> TaskPull {
        let since = Int(cursor ?? "") ?? 0
        return TaskPull(items: remote.values.filter { changedAt[$0.originID]! > since }.sorted { $0.originID < $1.originID },
                        removed: deleted.filter { $0.1 > since }.map(\.0), cursor: String(counter))
    }

    func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem? {
        if !readErrors.isEmpty { throw readErrors.removeFirst() }
        return remote[originID]
    }

    func apply(_ write: TaskSourceWrite) async throws -> String? {
        applyCalls += 1
        if !applyErrors.isEmpty { throw applyErrors.removeFirst() }
        beforeApply?(); beforeApply = nil
        var result: String? = nil
        if let done = appliedOps[write.operationID], idempotentCreates || write.originID != nil {
            result = done
        } else if case let .create(title, due, _, parent, place, link, _) = write.change {
            let id = "\(prefix)\(remote.count + deleted.count + 1)"
            remote[id] = TaskItem(origin: origin, originID: id, title: title, due: due, parentOriginID: write.parentOriginID ?? parent, version: "")
            remote[id]!.placeID = place; remote[id]!.notes = link
            touch(id); appliedOps[write.operationID] = id; result = id
            log.append("create:\(title)")
        } else if case let .restore(copy) = write.change {
            let id = "r\(remote.count + deleted.count + 1)"
            var item = copy; item.id = ""; item.originID = id; remote[id] = item
            touch(id); appliedOps[write.operationID] = id; result = id
            log.append("restore:\(copy.title)")
        } else {
            guard let id = write.originID, remote[id] != nil else { throw TaskSourceError.rejected(status: 404, message: "not found") }
            switch write.change {
            // Todoist takes one that repeats to its next date instead of closing it.
            case .complete:
                if remote[id]!.repeats == nil { remote[id]!.completed = true }
                else { remote[id]!.due = remote[id]!.due.flatMap { nextDay($0) } }
            case .uncomplete: remote[id]!.completed = false
            case let .setDue(due): remote[id]!.due = due
            case let .setTitle(title): remote[id]!.title = title
            case let .setEstimate(minutes): if !ignoreEstimates { remote[id]!.estimateMinutes = minutes }
            case let .setPriority(value): remote[id]!.priority = value
            case let .setLabel(label, add):
                remote[id]!.labels.removeAll { $0 == label }; if add { remote[id]!.labels.append(label) }
            case let .setStatus(status): remote[id]!.status = status
            case .take, .leave, .move: remote[id] = write.change.applied(to: remote[id]!)
            // …and with it, all that hangs from it.
            case .delete:
                var gone = [id]
                while let next = gone.popLast() { gone += remote.values.filter { $0.parentOriginID == next }.map(\.originID); delete(next) }
            case .create, .restore: break
            }
            touch(id); appliedOps[write.operationID] = id
            log.append("\(id):\(write.change)")
        }
        if !lostResponses.isEmpty {
            let error = lostResponses.removeFirst()
            // Notion only leaves a create in doubt: a page that is there is read again.
            if doubtsCreates, write.originID == nil, case .network = error { throw TaskSourceError.uncertain("500") }
            throw error
        }
        return result
    }

    private func nextDay(_ due: TaskDue) -> TaskDue? {
        let parts = due.date.split(separator: "-").compactMap { Int($0) }
        return TaskDue(date: String(format: "%04d-%02d-%02d", parts[0], parts[1], parts[2] + 1), time: due.time)
    }

    func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws {
        log.append("discard:\(originID)"); delete(originID)
    }

    var findError: TaskSourceError?
    func find(operationID: String, origin: TaskOrigin, since: Date) async throws -> TaskItem? {
        if let findError { throw findError }
        return appliedOps[operationID].flatMap { remote[$0] }
    }
}

final class Harness {
    let directory: URL
    let source = FakeSource()
    /// A Notion board beside it, only where a check asks for it.
    var board: FakeSource?
    var now = Harness.date("2026-11-08T10:00:00Z")
    var delays: [TimeInterval] = []
    /// Runs during a retry wait (an edit on the phone between two attempts).
    var onSleep: (() -> Void)?
    var engine: TaskSyncEngine!
    static var calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

    init(_ root: URL, _ name: String) throws {
        directory = root.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: directory)
        engine = try restart()
    }

    /// A new engine over the same directory, as after quitting the app.
    func restart() throws -> TaskSyncEngine {
        let store = TaskStore(directory: directory); try store.load()
        engine = TaskSyncEngine(store: store, sources: [source] + [board].compactMap { $0 }, now: { [unowned self] in now }, calendar: Harness.calendar,
                                sleep: { [unowned self] in delays.append($0); onSleep?() })
        return engine
    }

    func local(_ originID: String) -> TaskItem { engine.store.items.first { $0.originID == originID }! }

    static func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
}
