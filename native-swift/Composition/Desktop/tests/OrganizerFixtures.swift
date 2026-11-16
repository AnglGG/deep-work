import AppKit
@testable import DesktopComposition
import NativeApp
import Sessions
import CalendarDomain
import TasksDomain
import ActivityDomain
import RoutinesDomain
import AssistantDomain
@testable import AppShell

/// Todoist-like origin in memory: answers reads and writes, records every write it receives.
final class TaskSourceFake: TaskSource {
    let cursorKey: String, origin: TaskOrigin
    var items: [String: TaskItem] = [:]
    var writes: [TaskSourceWrite] = []
    var failPull = false, pulls = 0
    var rejected: Set<String> = []
    var offline: Set<String> = []
    private var created = 0
    var idempotentCreates: Bool { true }
    init(origin: TaskOrigin = .todoist, key: String = "todoist", items: [TaskItem]) {
        self.origin = origin; cursorKey = key
        for item in items { self.items[item.originID] = item }
    }
    func handles(_ origin: TaskOrigin) -> Bool { origin == self.origin }
    func pull(cursor: String?) async throws -> TaskPull {
        pulls += 1
        if failPull { throw TaskSourceError.network("offline") }
        return TaskPull(items: items.values.sorted { $0.originID < $1.originID }, cursor: "c", replacesAll: true)
    }
    func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem? { items[originID] }
    func apply(_ write: TaskSourceWrite) async throws -> String? {
        writes.append(write)
        if let id = write.originID, offline.contains(id) { throw TaskSourceError.network("offline") }
        if let id = write.originID, rejected.contains(id) { throw TaskSourceError.rejected(status: 403, message: "forbidden") }
        if case let .create(title, due, origin, _) = write.change {
            created += 1
            let id = "new-\(created)"
            items[id] = TaskItem(origin: origin, originID: id, title: title, due: due, version: "v1")
            return id
        }
        if case let .restore(copy) = write.change {
            created += 1
            let id = "new-\(created)"
            items[id] = TaskItem(origin: copy.origin, originID: id, title: copy.title, due: copy.due, version: "v1")
            return id
        }
        if case .delete = write.change, let id = write.originID, items[id] != nil { items[id] = nil; return nil }
        guard let id = write.originID, var item = items[id] else { throw TaskSourceError.rejected(status: 404, message: "deleted") }
        switch write.change {
        case .complete: item.completed = true
        case .uncomplete: item.completed = false
        case let .setDue(due): item.due = due
        case let .setTitle(title): item.title = title
        case let .setEstimate(minutes): item.estimateMinutes = minutes
        case let .setPriority(value): item.priority = value
        case let .setLabel(label, add): item.labels = add ? item.labels + [label] : item.labels.filter { $0 != label }
        case let .setStatus(status): item.status = status
        case .create, .delete, .restore: break
        }
        item.version = UUID().uuidString
        items[id] = item
        return nil
    }
    func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws { items[originID] = nil }
    func find(operationID: String, origin: TaskOrigin, since: Date) async throws -> TaskItem? { nil }
}

/// The local AI in memory: records each turn, streams `tokens` and answers `reply` (parsed like the real CLI's).
final class AssistantFake: @unchecked Sendable {
    private let lock = NSLock()
    private var state: (turns: [(AssistantFlow, AssistantContext, [AssistantMessage])], tokens: [String], reply: String, unavailable: AssistantUnavailable?, hold: Bool)
        = ([], [], "", nil, false)
    /// Turns before this index were released; later ones still wait while `hold`.
    private var released = 0
    init(unavailable: AssistantUnavailable? = nil) { state.unavailable = unavailable }
    func with<T>(_ body: (inout (turns: [(AssistantFlow, AssistantContext, [AssistantMessage])], tokens: [String], reply: String, unavailable: AssistantUnavailable?, hold: Bool)) -> T) -> T {
        lock.lock(); defer { lock.unlock() }; return body(&state)
    }
    var turns: [(AssistantFlow, AssistantContext, [AssistantMessage])] { with { $0.turns } }
    /// Streams these tokens, then waits while `hold` is true, then answers `reply`.
    func answer(_ reply: String, tokens: [String] = [], hold: Bool = false) { with { $0.reply = reply; $0.tokens = tokens; $0.hold = hold } }
    /// Releases the turns already started; with `later`, turns that start afterwards still wait.
    func release(later: Bool = false) {
        lock.lock(); released = state.turns.count; if !later { state.hold = false }; lock.unlock()
    }
    private func waiting(_ index: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return state.hold && index >= released }
    var service: OrganizerAssistant {
        OrganizerAssistant(unavailable: { [self] in with { $0.unavailable } }, send: { [self] flow, context, messages, onToken, _ in
            let (tokens, index) = with { state -> ([String], Int) in state.turns.append((flow, context, messages)); return (state.tokens, state.turns.count - 1) }
            if let reason = with({ $0.unavailable }) { throw reason }
            tokens.forEach(onToken)
            while waiting(index) { try await Task.sleep(nanoseconds: 5_000_000) }
            return ProposalParser.parse(with { $0.reply }, context: context)
        })
    }
}

/// Where `OrganizerServices.configure` ran.
final class ConfigurationProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool?
    func ran(onMain: Bool) { lock.lock(); value = onMain; lock.unlock() }
    var onMain: Bool? { lock.lock(); defer { lock.unlock() }; return value }
}

/// Tokens «Ajustes» saved (the keychain is never touched in tests).
final class TokenRecorder { var saved: [(OrganizerToken, String)] = [] }

/// Runs the main run loop until `condition` holds (async organizer work resumes on the main queue).
@MainActor @discardableResult func spin(timeout: TimeInterval = 5, until condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    return condition()
}

/// A composed app whose organizer reads fakes: tasks, Google events, a finished session, routines and usage.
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
    init(_ root: URL, tasks: [TaskItem]? = nil, usage: [UsageInterval]? = nil, assistant: AssistantFake? = nil, configured: ConfigurationProbe? = nil, opensDayReview: Bool = false,
         agents: T3Agents? = nil) throws {
        let now = Date(timeIntervalSince1970: clock.now / 1000)
        today = Calendar.current.startOfDay(for: now)
        let key = Self.day(now)
        source = TaskSourceFake(items: tasks ?? [
            TaskItem(origin: .todoist, originID: "t1", title: "Práctica 4 de Redes", project: "Universidad", due: TaskDue(date: key), estimateMinutes: 120, version: "v1"),
            TaskItem(origin: .todoist, originID: "t2", title: "Revisar presupuesto", project: "CutMax", priority: 2, due: TaskDue(date: Self.day(now, -3)), estimateMinutes: 30, version: "v1"),
            TaskItem(origin: .todoist, originID: "t3", title: "Llamar al gestor", project: "Personal", due: TaskDue(date: key, time: "17:30"), estimateMinutes: 30, version: "v1"),
            TaskItem(origin: .todoist, originID: "t4", title: "Preparar demo", project: "CutMax", due: TaskDue(date: Self.day(now, 1)), estimateMinutes: 60, version: "v1"),
            TaskItem(origin: .todoist, originID: "t5", title: "Ideas para el blog", version: "v1"),
        ])
        directory = root.appendingPathComponent("Organizer")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let routines = RoutineStore(directory: directory)
        try routines.load()
        let walk = try routines.add(RoutineDraft(title: "Caminar", recurrence: .daily, startMinutes: 13 * 60, durationMinutes: 30, firstDay: Self.day(now, -2))).routine
        _ = try routines.toggle(id: walk.id, day: Self.day(now, -1)); _ = try routines.toggle(id: walk.id, day: key)
        _ = try routines.add(RoutineDraft(title: "Leer", recurrence: .daily, startMinutes: 21 * 60, durationMinutes: 30, firstDay: key))
        runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
        try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
        let start = Calendar.current.startOfDay(for: now)
        let phone = usage ?? [UsageInterval(device: .iphone, bundleID: "com.burbn.instagram", appName: "Instagram",
            start: start.addingTimeInterval(9 * 3600 + 40 * 60), end: start.addingTimeInterval(9 * 3600 + 50 * 60))]
        var services = OrganizerServices(directory: directory, sources: [source],
            origins: [OrganizerOrigin(name: "Todoist", cursorKey: "todoist"), OrganizerOrigin(name: "Notion", off: "sin configurar")],
            macUsage: { _, _ in [] }, iPhoneUsage: { _ in .success(phone) }, refreshInterval: 3600,
            assistant: (assistant ?? AssistantFake()).service)
        services.createIn = OrganizerDestination(origin: .todoist, label: "Todoist")
        services.opensDayReview = opensDayReview
        if let configured {
            let configuration = OrganizerConfigured(sources: services.sources, origins: services.origins, createIn: services.createIn)
            services.sources = []; services.origins = [OrganizerOrigin(name: "Orígenes", off: "cargando configuración…")]; services.createIn = nil
            services.configure = { configured.ran(onMain: Thread.isMainThread); return configuration }
        }
        services.saveToken = { [tokens] in tokens.saved.append(($0, $1)) }
        if let agents { services.agents = { _, _ in .success(agents) } }
        let pulse = Pulse()
        app = try DesktopApplication(runtime: runtime, clock: clock, engine: Engine(), factories: ShellAdapterFactories(pulse: { pulse }), organizer: services)
        window = ShellWindowController(host: app.shell)
    }

    /// Starts the app and waits for the first task refresh.
    func start() throws -> Bool {
        try app.start()
        return spin { organizer.tasks.refreshedAt != nil && !organizer.refreshing }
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
        try runtime.commands.startPrepared(runtime.calendar.preparedSession(block, fromSchedule: true))
        clock.now = end.timeIntervalSince1970 * 1000
        try runtime.commands.finish()
        if runtime.sessions.snapshot().active != nil { try runtime.commands.finish() }
        clock.now = saved
    }

    /// Offscreen renders draw the window buttons the title bar would show.
    func render(_ size: NSSize, to url: URL) throws {
        organizer.screen.drawsWindowButtons = true
        app.shell.navigate(.calendar)
        app.shell.view.frame.size = size
        app.shell.view.layoutSubtreeIfNeeded()
        organizer.render()
        organizer.screen.planner.scroll(toHour: 8.5)
        try snapshot(app.shell.view, url)
    }
}
