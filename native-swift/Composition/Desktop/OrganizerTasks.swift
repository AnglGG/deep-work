import Foundation
import TasksDomain
import TasksUI

/// Runs the task engine one operation at a time, off the main thread (the engine reads files and the network),
/// and publishes a snapshot on the main thread after each operation. The UI reads only the snapshot.
@MainActor final class OrganizerTasks {
    private var engine: TaskSyncEngine
    private var tail: Task<Void, Never>?
    private(set) var items: [TaskItem] = []
    private var byID: [String: Int] = [:]
    private enum SourceKey: Hashable { case todoist(String), notion(String), reminders(String) }
    private var bySource: [SourceKey: [Int]]?

    // Build only for day lists. Duplicates retain their order for workspace and completion matching.
    func candidates(for ref: GestorDay.TaskRef) -> [TaskItem] {
        if bySource == nil {
            bySource = Dictionary(grouping: items.indices) { index in
                let item = items[index]
                switch item.origin {
                case .todoist: return SourceKey.todoist(item.originID)
                case .reminders: return SourceKey.reminders(item.originID)
                case .notion: return SourceKey.notion(GestorDay.plain(item.originID))
                }
            }
        }
        let key: SourceKey = ref.origin == "todoist" ? .todoist(ref.originID)
            : ref.origin == "reminders" ? .reminders(ref.originID) : .notion(GestorDay.plain(ref.originID))
        return (bySource?[key] ?? []).map { items[$0] }
    }
    private(set) var units: [TaskWriteUnit] = []
    private(set) var sourceErrors: [String: String] = [:]
    private(set) var persistError: String?
    private(set) var loadError: String?
    private(set) var refreshedAt: Date?
    private var loaded = false
    var onChange: () -> Void = {}

    init(engine: TaskSyncEngine) { self.engine = engine }
    var store: TaskStore { engine.store }

    /// Swaps the engine (same store) once origins are configured; later operations still wait for earlier ones.
    func replace(_ engine: TaskSyncEngine) { self.engine = engine }

    /// Appends `work` after every earlier operation; resolves after the snapshot is published.
    @discardableResult
    func run<T>(_ work: @escaping (TaskSyncEngine) async -> T) async -> T {
        let previous = tail, engine = self.engine, needsLoad = !loaded
        loaded = true
        let operation = Task { () -> (T, String?) in
            await previous?.value
            let error = needsLoad ? await Self.load(engine) : nil
            return (await Self.perform(engine, work), error)
        }
        tail = Task { _ = await operation.value }
        let (result, error) = await operation.value
        if needsLoad { loadError = error }
        publish()
        return result
    }

    nonisolated private static func load(_ engine: TaskSyncEngine) async -> String? {
        do { try engine.store.load(); return nil } catch { return String(describing: error) }
    }
    /// The description of a task, read beside the queue (Notion page body on demand); it changes no state.
    func notes(_ item: TaskItem) async -> String? { await Self.notes(engine, item) }
    nonisolated private static func notes(_ engine: TaskSyncEngine, _ item: TaskItem) async -> String? { await engine.notes(for: item) }
    nonisolated private static func perform<T>(_ engine: TaskSyncEngine, _ work: (TaskSyncEngine) async -> T) async -> T { await work(engine) }

    private func publish() {
        items = engine.store.items; units = engine.store.units
        bySource = nil
        byID.removeAll(keepingCapacity: true)
        for i in items.indices where byID[items[i].id] == nil { byID[items[i].id] = i }
        sourceErrors = engine.sourceErrors; persistError = engine.persistError
        onChange()
    }

    func refresh(now: Date) async {
        await run { engine in await engine.refresh(); await engine.resume() }
        refreshedAt = now
        onChange()
    }

    func confirm(_ unit: TaskWriteUnit) async -> TaskWriteUnit? {
        await run { engine in await engine.confirm(units: [unit]).first }
    }

    func undo(unitID: String) async -> TaskWriteUnit? { await run { engine in await engine.undo(unitID: unitID) } }

    func item(id: String) -> TaskItem? { byID[id].map { items[$0] } }

    /// Per-task row state from units confirmed since `since` or still pending; applied writes show nothing.
    func rowStates(since: Date) -> [String: TaskRowState] {
        var states: [String: TaskRowState] = [:]
        for unit in units where unit.status.isPending || (unit.confirmedAt ?? .distantPast) >= since {
            for write in unit.writes {
                let origin = item(id: write.taskID).map(OrganizerText.source) ?? "el origen"
                if unit.status == .undoConflict { states[write.taskID] = .undoRefused; continue }
                switch write.state {
                case .pending where write.undo == nil: states[write.taskID] = .pending
                case .uncertain: states[write.taskID] = .pending
                case .conflict: states[write.taskID] = .conflict
                case let .failed(reason): states[write.taskID] = .failed(reason == "deleted" ? "Ya no existe en \(origin)." : "No se guardó en \(origin).")
                case .expired: states[write.taskID] = .failed("La hora ya pasó; no se envió.")
                default: break
                }
            }
        }
        return states
    }
}
