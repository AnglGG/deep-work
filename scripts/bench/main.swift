import AppKit
@testable import DesktopComposition
@testable import AppShell
@testable import PlannerUI
@testable import TasksUI
import CaptureUI
import CaptureDomain
import CalendarAdapter
import CalendarDomain
import NativeApp
import Sessions
import TasksDomain

// The whole app over a temporary copy of Ángel's data: Google and the task origins are doubles, the window and the notch
// are never ordered in, nothing registers a hot key, opens a socket or keeps the Mac awake. `scripts/bench.py` runs it.

/// Google as it answers when nothing changed elsewhere: empty deltas; a write comes back as it was sent.
final class QuietGoogle: GoogleTransport {
    private let lock = NSLock()
    private(set) var calls = 0
    func send(_ request: URLRequest) throws -> GoogleResponse {
        lock.withLock { calls += 1 }
        Thread.sleep(forTimeInterval: 0.12) // A round trip.
        let url = request.url!, method = request.httpMethod ?? "GET"
        func answer(_ value: [String: Any]) -> GoogleResponse { GoogleResponse(status: 200, body: try! JSONSerialization.data(withJSONObject: value)) }
        if url.host == "oauth2.googleapis.com" { return answer(["access_token": "bench", "expires_in": 3600]) }
        if method == "GET" {
            let token = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "syncToken" }?.value
            return answer(["items": [], "nextSyncToken": token ?? "bench"])
        }
        if method == "DELETE" { return GoogleResponse(status: 204, body: Data()) }
        var body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        if method != "POST" { body["id"] = url.lastPathComponent }
        body["etag"] = "\"bench-\(UUID().uuidString)\""; body["status"] = "confirmed"
        body["organizer"] = ["self": true]
        return answer(body)
    }
}
final class CopiedCredentials: GoogleCredentialStore {
    let value: GoogleCredentials
    init(account: String) { value = GoogleCredentials(client: GoogleClient(clientID: "bench", clientSecret: "bench"), refreshToken: "bench", account: account) }
    func read() -> GoogleAccess { .granted(value) }
    func save(_ value: GoogleCredentials) throws {}
    func remove() {}
}
/// Every origin of the copied tasks with nothing new to say; it keeps only what the run itself writes.
final class QuietTasks: TaskSource, @unchecked Sendable {
    let cursorKey = "bench"
    var known: (TaskOrigin, String) -> TaskItem? = { _, _ in nil }
    private var written: [String: TaskItem] = [:]
    var idempotentCreates: Bool { true }
    func handles(_ origin: TaskOrigin) -> Bool { true }
    func pull(cursor: String?) async throws -> TaskPull { TaskPull(items: [], cursor: "bench") }
    func read(_ origin: TaskOrigin, originID: String) async throws -> TaskItem? { written[originID] ?? known(origin, originID) }
    func apply(_ write: TaskSourceWrite) async throws -> String? {
        if case let .create(title, due, origin, _, _, _) = write.change {
            let id = UUID().uuidString
            written[id] = TaskItem(origin: origin, originID: id, title: title, due: due, version: "1"); return id
        }
        guard let id = write.originID, var item = written[id] ?? write.current else { return nil }
        switch write.change {
        case .complete: item.completed = true
        case .uncomplete: item.completed = false
        case let .setDue(due): item.due = due
        case let .setTitle(title): item.title = title
        case let .setPriority(value): item.priority = value
        case let .setEstimate(minutes): item.estimateMinutes = minutes
        default: break
        }
        item.version = UUID().uuidString; written[id] = item
        return nil
    }
    func discard(_ origin: TaskOrigin, originID: String, operationID: String) async throws { written[originID] = nil }
    func find(operationID: String, origin: TaskOrigin, since: Date) async throws -> TaskItem? { nil }
}
struct WallClock: SessionClock { var now: Double { Date().timeIntervalSince1970 * 1000 } }
final class NotchOn: ShellNotchPreferences { var notchEnabled = true }

/// Bytes the system charges to the process (what Activity Monitor calls «Memoria») and the CPU it has used, in seconds.
func footprint() -> Int {
    var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
}
func cpu() -> Double {
    var usage = rusage(); getrusage(RUSAGE_SELF, &usage)
    func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1e6 }
    return seconds(usage.ru_utime) + seconds(usage.ru_stime)
}
func wait(_ seconds: TimeInterval) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

@MainActor final class Bench {
    let launch: DesktopLaunch, notch: SystemNotchSurface, google = QuietGoogle(), source = QuietTasks()
    var tabs: OrganizerNotch?
    var organizer: DesktopOrganizer { launch.application.organizer }
    var window: NSWindow { launch.window.window }
    var report: [String: Any] = [:]

    init(_ directory: URL) throws {
        let calendars = directory.appendingPathComponent("Calendar", isDirectory: true)
        struct Account: Decodable { let account: String }
        let account = (try? JSONDecoder().decode(Account.self, from: Data(contentsOf: calendars.appendingPathComponent("google-calendar-cache.json"))))?.account ?? ""
        let service = makeGoogleCalendarService(store: CopiedCredentials(account: account), transport: google, local: { nil }, pollInterval: 30, background: true,
                                                cacheDirectory: calendars, adaptive: true, coalesceDelay: 0.08)
        let clock = WallClock()
        let runtime = try NativeRuntime(directory: directory, clock: clock, service: service)
        var services = OrganizerServices(directory: directory.appendingPathComponent("Organizer", isDirectory: true), sources: [source],
                                         origins: [OrganizerOrigin(name: "Copia", cursorKey: "bench")])
        services.createIn = OrganizerDestination(origin: .todoist, label: "Copia")
        var surface: SystemNotchSurface?
        let factories = ShellAdapterFactories(pulse: { ShellTimerPulse() }, surfaces: { action in
            surface = SystemNotchSurface(preferences: NotchOn(), present: { _ in }, action: action)
            return [surface!]
        })
        let application = try DesktopApplication(runtime: runtime, clock: clock, factories: factories, organizer: services)
        launch = DesktopLaunch(application: application)
        try application.start()
        NSApp.mainMenu = application.shell.makeMenu()
        notch = surface!
        tabs = OrganizerNotch(notch: notch, organizer: application.organizer, keepAwake: nil)
        source.known = { [weak application] origin, id in
            DispatchQueue.main.sync { application?.organizer.tasks.items.first { $0.origin == origin && $0.originID == id } }
        }
        // In front and awake, as while Ángel looks at it.
        application.shell.windowVisible = true; application.shell.applicationActive = true
        window.setContentSize(NSSize(width: 1440, height: 900))
    }
    func paint() { organizer.flushRender(); window.contentView?.layoutSubtreeIfNeeded(); window.displayIfNeeded(); CATransaction.flush() }

    /// Main-thread milliseconds from the gesture until everything it changed is laid out and drawn; the median of the runs.
    var times: [(String, [Double])] = []
    func time(_ name: String, _ action: () -> Void) {
        paint()
        let from = CACurrentMediaTime()
        action(); paint()
        let ms = (CACurrentMediaTime() - from) * 1000
        if let index = times.firstIndex(where: { $0.0 == name }) { times[index].1.append(ms) } else { times.append((name, [ms])) }
    }

    /// The same for what is confirmed off the main thread first (a write saved to disk): until the next render is drawn.
    func timeUntilRendered(_ name: String, _ action: () -> Void) async {
        paint()
        let organizer = organizer, before = organizer.rendered
        var drawn = false
        organizer.rendered = { before(); drawn = true }
        let from = CACurrentMediaTime()
        action()
        while !drawn, CACurrentMediaTime() - from < 2 { await Task.yield() }
        paint(); organizer.rendered = before
        let ms = (CACurrentMediaTime() - from) * 1000
        if let index = times.firstIndex(where: { $0.0 == name }) { times[index].1.append(ms) } else { times.append((name, [ms])) }
    }

    func gestures() async {
        let organizer = organizer, planner = organizer.screen.planner, column = organizer.screen.column
        let calendar = Calendar.current, day = calendar.startOfDay(for: Date())
        func undo() async { await wait(0.25); time("deshacer") { organizer.shell?.undoNotice() }; await wait(0.3) }
        func open() -> TaskItem? { organizer.tasks.items.first { !$0.completed && $0.parentID == nil } }
        func block(_ title: String) -> PlannerItem? { planner.state.items.first { $0.title == title } }
        for run in 0..<4 {
            time("abrir la captura") { organizer.openCapture(); organizer.capture.layoutSubtreeIfNeeded(); organizer.capture.displayIfNeeded() }
            time("una tecla en la captura") { organizer.capture.text = "Medida \(run) mañana"; organizer.capture.layoutSubtreeIfNeeded(); organizer.capture.displayIfNeeded() }
            organizer.capture.reset()
            await timeUntilRendered("apuntar (guardar)") { organizer.createFromColumn(title: "Medida \(run)", due: nil) }
            await undo()
            if let task = open() {
                time("completar") { column.onComplete(task.id) }
                await undo()
                await timeUntilRendered("poner fecha") { column.onEdit(task.id, [.setDue(TaskDue(date: "2027-01-0\(run + 1)"))]) }
                await undo()
                // Tomorrow, before the first event of anybody, so nothing is pushed twice in the same way.
                time("cambiar de día") { planner.onRangeChange(.day, calendar.date(byAdding: .day, value: 1, to: day)!) }
                let start = calendar.date(bySettingHour: 5, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: 1, to: day)!)!
                time("meter una tarea en el día") { planner.onDropTask(task.id, start) }
                await wait(0.35)
                if let made = block(task.title) {
                    time("mover") { planner.onChangeBlock(made.id, start.addingTimeInterval(1800), start.addingTimeInterval(5400)) }
                    await wait(0.35)
                    if let moved = block(task.title) {
                        time("estirar") { planner.onChangeBlock(moved.id, moved.start, moved.end.addingTimeInterval(1800)) }
                        await wait(0.35)
                    }
                }
                await undo()
                time("volver a hoy") { planner.onRangeChange(.day, day) }
                if organizer.runtime.sessions.snapshot().active == nil {
                    time("empezar") { column.onStart(task.id) }
                    await wait(0.35)
                    if let running = organizer.openSession, let id = organizer.sessionBlock(running) {
                        time("pausar") { planner.onPause(id) }
                        time("seguir") { planner.onPause(id) }
                        time("+15 min") { planner.onExtend(id) }
                        await wait(0.35)
                        time("un segundo del bloque en marcha") { organizer.renderIfMinuteChanged() }
                        time("terminar") { planner.onFinish(id) }
                        await wait(0.3)
                    } else if organizer.runtime.sessions.snapshot().active != nil { try? organizer.runtime.commands.finish() }
                }
            }
            time("la semana") { planner.onRangeChange(.week, day) }
            time("volver al día") { planner.onRangeChange(.day, day) }
            time("pintar todo otra vez") { organizer.render() }
        }
        report["gestures"] = times.map { name, values -> [String: Any] in
            let sorted = values.sorted()
            return ["name": name, "median": sorted[sorted.count / 2], "worst": sorted.last!, "runs": sorted.count]
        }
    }

    func run() async {
        await wait(3); paint(); await wait(4)
        report["calendar"] = [organizer.calendarQuery.status, organizer.calendarQuery.error, organizer.calendarQuery.warning].joined(separator: " ")
        report["calendarEvents"] = organizer.reading.events.count; report["tasks"] = organizer.tasks.items.count
        report["footprintAfterLaunch"] = footprint()
        let seconds = Double(ProcessInfo.processInfo.environment["BENCH_IDLE"] ?? "90")!
        if seconds > 0 {
            let from = cpu(), calls = google.calls
            await wait(seconds)
            report["idleCPUPerSecond"] = (cpu() - from) * 1000 / seconds; report["idleSeconds"] = seconds; report["googleCalls"] = google.calls - calls
            report["footprintIdle"] = footprint()
        }
        if ProcessInfo.processInfo.environment["BENCH_GESTURES"] != "0" {
            await gestures()
            await wait(3)
            report["footprintAfterUse"] = footprint()
        }
        report["visibleWindows"] = NSApp.windows.filter(\.isVisible).count; report["active"] = NSApp.isActive
        try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
        // The script reads the memory map of the process while it holds still.
        print("listo"); fflush(stdout)
        await wait(Double(ProcessInfo.processInfo.environment["BENCH_HOLD"] ?? "0")!)
        exit(0)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
var bench: Bench?
MainActor.assumeIsolated {
    do { bench = try Bench(URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)) } catch { print("no arranca: \(error)"); exit(1) }
    Task { @MainActor in await bench!.run() }
}
app.run()
