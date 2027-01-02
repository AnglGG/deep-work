import AppKit
@testable import DesktopComposition
import NativeApp
import Sessions
import CalendarDomain
import TasksDomain
import TasksUI
import RoutinesDomain
@testable import AppShell

/// Todoist-like origin in memory: answers reads and writes, records every write it receives.
final class TaskSourceFake: TaskSource {
    /// Whether what is made in it can come back by itself.
    var comesBack = false
    func repeats(_ origin: TaskOrigin) -> Bool { comesBack }
    /// Whether it has where to say «Algún día» and «Esperando».
    var labels = true
    func keepsLabel(_ label: String, _ origin: TaskOrigin) -> Bool { labels }
    let cursorKey: String, origin: TaskOrigin
    // The engine writes off the main thread while a check waits reading them.
    private let lock = NSLock()
    private var kept: (items: [String: TaskItem], writes: [TaskSourceWrite]) = ([:], [])
    var items: [String: TaskItem] { get { lock.withLock { kept.items } } set { lock.withLock { kept.items = newValue } } }
    var writes: [TaskSourceWrite] { get { lock.withLock { kept.writes } } set { lock.withLock { kept.writes = newValue } } }
    /// Takes the write and does not answer until it is taken out of here.
    private var held: Set<String> = []
    var silent: Set<String> { get { lock.withLock { held } } set { lock.withLock { held = newValue } } }
    var failPull = false, pulls = 0
    var rejected: Set<String> = []
    var offline: Set<String> = []
    private var created = 0
    /// A list with no room for a length, as Reminders: it takes the write and keeps nothing.
    var ignoresLength = false
    /// A Notion base without a property for the length: it refuses it.
    var refusesLength = false
    var refusesCreates = false
    /// Notion's way: a create without an answer is in doubt, and nobody sends it again. `.kept`: it had got there.
    enum Doubt { case lost, kept }
    var doubt: Doubt?
    var idempotentCreates: Bool { doubt == nil }
    init(origin: TaskOrigin = .todoist, key: String = "todoist", items: [TaskItem]) {
        self.origin = origin; cursorKey = key
        for item in items { self.items[item.originID] = item }
    }
    func handles(_ origin: TaskOrigin) -> Bool { origin == self.origin }
    func pull(cursor: String?) async throws -> TaskPull {
        pulls += 1
        if failPull || gone { throw TaskSourceError.network("offline") }
        return TaskPull(items: items.values.sorted { $0.originID < $1.originID }, cursor: "c", replacesAll: true)
    }
    func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem? { if gone { throw TaskSourceError.network("offline") }; return items[originID] }
    /// No write gets there, not even a create, though it can be read; `gone`: nothing at all, no network.
    var down = false, gone = false
    /// It takes the next write, and its answer never comes.
    var losesNext = false
    /// While down, nothing even leaves this Mac.
    var unsent = false
    /// Seconds each write takes to answer.
    var delay = 0.0
    func apply(_ write: TaskSourceWrite) async throws -> String? {
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        if down || gone { throw unsent ? TaskSourceError.unsent("offline") : TaskSourceError.network("offline") }
        writes.append(write)
        if let doubt, case .create = write.change {
            if doubt == .kept { let id = try make(write); lock.withLock { answered[write.operationID] = id } }
            throw TaskSourceError.uncertain("500")
        }
        while let id = write.originID, silent.contains(id) { try await Task.sleep(nanoseconds: 2_000_000) }
        // Todoist answers a command id it has already seen with what it answered then, and makes nothing.
        if let id = write.originID, offline.contains(id) || rejected.contains(id) {} else if let done = lock.withLock({ answered[write.operationID] }) { return done }
        let id = try make(write)
        if losesNext { losesNext = false; throw TaskSourceError.network("lost") }
        if let id { lock.withLock { answered[write.operationID] = id } }
        return id
    }
    private var answered: [String: String] = [:]
    private func make(_ write: TaskSourceWrite) throws -> String? {
        if let id = write.originID, offline.contains(id) { throw TaskSourceError.network("offline") }
        if let id = write.originID, rejected.contains(id) { throw TaskSourceError.rejected(status: 403, message: "forbidden") }
        if case let .create(title, due, origin, _, place, link, _) = write.change {
            if refusesCreates { throw TaskSourceError.rejected(status: 400, message: "no") }
            created += 1
            let id = "new-\(created)"
            items[id] = TaskItem(origin: origin, originID: id, title: title, due: due, version: "v1")
            if origin == .reminders { items[id]?.repeats = place }
            items[id]?.notes = link
            if case .notion = origin { items[id]?.project = place ?? "" } else { items[id]?.placeID = place }
            return id
        }
        if case let .restore(copy) = write.change {
            created += 1
            let id = "new-\(created)"
            var item = copy; item.id = ""; item.originID = id; item.version = "v1"
            items[id] = item
            return id
        }
        if case .delete = write.change, let id = write.originID, items[id] != nil { items[id] = nil; return nil }
        guard let id = write.originID, var item = items[id] else { throw TaskSourceError.rejected(status: 404, message: "deleted") }
        switch write.change {
        // As Todoist: one that repeats moves to its next date and stays open.
        case .complete:
            if item.repeats == nil || origin == .reminders { item.completed = true }
            else { item.due = item.due.flatMap { RoutineDays.date($0.date, .current) }.map { TaskDue(date: RoutineDays.key($0.addingTimeInterval(36 * 3600), .current)) } }
        case .uncomplete: item.completed = false
        case let .setDue(due): item.due = due
        case let .setTitle(title): item.title = title
        case let .setEstimate(minutes):
            if ignoresLength { return nil }
            if refusesLength { throw TaskSourceError.rejected(status: 400, message: "length") }
            item.estimateMinutes = minutes
        case let .setPriority(value): item.priority = value
        case let .setLabel(label, add): item.labels = add ? item.labels + [label] : item.labels.filter { $0 != label }
        case let .setStatus(status): item.status = status
        case .take: item = write.change.applied(to: item); if item.status == "Backlog" { item.status = "Por hacer" }
        case .leave: item = write.change.applied(to: item); if item.status == "Backlog" { item.labels = [TaskLabels.someday] }
        case .move: item = write.change.applied(to: item)
        case .create, .delete, .restore: break
        }
        item.version = UUID().uuidString
        items[id] = item
        return nil
    }
    func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws {
        if down { throw TaskSourceError.network("offline") }
        items[originID] = nil
    }
    func find(operationID: String, origin: TaskOrigin, since: Date) async throws -> TaskItem? { lock.withLock { answered[operationID] }.flatMap { items[$0] } }
}

/// Where `OrganizerServices.configure` ran.
final class ConfigurationProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool?
    /// A keychain that does not answer until `open`.
    let locked: DispatchSemaphore?
    init(locked: Bool = false) { self.locked = locked ? DispatchSemaphore(value: 0) : nil }
    func open() { locked?.signal() }
    func ran(onMain: Bool) { locked?.wait(); lock.lock(); value = onMain; lock.unlock() }
    var onMain: Bool? { lock.lock(); defer { lock.unlock() }; return value }
}

/// Tokens «Ajustes» saved (the keychain is never touched in tests).
final class TokenRecorder { var saved: [(OrganizerToken, String)] = [] }

/// A tenth of what the app waits before trying a write again: the order of things is the same.
func shortPause(_ seconds: TimeInterval) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 100_000_000)) }

/// Runs the main run loop until `condition` holds (async organizer work resumes on the main queue).
@MainActor @discardableResult func spin(timeout: TimeInterval = 5, until condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    return condition()
}

/// `count` finished sessions, six hours apart, as an older `state.json` holds them.
func seedSessions(_ directory: URL, count: Int) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let formatter = ISO8601DateFormatter()
    let records: [[String: Any]] = (0..<count).map { index in
        let end = Clock.start.addingTimeInterval(-Double(index * 21600))
        return ["id": "seed-\(index)", "kind": "deep", "mode": "timer", "phase": "finished",
         "objective": "Proyecto \(index % 20)", "elapsedMs": 1500000, "targetMs": 1500000,
         "startedAt": formatter.string(from: end.addingTimeInterval(-1500)), "endedAt": formatter.string(from: end)]
    }
    let state: [String: Any] = ["version": 1, "settings": [:], "active": NSNull(), "sessions": records]
    try JSONSerialization.data(withJSONObject: state).write(to: directory.appendingPathComponent("state.json"))
}

/// The composed app over a runtime the caller made, with no task origins.
@MainActor func composedApp(_ root: URL, _ runtime: NativeRuntime, _ clock: Clock) throws -> DesktopApplication {
    try DesktopApplication(runtime: runtime, clock: clock, factories: ShellAdapterFactories(pulse: { Pulse() }),
        organizer: OrganizerServices(directory: root.appendingPathComponent("Organizer"), sources: [], origins: [], refreshInterval: 3600))
}

/// A composed app whose organizer reads fakes: tasks, Google events, and a finished session.
@MainActor struct OrganizerFixture {
    let clock = Clock(), service = CalendarServiceFake(), source: TaskSourceFake, tokens = TokenRecorder()
    let runtime: NativeRuntime, app: DesktopApplication, window: ShellWindowController
    let today: Date, directory: URL
    var organizer: DesktopOrganizer { app.organizer! }

    static func day(_ date: Date, _ offset: Int = 0) -> String {
        RoutineDays.key(Calendar.current.date(byAdding: .day, value: offset, to: date)!, .current)
    }
    func at(_ hour: Int, _ minute: Int = 0) -> Date { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: today)! }

    /// `configured`: origins arrive through `OrganizerServices.configure` (read off the main thread at start) instead
    /// of up front; it records whether it ran on the main thread.
    /// `over`: the app opened again, on the same files and with the same origin.
    init(_ root: URL, tasks: [TaskItem]? = nil, configured: ConfigurationProbe? = nil, over source: TaskSourceFake? = nil) throws {
        let now = Date(timeIntervalSince1970: clock.now / 1000)
        today = Calendar.current.startOfDay(for: now)
        let key = Self.day(now)
        self.source = source ?? TaskSourceFake(items: tasks ?? [
            TaskItem(origin: .todoist, originID: "t1", title: "Práctica 4 de Danza", project: "Universidad", due: TaskDue(date: key), estimateMinutes: 120, version: "v1"),
            TaskItem(origin: .todoist, originID: "t2", title: "Revisar presupuesto", project: "Tienda", priority: 2, due: TaskDue(date: Self.day(now, -3)), estimateMinutes: 30, version: "v1"),
            TaskItem(origin: .todoist, originID: "t3", title: "Llamar al gestor", project: "Personal", due: TaskDue(date: key, time: "17:30"), estimateMinutes: 30, version: "v1"),
            TaskItem(origin: .todoist, originID: "t4", title: "Preparar demo", project: "Tienda", due: TaskDue(date: Self.day(now, 1)), estimateMinutes: 60, version: "v1"),
            TaskItem(origin: .todoist, originID: "t5", title: "Ideas para el blog", version: "v1"),
        ])
        directory = root.appendingPathComponent("Organizer")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
        try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
        var services = OrganizerServices(directory: directory, sources: [self.source],
            origins: [OrganizerOrigin(name: "Todoist", cursorKey: "todoist"), OrganizerOrigin(name: "Notion", off: "sin configurar")],
            refreshInterval: 3600)
        services.createIn = OrganizerDestination(origin: .todoist, label: "Todoist"); services.pause = shortPause
        if let configured {
            let configuration = OrganizerConfigured(sources: services.sources, origins: services.origins!, createIn: services.createIn)
            services.sources = []; services.origins = nil; services.createIn = nil
            services.configure = { configured.ran(onMain: Thread.isMainThread); return configuration }
        }
        services.saveToken = { [tokens] in tokens.saved.append(($0, $1)) }
        let pulse = Pulse()
        app = try DesktopApplication(runtime: runtime, clock: clock, factories: ShellAdapterFactories(pulse: { pulse }), organizer: services)
        window = ShellWindowController(host: app.shell)
    }

    /// Starts the app and waits for the first task refresh, however busy this Mac is: after a part that leaves thousands of events it has taken seconds.
    func start() throws -> Bool {
        try app.start()
        return spin(timeout: 30) { organizer.tasks.refreshedAt != nil && !organizer.refreshing }
    }

    func taskID(_ originID: String) -> String { organizer.tasks.items.first { $0.originID == originID }!.id }

    func event(_ title: String, _ start: Date, _ end: Date, url: String = "", account: String = "Trabajo", guests: Bool = false, foreign: Bool = false) -> CalendarEvent {
        var event = CalendarEvent(eventID: UUID().uuidString, calendarID: "work", title: title, start: CalendarDates.text(start), end: CalendarDates.text(end))
        event.url = url; event.calendarTitle = account; event.hasOtherAttendees = guests
        // Someone else's invitation: Google lets Ángel answer it, not change it.
        if foreign { event.isOwn = false; event.editable = false }
        return event
    }

    /// A finished session started from `block`, from `start` to `end` on the fixture clock.
    func finishedSession(from block: CalendarEvent, _ start: Date, _ end: Date) throws {
        let saved = clock.now
        clock.now = start.timeIntervalSince1970 * 1000
        try runtime.commands.startPrepared(runtime.calendar.preparedSession(block))
        clock.now = end.timeIntervalSince1970 * 1000
        try runtime.commands.finish()
        if runtime.sessions.snapshot().active != nil { try runtime.commands.finish() }
        clock.now = saved
    }

    /// Offscreen renders draw the window buttons the title bar would show.
    func render(_ size: NSSize, to url: URL) throws {
        organizer.screen.drawsWindowButtons = true
        app.shell.view.frame.size = size
        app.shell.view.layoutSubtreeIfNeeded()
        organizer.render()
        organizer.screen.planner.scroll(toHour: 8.5)
        try snapshot(app.shell.view, url)
    }
}

extension TaskColumnView {
    /// A list that was read.
    func update(items: [TaskItem], today: Date, states: [String: TaskRowState] = [:], context: TaskColumnContext = TaskColumnContext()) {
        update(items: .read(items), today: today, states: states, context: context)
    }
}
