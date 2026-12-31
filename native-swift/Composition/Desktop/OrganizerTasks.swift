import Foundation
import TasksDomain
import TasksUI

/// Where the engine works: off the main thread, and never two things at once. While one waits for the network another goes on.
@globalActor actor TaskLane { static let shared = TaskLane() }

/// Runs the task engine one operation at a time for each source, off the main thread (the engine reads files and the network),
/// and publishes a snapshot on the main thread after each operation. The UI reads only the snapshot.
@MainActor final class OrganizerTasks {
    private var engine: TaskSyncEngine
    /// The last one asked of each source: Notion not answering does not hold what is for Todoist.
    private var tails: [String: Task<Void, Never>] = [:]
    /// What was asked for before the origins were known goes before everything.
    private var gate: Task<Void, Never>?
    /// His tasks, and only his: everything that lists, counts, plans or sends tasks reads these.
    private(set) var items: [TaskItem] = []
    /// Nobody's, open, of the boards he shares («Sin asignar»). Kept apart here, the only place that knows of them all.
    private(set) var free: [TaskItem] = []
    func freeItem(id: String) -> TaskItem? { free.first { $0.id == id } }
    /// As the lists left it, his or not.
    func known(id: String) -> TaskItem? { item(id: id) ?? freeItem(id: id) ?? read.first { $0.id == id } }
    private var byID: [String: Int] = [:]
    private enum SourceKey: Hashable { case todoist(String), notion(String), reminders(String) }
    private var bySource: [SourceKey: [Int]]?
    /// What every render needs of these items and only changes with them: worked out once per snapshot.
    private var known = Known()
    private struct Known {
        var deadlines: Set<String>?, work: [TaskItem]?, memos: (day: Date, list: [TaskMemo])?, projects: (catalog: ProjectCatalog, of: [String: String])?
    }
    /// The deliveries («Entrega»): marks of their day, never work of the list.
    var deadlines: Set<String> {
        if let known = known.deadlines { return known }
        let value = Set(items.filter(OrganizerDeadlines.isDeadline).map(\.id)); known.deadlines = value; return value
    }
    var work: [TaskItem] {
        if let known = known.work { return known }
        let deadlines = deadlines, value = items.filter { !deadlines.contains($0.id) }; known.work = value; return value
    }
    func memos(_ now: Date, _ calendar: Calendar) -> [TaskMemo] {
        let day = calendar.startOfDay(for: now)
        if let known = known.memos, known.day == day { return known.list }
        let value = TaskMemo.upcoming(items, deliveries: deadlines, today: now, calendar: calendar); known.memos = (day, value); return value
    }
    func projects(_ catalog: ProjectCatalog) -> [String: String] {
        if let known = known.projects, known.catalog == catalog { return known.of }
        let value = catalog.assignments(items + free); known.projects = (catalog, value); return value
    }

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
    /// The sources never read (their `cursorKey`); nil: which there are is not known yet and nothing was ever read.
    private var unread: [String]?
    /// The sources that could not be read, now or ever; nil while they still may answer.
    var missing: [String]? {
        if unread == [] || (refreshedAt != nil && sourceErrors.isEmpty) { return [] }
        return refreshedAt == nil ? nil : unread
    }
    var onChange: () -> Void = {}

    init(engine: TaskSyncEngine) { self.engine = engine }
    var store: TaskStore { engine.store }

    /// The tasks of the last launch, before the window shows: nothing of it waits for the keychain or the network.
    func loadSaved() {
        guard !loaded else { return }
        loaded = true
        do { try engine.store.load() } catch { loadError = String(describing: error) }
        takeUp(); found = Set((kept.follows ?? []).map(\.unit.id))
        watch(engine.store.units.filter(\.status.isPending).map(\.id))
        // Recover prior creates rejected solely because Notion lacked «Deep Work id» (without remote originID),
        // deduplicated by (origin, title) and never re-surfacing ones Ángel already dismissed.
        let dismissed = Set(kept.dismissed ?? [])
        var seenMissing = Set<String>(), recoverable: [String] = []
        for unit in engine.store.units.reversed() where !dismissed.contains(unit.id) && Self.isMissingDeepWorkIDCreate(unit) {
            let key = Self.dedupKey(unit)
            if seenMissing.insert(key).inserted { recoverable.append(unit.id) }
        }
        watch(recoverable.reversed())
        publish()
    }

    // MARK: On disk before it shows

    /// What Ángel has done and the engine has not taken yet: with an origin that does not answer it can be minutes, and the app may be closed before.
    /// The engine writes its own file off the main thread, so this is another. `undos`: what he has taken back, by the unit's id.
    /// `follows`: days that go with a block once Google takes it. `open`: what was left to its list with nobody waiting for the answer.
    struct RetryMeta: Codable, Equatable { var priority: Int?, minutes: Int? }
    private struct Kept: Codable {
        var units: [TaskWriteUnit] = [], undos: [String] = [], follows: [Follow]?, open: [String]?
        var retry: [String: RetryMeta]?, dismissed: [String]?
        var isEmpty: Bool {
            units.isEmpty && undos.isEmpty && follows?.isEmpty != false && open?.isEmpty != false
                && retry?.isEmpty != false && dismissed?.isEmpty != false
        }
    }
    /// The day of a task whose block has been taken to another one: it is asked for when Google has the block there.
    struct Follow: Codable { var event: String, start: String, from: String, unit: TaskWriteUnit }
    private var kept = Kept()
    private var keptURL: URL { engine.store.fileURL.deletingLastPathComponent().appendingPathComponent("tasks-en-camino.json") }
    /// Before anything of it is drawn. Kept twice, it is one.
    func keep(_ units: [TaskWriteUnit]) {
        loadSaved()
        if holding { engine.record(units); watch(units.map(\.id)); return }
        let new = units.filter { unit in !kept.units.contains { $0.id == unit.id } }
        guard !new.isEmpty else { return }
        kept.units += new; saveKept()
        draw()
    }
    func keep(undo unit: String) {
        loadSaved()
        guard !holding, !kept.undos.contains(unit) else { return }
        kept.undos.append(unit); saveKept()
        draw()
    }
    /// The engine has them, or they will not be made after all.
    func forget(_ units: [String] = [], undo: String? = nil) {
        guard kept.units.contains(where: { units.contains($0.id) }) || undo.map(kept.undos.contains) == true else { return }
        kept.units.removeAll { units.contains($0.id) }; kept.undos.removeAll { $0 == undo }; saveKept()
    }
    private var keptError: String?
    private func saveKept() {
        do {
            if kept.isEmpty { if FileManager.default.fileExists(atPath: keptURL.path) { try FileManager.default.removeItem(at: keptURL) } }
            else {
                try FileManager.default.createDirectory(at: keptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(kept).write(to: keptURL, options: .atomic)
            }
            keptError = nil
        } catch { keptError = String(describing: error); persistError = keptError }
    }
    /// The app was closed in between: the changes go on from here, in the order they were made. One taken back before the engine had it never was.
    private func takeUp() {
        guard let data = try? Data(contentsOf: keptURL) else { return }
        let read = try? JSONDecoder().decode(Kept.self, from: data)
        if loadError != nil || read == nil {
            do { try FileManager.default.copyItem(at: keptURL, to: keptURL.deletingPathExtension().appendingPathExtension("ilegible-\(Int(Date().timeIntervalSince1970 * 1000)).json")) } catch { return }
        }
        guard var left = read else { try? FileManager.default.removeItem(at: keptURL); return }
        // The tasks themselves could not be read: read again they are others, and only what makes a new one still says what it is about.
        if loadError != nil {
            let made = Set(left.units.flatMap(\.writes).compactMap { write -> String? in if case .create = write.change { write.taskID } else { nil } })
            left.units.removeAll { !$0.writes.allSatisfy { made.contains($0.taskID) } }
        }
        kept = left
        let known = Set(engine.store.units.map(\.id)), new = left.units.filter { !known.contains($0.id) && !left.undos.contains($0.id) }
        if !new.isEmpty { engine.record(new) }
        // Of what may have left, its origin has to be asked: with the first reading, the last one first.
        owed = left.undos.filter { known.contains($0) && engine.withdraw(unitID: $0) == nil }
        guard engine.persistError == nil else { return }
        kept.units = []; kept.undos = owed
        saveKept()
    }
    private var owed: [String] = []

    /// With the block's own change, before it leaves.
    func keep(_ follow: Follow) { loadSaved(); if orphans.contains(where: { $0.event == follow.event }) { found.insert(follow.unit.id) }; kept.follows = (kept.follows ?? []) + [follow]; saveKept() }
    /// It is asked for by now, or the block did not go. Not of one that goes on a trip of before the app was closed: they end together.
    func forget(follow unit: String?, trip: Bool = false) {
        guard let unit, trip || !found.contains(unit), kept.follows?.contains(where: { $0.unit.id == unit }) == true else { return }
        kept.follows!.removeAll { $0.unit.id == unit }; found.remove(unit); saveKept()
    }
    /// Those of before the app was closed: nobody waits for Google's answer to go on with them.
    private var found = Set<String>()
    /// Where a task that goes with its block will be once Google has answered all that was asked of it.
    func bound(_ task: String) -> String? {
        kept.follows?.last { $0.unit.writes.contains { $0.taskID == task } }.flatMap { $0.unit.writes.lazy.compactMap { if case let .setDue(day) = $0.change { day?.date } else { nil } }.first }
    }
    var orphans: [Follow] { found.isEmpty ? [] : (kept.follows ?? []).filter { found.contains($0.unit.id) } }

    /// Preserves follow-up priority/estimate across an immediate create rejection so «Reintentar» keeps them.
    func rememberRetry(_ unitID: String, priority: Int?, minutes: Int?) {
        guard priority != nil || minutes != nil else { return }
        var map = kept.retry ?? [:]
        map[unitID] = RetryMeta(priority: priority, minutes: minutes)
        kept.retry = map; saveKept()
    }
    func retryMeta(for unitID: String) -> RetryMeta? { kept.retry?[unitID] }

    /// Left to their list: whoever asked has been told that they wait. An order of the iPhone or of Claude («…/0») says its own.
    func watch(_ units: [String]) {
        let new = units.filter { !$0.contains("/") && kept.open?.contains($0) != true }
        guard !new.isEmpty else { return }
        kept.open = (kept.open ?? []) + new; saveKept()
    }
    /// What a list refused with nobody waiting for its answer any more, and every new task of his it did not take. On disk until he has read it.
    var refused: [TaskWriteUnit] { kept.open.map { open in units.filter { open.contains($0.id) && Self.no($0) } } ?? [] }
    func heard(_ unit: String) {
        let changedOpen = kept.open?.contains(unit) == true
        let changedRetry = kept.retry?.removeValue(forKey: unit) != nil
        var changedDismissed = false
        if let found = units.first(where: { $0.id == unit }), Self.isMissingDeepWorkIDCreate(found) {
            let key = Self.dedupKey(found)
            let related = units.filter { Self.isMissingDeepWorkIDCreate($0) && Self.dedupKey($0) == key }.map(\.id)
            var list = kept.dismissed ?? []
            for id in related where !list.contains(id) { list.append(id); changedDismissed = true }
            if list.count > 50 { list.removeFirst(list.count - 50) }
            if changedDismissed { kept.dismissed = list }
        }
        guard changedOpen || changedRetry || changedDismissed else { return }
        kept.open?.removeAll { $0 == unit }
        if kept.retry?.isEmpty == true { kept.retry = nil }
        saveKept()
    }
    /// Whether `unit` is a Notion create rejected specifically because «Deep Work id» was missing, with no remote page created.
    static func isMissingDeepWorkIDCreate(_ unit: TaskWriteUnit) -> Bool {
        unit.writes.contains { write in
            guard case let .create(_, _, origin, _, _, _, _) = write.change, case .notion = origin,
                  write.originID == nil, case let .failed(reason) = write.state else { return false }
            let lower = reason.lowercased()
            return lower.contains("is not a property that exists") && lower.contains("deep work id")
        }
    }
    private static func dedupKey(_ unit: TaskWriteUnit) -> String {
        for write in unit.writes {
            if case let .create(title, _, origin, _, place, _, _) = write.change { return "\(origin)|\(title)|\(place ?? "")" }
        }
        return unit.id
    }
    /// Not what is as he asked, though somebody else did it: done, or gone.
    private static func no(_ unit: TaskWriteUnit) -> Bool { [.failed, .expired, .conflict, .unconfirmed].contains(unit.status) && !unit.writes.allSatisfy(OrganizerSync.asAsked) }
    private func settleOpen() {
        guard let open = kept.open, !open.isEmpty else { return }
        let still = open.filter { id in units.contains { $0.id == id && ($0.status.isPending || $0.status == .uncertain || Self.no($0)) } }
        var changed = still != open
        if changed { kept.open = still }
        if var retry = kept.retry {
            let keepIDs = Set(still)
            let filtered = retry.filter { keepIDs.contains($0.key) }
            if filtered.count != retry.count { kept.retry = filtered.isEmpty ? nil : filtered; changed = true }
        }
        if changed { saveKept() }
    }

    /// Until the origins are known reads wait their turn, and a change is what it is with no connection: on disk at once,
    /// pending, and sent by the first refresh.
    var waitsForOrigins: Bool { holding }
    private var holding = false, release: CheckedContinuation<Void, Never>?
    func hold() {
        holding = true
        gate = Task { await withCheckedContinuation { if holding { release = $0 } else { $0.resume() } } }
    }
    /// Swaps the engine (same store) once origins are configured; later operations still wait for earlier ones.
    func replace(_ engine: TaskSyncEngine) { self.engine = engine; holding = false; release?.resume(); release = nil }

    /// The sources `origin` is of, for `run`; nil: all of them.
    private func lanes(of origin: TaskOrigin?) -> Set<String>? { origin.flatMap(engine.lane).map { [$0] } }
    private func lanes(of unit: TaskWriteUnit) -> Set<String>? {
        let moves = (moving + kept.units).flatMap(\.writes).filter { if case .move = $0.change { true } else { false } }
        let all = unit.writes.flatMap { write -> [String?] in
            if case let .create(_, _, origin, _, _, _, _) = write.change { return [engine.lane(of: origin)] }
            // Where it is by now, not where it is drawn: one that goes to another list has to do with both until it is there.
            let home = read.first { $0.id == write.taskID }?.origin ?? item(id: write.taskID)?.origin ?? write.sentFrom?.origin ?? made(write.taskID)
            let ways = ([write] + moves.filter { $0.taskID == write.taskID }).flatMap { one -> [TaskOrigin] in
                guard case let .move(to, _) = one.change else { return [] }
                return [to] + (one.sentFrom.map { [$0.origin] } ?? [])
            }
            return [home.flatMap(engine.lane)] + ways.map(engine.lane)
        }
        return all.contains(nil) || all.isEmpty ? nil : Set(all.compactMap { $0 })
    }
    func origin(unit id: String) -> TaskOrigin? {
        unit(id)?.writes.lazy.compactMap { write in if case let .create(_, _, origin, _, _, _, _) = write.change { origin } else { self.item(id: write.taskID)?.origin ?? write.sentFrom?.origin } }.first
    }
    /// Where a task not seen by now was asked for: taken back, or refused.
    private func made(_ task: String) -> TaskOrigin? {
        (units + awaited + kept.units).lazy.flatMap(\.writes).compactMap { write in if write.taskID == task, case let .create(_, _, origin, _, _, _, _) = write.change { origin } else { nil } }.first
    }
    private func unit(_ id: String) -> TaskWriteUnit? { units.first { $0.id == id } ?? (awaited + kept.units).first { $0.id == id } }

    /// Appends `work` after every earlier operation of those sources; resolves after the snapshot is published.
    @discardableResult
    func run<T>(on lanes: Set<String>? = nil, settling unit: String? = nil, _ work: @escaping @TaskLane (TaskSyncEngine) async -> T) async -> T {
        loadSaved()
        // «»: there may be none yet.
        let lanes = lanes ?? Set(engine.lanes + [""]), previous = lanes.compactMap { tails[$0] } + [gate].compactMap { $0 }, turn = UUID()
        let operation = Task { () -> (T, TaskSyncEngine.Photo) in
            for one in previous { await one.value }
            began[turn] = (lanes, Date()); defer { began[turn] = nil }
            return await Self.perform(engine, work)
        }
        let over = Task { _ = await operation.value }
        if holding { gate = over } else { for lane in lanes { tails[lane] = over } }
        let (result, photo) = await operation.value
        if let unit {
            awaited.removeAll { $0.id == unit }
            if photo.units.contains(where: { $0.id == unit && ($0.status.isPending || $0.status == .uncertain) }) { watch([unit]) }
            if photo.persistError == nil { forget([unit]) }
        }
        publish(photo)
        return result
    }

    /// The description of a task, read beside the queue (Notion page body on demand); it changes no state.
    func notes(_ item: TaskItem) async -> String? {
        if holding { await gate?.value }
        return await Self.notes(engine, item)
    }
    nonisolated private static func notes(_ engine: TaskSyncEngine, _ item: TaskItem) async -> String? { await engine.notes(for: item) }
    @TaskLane private static func perform<T>(_ engine: TaskSyncEngine, _ work: @TaskLane (TaskSyncEngine) async -> T) async -> (T, TaskSyncEngine.Photo) {
        let result = await work(engine); return (result, engine.photo())
    }

    /// Only with nothing going on in the engine.
    private func publish() { publish(engine.photo()) }
    private var shown = 0, engineError: String?
    private func publish(_ photo: TaskSyncEngine.Photo) {
        // Two sources may end at once, and the older photo arrive last.
        if photo.number > shown {
            shown = photo.number; units = photo.units; read = photo.items; settleOpen()
            unread = holding && photo.blank ? nil : photo.unread; sourceErrors = photo.sourceErrors; engineError = photo.persistError; persistError = engineError ?? keptError
        }
        draw()
        onChange()
    }
    /// As the engine left them the last time: while it works they are its own, on another thread.
    private var read: [TaskItem] = []
    private func draw() {
        // Those asked for that still wait for their turn count too; the ones taken back no longer do.
        let later = kept.units.filter { one in !units.contains { $0.id == one.id } && !awaited.contains { $0.id == one.id } }
        // Nor does what they made, also once it is in its list and has to be taken away from there.
        let gone = Set(units.filter { kept.undos.contains($0.id) }.flatMap(\.writes).compactMap { write -> String? in if case .create = write.change { write.taskID } else { nil } })
        var all = Self.showing(gone.isEmpty ? read : read.filter { !gone.contains($0.id) }, (units.filter { $0.status.isPending } + awaited + later).filter { !kept.undos.contains($0.id) })
        // Given back: it leaves his list with the gesture, not when its board answers.
        let left = Set(units.flatMap { unit in unit.writes.filter { $0.change == .take && $0.state == .applied && ($0.undo == .pending || $0.undo == nil && kept.undos.contains(unit.id)) } }.map(\.taskID))
        if !left.isEmpty { for index in all.indices where left.contains(all[index].id) { all[index].claim = .free } }
        items = all.contains { $0.claim != nil } ? all.filter { $0.claim == nil } : all
        free = all.filter { $0.claim == .free && !$0.completed }
        index()
    }
    private func index() {
        bySource = nil; known = Known()
        byID.removeAll(keepingCapacity: true)
        for i in items.indices where byID[items[i].id] == nil { byID[items[i].id] = i }
    }

    /// Units confirmed here whose origin has not answered yet.
    private var awaited: [TaskWriteUnit] = []
    /// Those on their way: the ones recorded and the ones leaving at this very moment, which are not in `units` yet.
    var moving: [TaskWriteUnit] { units.filter { $0.status.isPending || $0.status == .uncertain } + awaited.filter { one in !units.contains { $0.id == one.id } } }
    /// The last time it was done from here, when it repeats: it is open again, on its next date.
    func wentOn(_ id: String) -> TaskWriteUnit? {
        guard let item = item(id: id), !item.completed, item.repeats != nil else { return nil }
        // Closed for good since and opened again, or no longer repeating: what counts is the last thing done with it.
        let last = units.last { unit in unit.writes.contains { $0.taskID == id && $0.state == .applied && [.complete, .uncomplete].contains($0.change) } }
        return last?.movedOn(id) == true ? last : nil
    }
    /// Until those of that task have their answer, or wait for the origin: then `units` has them all.
    func landed(_ task: String) async { while let one = awaited.first(where: { $0.writes.contains { $0.taskID == task } }) { await run(on: lanes(of: one)) { _ in } } }
    /// When what the engine does now for each source began: behind it wait all the others of that source.
    private var began: [UUID: (lanes: Set<String>, at: Date)] = [:]
    /// An origin took it and does not answer: whoever has other things to do goes on with them. nil: any of them.
    func stuck(for patience: TimeInterval, on origin: TaskOrigin? = nil) -> Bool { stuck(patience, lanes(of: origin)) }
    /// The origins of that change, to ask whether they are stuck; nil: it is not known.
    func stuck(for patience: TimeInterval, unit id: String) -> Bool { stuck(patience, unit(id).flatMap(lanes)) }
    private func stuck(_ patience: TimeInterval, _ lanes: Set<String>?) -> Bool {
        began.values.contains { going in Date().timeIntervalSince(going.at) > patience && lanes.map { !$0.isDisjoint(with: going.lanes) } != false }
    }
    /// `items` with what is on its way already in them: a date, a title or a new task shows in the next frame, not when Todoist
    /// or Notion answer, and stays while there is no connection (its row says «Pendiente de guardar»). If
    /// the origin refuses, the snapshot that follows is the truth again and the row says why.
    /// Completing keeps its own cue (the circle fills at once and the row leaves when it is done).
    static func showing(_ items: [TaskItem], _ units: [TaskWriteUnit]) -> [TaskItem] {
        guard !units.isEmpty else { return items }
        var items = items
        for write in units.flatMap(\.writes) where write.state == .pending && write.undo == nil {
            if case let .create(title, due, origin, parent, _, _, repeats) = write.change {
                guard !items.contains(where: { $0.id == write.taskID }) else { continue }
                var item = TaskItem(id: write.taskID, origin: origin, originID: "", title: title, due: due, version: "")
                item.parentID = parent; item.repeats = repeats; items.append(item); continue
            }
            guard let index = items.firstIndex(where: { $0.id == write.taskID }) else { continue }
            switch write.change {
            case let .setDue(due): items[index].due = due
            case let .setTitle(title): items[index].title = title
            case let .setPriority(priority): items[index].priority = priority
            case let .setEstimate(minutes): items[index].estimateMinutes = minutes
            case .delete: items.remove(at: index)
            // Open again at once: were it still done, the next press would reopen it instead of completing it.
            case .uncomplete: items[index].completed = false
            case .take, .leave: items[index] = write.change.applied(to: items[index])
            case let .move(to, place):
                // Another task of that list says how it is called.
                let list = place.flatMap { place in items.first { $0.origin == to && ($0.placeID == place || $0.placeID?.hasPrefix(place + "/") == true) }?.project.components(separatedBy: " / ").first }
                if case .notion = to { items[index].project = place ?? ""; items[index].placeID = nil } else { items[index].project = list ?? ""; items[index].placeID = place }
                items[index].origin = to
            default: break
            }
        }
        return items
    }

    /// Each source on its own; one still being read is left alone.
    func refresh(now: Date) async {
        let lanes = engine.lanes.filter { !reading.contains($0) }
        guard !lanes.isEmpty else {
            if engine.lanes.isEmpty { await run { engine in await engine.refresh() }; refreshedAt = now; onChange() }
            return
        }
        reading.formUnion(lanes)
        await withTaskGroup(of: Void.self) { group in for lane in lanes { group.addTask { await self.refresh(lane, now) } } }
        // Those of two sources at once.
        if units.contains(where: { $0.status.isPending && self.lanes(of: $0)?.count ?? 0 > 1 }) { await run { engine in await engine.resume() } }
    }
    private var reading: Set<String> = [], answered: Set<String> = []
    private func refresh(_ lane: String, _ now: Date) async {
        defer { reading.remove(lane) }
        await run(on: [lane]) { engine in await engine.refresh(only: lane) }
        // Read: what was left to send goes now, and nobody waits for it to know what there is.
        answered.insert(lane)
        if refreshedAt != nil || answered.isSuperset(of: engine.lanes) { refreshedAt = now; onChange() }
        // Before sending anything: taken back while the app was closing.
        func here(_ unit: TaskWriteUnit) -> Bool { lanes(of: unit).map { $0.isSubset(of: [lane]) } ?? true }
        let back = owed.filter { id in unit(id).map(here) ?? true }; owed.removeAll(where: back.contains)
        for unit in back.reversed() { _ = await undo(unitID: unit) }
        if units.contains(where: { $0.status.isPending && here($0) }) { await run(on: [lane]) { engine in await engine.resume(in: [lane]) } }
    }

    func confirm(_ unit: TaskWriteUnit) async -> TaskWriteUnit? {
        if holding {
            loadSaved(); engine.record([unit]); publish()
            return units.first { $0.id == unit.id }
        }
        keep([unit])
        awaited.append(unit)
        draw(); onChange()
        return await run(on: lanes(of: unit), settling: unit.id) { engine in await engine.confirm(units: [unit]).first }
    }

    func undo(unitID: String) async -> TaskWriteUnit? {
        if holding, let unit = engine.withdraw(unitID: unitID) { publish(); return unit }
        keep(undo: unitID)
        let unit = await run(on: unit(unitID).flatMap(lanes)) { engine in await engine.undo(unitID: unitID) }
        // What could not be taken back is there again before anybody asks for it.
        if engineError == nil { forget(undo: unitID); draw(); onChange() }
        return unit
    }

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
                // Somebody else took it first: it is said with a notice, and there is no row to say it.
                case .conflict where write.change == .take: break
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

extension DesktopOrganizer {
    /// «Que no se te olvide»: near birthdays, deliveries and deadlines, at the end of the column.
    func columnMemos(_ now: Date) -> [TaskMemo] {
        tasks.memos(now, calendar)
    }
    /// What its circle says is where the last «done» of that task is, asked for from anywhere: on its way, waiting for its origin, or
    /// refused, now or when the connection came back, that may be another day. Taken back, or got there, it says nothing.
    func memoStates(_ memos: [TaskMemo]) -> [String: TaskMemoState] {
        guard !memos.isEmpty else { return [:] }
        return Dictionary(memos.compactMap { memo -> (String, TaskMemoState)? in
            if completing.contains(memo.id) { return (memo.id, .saving) }
            guard let unit = tasks.units.last(where: { $0.writes.contains { $0.taskID == memo.id && ($0.change == .complete || $0.change == .uncomplete) } }),
                  unit.writes.contains(where: { $0.taskID == memo.id && $0.change == .complete && $0.undo == nil }) else { return nil }
            switch unit.status {
            case .pending, .partial, .waiting, .uncertain: return (memo.id, .waiting)
            case .conflict, .expired, .failed, .unconfirmed:
                return tasks.item(id: memo.id).flatMap { Self.refusal(unit, source: OrganizerText.source($0)) }.map { (memo.id, .refused($0)) }
            case .applied, .undoing, .undone, .undoConflict, .undoBlocked: return nil
            }
        }, uniquingKeysWith: { a, _ in a })
    }
    /// One «done» at a time for each task, wherever it is pressed.
    func completeOnce(_ id: String) { if !completing.contains(id) { coalescingRenders { complete(id); render() } } }
}
