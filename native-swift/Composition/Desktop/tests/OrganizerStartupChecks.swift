import AppKit
@testable import DesktopComposition
import Sessions
@testable import AppShell
import CalendarDomain
import TasksDomain
@testable import TasksUI

/// Startup work that must stay off the main thread: the origins' configuration.
@MainActor func organizerStartupChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let probe = ConfigurationProbe()
    let fixture = try OrganizerFixture(root.appendingPathComponent("configured"), configured: probe)
    try check("Before start the origins say they are loading", fixture.organizer.services.origins == nil && fixture.organizer.screen.detail.contains("cargando configuración…"))
    try check("Configured fixture starts", try fixture.start())
    try check("organizer.json and the keychain are read off the main thread at start, then the engine uses their origins",
        probe.onMain == false && fixture.organizer.services.origins?.first?.name == "Todoist" && fixture.organizer.services.createIn?.label == "Todoist"
            && fixture.organizer.tasks.items.contains { $0.originID == "t1" })
    try check("Startup fixtures stay hidden", !fixture.window.window.isVisible && !NSApp.isActive)
    // The global keys are taken before anything else can be pressed, and the menu bar is whole before the window; the rest does not make it wait.
    let menuBefore = NSApp.mainMenu, opening = try OrganizerFixture(root.appendingPathComponent("opening")), launch = DesktopLaunch(application: opening.app)
    var order: [String] = []; let whole = opening.app.shell.makeMenu().items.count
    launch.onReady = { order.append(NSApp.mainMenu === menuBefore ? "teclas" : "teclas tarde") }
    launch.onLaunch = { order.append(NSApp.mainMenu !== menuBefore && NSApp.mainMenu?.items.count == whole ? "resto, con el menú entero" : "resto, sin menú") }
    launch.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    NSApp.mainMenu = menuBefore
    try check("Opening: the global keys, the whole menu bar, the window, and then the rest (\(order))", order == ["teclas", "resto, con el menú entero"] && !launch.window.window.isVisible)
    try organizerFirstFrameChecks(root, check)
}

/// What the window says before the keychain and the network have answered.
@MainActor func organizerFirstFrameChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    func words(_ fixture: OrganizerFixture) -> String? {
        fixture.app.shell.view.frame.size = NSSize(width: 1200, height: 800); fixture.app.shell.view.layoutSubtreeIfNeeded()
        return fixture.organizer.screen.column.document.empty
    }
    let folder = root.appendingPathComponent("first-frame"), keychain = ConfigurationProbe(locked: true)
    let first = try OrganizerFixture(folder, configured: keychain)
    first.source.failPull = true
    try check("First frame of a new Mac: neither «Nada pendiente» nor «Conecta Todoist» while nothing was read", words(first) == nil)
    try first.app.start()
    let surface = SystemNotchSurface(preferences: NotchPreferencesStub(), screen: { nil }, present: { _ in }, watchesScreenCapture: false) { _ in }
    let notch = OrganizerNotch(notch: surface, organizer: first.organizer, now: { Date(timeIntervalSince1970: first.clock.now / 1000) })
    first.organizer.render()
    try check("The notch does not say «Nada para hoy» either", surface.view.feed.nothing == nil && surface.view.feed.tasks.isEmpty)
    try check("…nor once open, with the keychain still locked", words(first) == nil && first.organizer.tasks.missing == nil)
    keychain.open()
    try check("…and with no connection it says so, not that nothing is pending", spin { first.organizer.tasks.refreshedAt != nil && !first.organizer.refreshing }
        && words(first) == "No se han podido leer tus tareas" && surface.view.feed.nothing == words(first))
    first.source.failPull = false
    Task { @MainActor in await first.organizer.refresh() }
    try check("The tasks arrive", spin { first.organizer.screen.column.items.count == 5 } && surface.view.feed.nothing == ShellNotchFeed.nothingToday)
    notch.stop()

    let locked = ConfigurationProbe(locked: true), second = try OrganizerFixture(folder, configured: locked)
    try second.app.start()
    try check("The next launch shows the saved tasks in its first frame, before the keychain answers", words(second) == nil
        && second.organizer.screen.column.rows.count == 4 && second.organizer.screen.column.items.count == 5 && locked.onMain == nil)
    second.organizer.complete(second.taskID("t1"))
    let kept = TaskStore(directory: second.directory)
    try check("A task completed that early is on disk with the keychain still locked, and nothing is refused", spin { (try? kept.load()) != nil && kept.units.count == 1 }
        && kept.units[0].status.isPending && locked.onMain == nil)
    // Everything else that can be touched meanwhile: two edits of one title, a gesture taken back, a card, the projects.
    let organizer = second.organizer, title = second.taskID("t2"), taken = second.taskID("t4")
    organizer.edit(title, [.setTitle("uno")]); organizer.edit(title, [.setTitle("dos")])
    try check("Two edits of a title: the last one shows", spin { organizer.tasks.item(id: title)?.title == "dos" })
    organizer.edit(taken, [.setTitle("Deshecha")])
    spin { organizer.tasks.item(id: taken)?.title == "Deshecha" }
    second.app.shell.undoNotice()
    try check("«Deshacer» shows at once, and is on disk: closing the app now sends nothing", spin { organizer.tasks.item(id: taken)?.title == "Preparar demo" }
        && (try? kept.load()) != nil && !kept.units.contains { $0.status.isPending && $0.writes.contains { $0.taskID == taken } })
    var notes: String??; Task { @MainActor in notes = .some(await organizer.tasks.notes(organizer.tasks.item(id: title)!)) }
    spin(timeout: 0.1) { notes != nil }
    try check("A description asked for waits for its origin", notes == nil)
    let file = root.appendingPathComponent("first-frame-projects.json")
    try Data("{}".utf8).write(to: file)
    organizer.services.savedProjects = { if case let .loaded(saved) = OrganizerConfiguration.load(file) { (saved.catalog, file) } else { (ProjectCatalog(), file) } }
    organizer.projectsFile = file
    organizer.changeProjects(ProjectSettings(list: [ProjectSettings.Project(name: "Bazar")]))
    locked.open()
    try check("…and it all goes out when the origins are known, in order and nothing taken back", spin { second.source.items["t2"]?.title == "dos" && second.source.items["t1"]?.completed == true && !organizer.refreshing }
        && !second.source.writes.contains { $0.originID == "t4" } && organizer.screen.column.states[title] == nil && spin { notes != nil })
    try check("The projects changed meanwhile stay", organizer.catalog.settings.list.map(\.name) == ["Bazar"])

    // One origin read and empty, another that never could be: only the second is named.
    let half = try OrganizerFixture(root.appendingPathComponent("first-frame-half"), tasks: [])
    let reminders = TaskSourceFake(origin: .reminders, key: "reminders", items: []); reminders.failPull = true
    half.organizer.services.origins?.append(OrganizerOrigin(name: "Recordatorios", cursorKey: "reminders"))
    half.organizer.tasks.replace(TaskSyncEngine(store: half.organizer.tasks.store, sources: [half.source, reminders]))
    try check("With one origin read and empty, the one that failed is named", try half.start() && words(half) == "No se ha podido leer Recordatorios")
    // A task for another day does not make up for the origin that was never read.
    let halfSurface = SystemNotchSurface(preferences: NotchPreferencesStub(), screen: { nil }, present: { _ in }, watchesScreenCapture: false) { _ in }
    let halfNotch = OrganizerNotch(notch: halfSurface, organizer: half.organizer, now: { Date(timeIntervalSince1970: half.clock.now / 1000) })
    half.source.items["later"] = TaskItem(origin: .todoist, originID: "later", title: "Para otro día", due: TaskDue(date: OrganizerFixture.day(half.today, 9)), version: "v1")
    Task { @MainActor in await half.organizer.refresh() }
    try check("With a task for next week and Reminders never read, the notch names Reminders", spin { half.organizer.screen.column.items.count == 1 && !half.organizer.refreshing }
        && halfSurface.view.feed.tasks.isEmpty && halfSurface.view.feed.nothing == "No se ha podido leer Recordatorios")
    // The keychain answered, but not with Todoist's token.
    half.organizer.services.origins = [OrganizerOrigin(name: "Todoist", locked: "no se pudo leer el llavero"), OrganizerOrigin(name: "Recordatorios", cursorKey: "reminders")]
    reminders.failPull = false; Task { @MainActor in await half.organizer.refresh() }
    try check("A token the keychain did not give counts as not read", spin { halfSurface.view.feed.nothing == "No se ha podido leer Todoist" })
    halfNotch.stop()
}

/// Worked time of an active session comes from its effective segments, not its whole span.
@MainActor func organizerWorkedChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root.appendingPathComponent("paused"))
    try check("Worked fixture starts", try fixture.start())
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }
    setClock(fixture.at(9))
    try fixture.runtime.commands.configure(SessionConfiguration(minutes: 60, mode: "timer", kind: "deep"))
    try fixture.runtime.commands.start(objective: "Informe")
    setClock(fixture.at(9, 20)); try fixture.runtime.commands.pause()
    setClock(fixture.at(9, 40)); try fixture.runtime.commands.resume()
    setClock(fixture.at(10))
    let reading = fixture.organizer.read(DateInterval(start: fixture.today, duration: 86400))
    let item = OrganizerPlan.items(reading, now: fixture.at(10)).first { $0.kind == .session }
    try check("An active session counts only its worked segments",
        item.map { $0.realMinutes == 40 } ?? false)
    // Paused at 10:00 and still paused at 10:30: the drawn session stops where the work stopped.
    try fixture.runtime.commands.pause(); setClock(fixture.at(10, 30))
    let paused = OrganizerPlan.items(fixture.organizer.read(DateInterval(start: fixture.today, duration: 86400)), now: fixture.at(10, 30))
        .first { $0.kind == .session }
    try check("A paused session's span ends at its last worked moment, not now",
        paused.map { $0.end == fixture.at(10) && $0.realMinutes == 40 } ?? false)
    try fixture.runtime.commands.finish(); if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }
    let finished = OrganizerPlan.items(fixture.organizer.read(DateInterval(start: fixture.today, duration: 86400)), now: fixture.at(10, 30))
        .first { $0.kind == .session }
    try check("A session finished after a pause ends at its last worked moment, not when it was finished",
        finished.map { $0.end == fixture.at(10) && $0.realMinutes == 40 } ?? false)

    // Work registered afterwards is the hours Ángel declared.
    let manual = try OrganizerFixture(root.appendingPathComponent("manual"))
    try check("Manual fixture starts", try manual.start())
    manual.clock.now = manual.at(12).timeIntervalSince1970 * 1000
    _ = try manual.runtime.history.register(ManualWork(id: UUID().uuidString, start: CalendarDates.text(manual.at(11)),
        end: CalendarDates.text(manual.at(11, 45)), kind: "deep", objective: "Investigación", elapsedMs: 2700000))
    let declared = OrganizerPlan.items(manual.organizer.read(DateInterval(start: manual.today, duration: 86400)), now: manual.at(12))
        .first { $0.kind == .session }
    try check("Registered work keeps its declared minutes",
        declared.map { $0.realMinutes == 45 } ?? false)
}
