import AppKit
@testable import AppShell
@testable import DesktopComposition
@testable import PlannerUI
@testable import TasksUI
import TasksDomain
import CalendarDomain

/// What changes at once must be right at once: after each step of a day, the first frame is already the last one, and nothing
/// arrives a moment later. It sees what the views draw, not Core Animation's layers over them: a block's flash, a fade.
@MainActor func organizerFilmChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let key = OrganizerFixture.day(Date(timeIntervalSince1970: Clock().now / 1000))
    let tasks = [("a", "Práctica 4 de Danza", "Universidad", key as String?), ("b", "Revisar fotos del otoño", "Tienda", key), ("c", "Llamar al gestor", "Personal", key), ("d", "Ideas para el blog", "", nil)]
        .map { TaskItem(origin: .todoist, originID: $0.0, title: $0.1, project: $0.2, due: $0.3.map { TaskDue(date: $0) }, version: "v1") }
    let fixture = try OrganizerFixture(root.appendingPathComponent("state"), tasks: tasks), organizer = fixture.organizer, planner = organizer.screen.planner
    let blocks = [fixture.event("Conectar pagos", fixture.at(10), fixture.at(13)), fixture.event("Comer", fixture.at(14), fixture.at(15), foreign: true),
                  fixture.event("Práctica 4 de Danza", fixture.at(15, 30), fixture.at(17)), fixture.event("Llamar al gestor", fixture.at(17, 30), fixture.at(18))]
    fixture.service.events = blocks
    fixture.clock.now = fixture.at(11).timeIntervalSince1970 * 1000
    let view = fixture.app.shell.view; view.frame.size = NSSize(width: 1200, height: 800)
    try check("Film fixture starts", try fixture.start())
    defer { fixture.app.shell.stop() }
    organizer.render(); _ = spin(timeout: 1) { !organizer.refreshing }; _ = spin(timeout: 0.3) { false }

    /// Until the app has nothing left to do: that is when the system paints, and not before.
    func painted(_ name: String) throws {
        var idle = false
        let watch = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, .max) { _, _ in idle = true }
        CFRunLoopAddObserver(CFRunLoopGetMain(), watch, .commonModes); defer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), watch, .commonModes) }
        let limit = Date().addingTimeInterval(2); while !idle, Date() < limit { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        // By then all has settled and any frame would do.
        try check("\(name): the app rests within two seconds", idle)
    }
    func film(_ name: String, _ act: () -> Void) throws {
        let before = srgbPixels(view)
        act(); try painted(name)
        var frames = [srgbPixels(view)], times: [Int] = []
        try check("\(name): something changes", !before.isEmpty && !frames[0].isEmpty && frames[0] != before)
        let start = ProcessInfo.processInfo.systemUptime
        while ProcessInfo.processInfo.systemUptime - start < 0.7 {
            _ = spin(timeout: 0.016) { false }
            let next = srgbPixels(view)
            if next != frames.last! {
                frames.append(next); times.append(Int((ProcessInfo.processInfo.systemUptime - start) * 1000))
            }
        }
        // How many pixels moved, and where.
        func changed(_ a: [UInt8], _ b: [UInt8]) -> String {
            guard a.count == b.count else { return "otro tamaño" }
            let width = Int(view.bounds.width) * Int((Double(a.count) / 4 / Double(view.bounds.width * view.bounds.height)).squareRoot().rounded()); var left = Int.max, right = 0, top = Int.max, bottom = 0, count = 0
            for at in stride(from: 0, to: a.count, by: 4) where a[at] != b[at] || a[at + 1] != b[at + 1] || a[at + 2] != b[at + 2] {
                let x = at / 4 % width, y = at / 4 / width; left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y); count += 1
            }
            return "\(count) px en x \(left)–\(right), y \(top)–\(bottom) de \(width)"
        }
        if frames.count > 1 { try snapshot(view, root.appendingPathComponent("\(name).png")) }
        let what = zip(frames, frames.dropFirst()).map { changed($0, $1) }
        try check("\(name): its first frame is the last one (changed again at \(times) ms: \(what))", times.isEmpty)
    }
    try film("semana") { planner.select(.week) }
    try film("tres-dias") { planner.select(.threeDays) }
    try film("dia") { planner.select(.day) }
    try film("dia-siguiente") { planner.step(1) }
    try film("dia-anterior") { planner.step(-1) }
    // Completing takes two: the circle is ticked with the click, and the row goes when its origin has it. Never a frame with
    // «Hecha» said and the circle empty beside it.
    let id = fixture.taskID("d"), rows = organizer.screen.column.rows
    guard let row = rows[id] else { return try check("The task to complete is listed", false) }
    func ticked() -> Bool { if case .checkbox(done: true, small: false) = row.checkbox.kind { return true }; return false }
    row.checkbox.performClick(nil); try painted("completar")
    try snapshot(view, root.appendingPathComponent("completar-clic.png"))
    try check("completar: ticked in the first frame, with its notice", ticked() && organizer.screen.column.rows[id] === row && view.notice.stringValue.hasPrefix("Hecha"))
    var empty = 0; let limit = Date().addingTimeInterval(3)
    while organizer.screen.column.rows[id] === row, Date() < limit { if !ticked() { empty += 1 }; RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.005)) }
    try check("completar: and it stays ticked until its row goes (\(empty) looks without)", empty == 0 && organizer.screen.column.rows[id] == nil)
    func active() -> String? { planner.grid.placements.first { $0.item.active }?.item.title }
    guard let block = planner.grid.placements.first(where: { $0.item.title == "Conectar pagos" })?.item.id else { return try check("The block to start is listed", false) }
    try film("empezar") { planner.onStart(block) }
    try check("empezar: its block is the one running", active() == "Conectar pagos")
    fixture.clock.now = fixture.at(11, 40).timeIntervalSince1970 * 1000; organizer.render(); _ = spin(timeout: 0.3) { false }
    try film("terminar") { planner.onFinish(block) }
    try check("terminar: none is", active() == nil)
    try check("Film fixture stays hidden", !fixture.window.window.isVisible && !NSApp.isActive)
    try openingFilm(root, fixture, check)
    // As in the app: the keychain and the origins answer later, off the main thread.
    try openingFilm(root, fixture, configured: ConfigurationProbe(), check)
    // And when it takes its time: he looks at what was saved for two seconds, and that is still what stays.
    try openingFilm(root, fixture, configured: ConfigurationProbe(locked: true), late: true, check)
}

/// Opened again on what it saved: the window goes up as soon as `start` returns, and that frame is the day as it will be. What comes
/// from the calendar and the tasks' origins a moment later is the same, and must not move anything.
@MainActor private func openingFilm(_ root: URL, _ old: OrganizerFixture, configured: ConfigurationProbe? = nil, late: Bool = false, _ check: (String, Bool) throws -> Void) throws {
    old.app.shell.stop()
    let again = try OrganizerFixture(root.appendingPathComponent("state"), configured: configured, over: old.source)
    again.service.events = old.service.events; again.clock.now = old.clock.now
    let view = again.app.shell.view; view.frame.size = NSSize(width: 1200, height: 800)
    defer { again.app.shell.stop() }
    let name = configured == nil ? "abrir" : late ? "abrir-con-llavero-lento" : "abrir-con-llavero"
    if late { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { configured?.open() } }
    try again.app.start(); view.layoutSubtreeIfNeeded()
    try check("\(name): the day and its tasks are there from the start", again.organizer.screen.planner.grid.placements.count >= 4 && !again.organizer.screen.column.rows.isEmpty)
    var frames = [srgbPixels(view)], times = [0]
    try snapshot(view, root.appendingPathComponent("\(name)-0.png"))
    // Watched until what comes later has come, however busy this Mac is, and a while after: stopping at an hour, it might not have been seen to come.
    let start = ProcessInfo.processInfo.systemUptime; var came: TimeInterval?
    // Never less than a second and a half in all.
    while came.map({ ProcessInfo.processInfo.systemUptime < max($0 + 0.7, start + 1.5) }) ?? (ProcessInfo.processInfo.systemUptime - start < 30) {
        _ = spin(timeout: 0.016) { false }
        if came == nil, again.organizer.tasks.refreshedAt != nil, !again.organizer.refreshing { came = ProcessInfo.processInfo.systemUptime }
        let next = srgbPixels(view); guard next != frames.last! else { continue }
        frames.append(next); times.append(Int((ProcessInfo.processInfo.systemUptime - start) * 1000))
        if frames.count < 8 { try snapshot(view, root.appendingPathComponent("\(name)-\(frames.count - 1).png")) }
    }
    try check("\(name): it gets up to date", came != nil)
    try check("\(name): its first frame is the last one (changed again at \(times.dropFirst()) ms)", frames.count == 1)
}
