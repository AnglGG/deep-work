import AppKit
import CaptureAdapter
import CaptureDomain
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import CalendarUI
import TasksDomain
@testable import TasksUI
import RoutinesDomain
@testable import CaptureUI
@testable import AppShell

/// ⌘K capture, the notch's «Marcar hecha», «Ajustes» and organizer.json, with fakes: the panel is never presented and
/// no token reaches the keychain.
@MainActor func organizerDayChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root.appendingPathComponent("day"))
    try check("Day fixture starts", try fixture.start())
    let organizer = fixture.organizer, shell = fixture.app.shell!, screen = organizer.screen, source = fixture.source
    let capture = organizer.capture, calendar = Calendar.current
    let tomorrowKey = OrganizerFixture.day(fixture.today, 1)
    let t1 = fixture.taskID("t1"), t4 = fixture.taskID("t4")
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }
    func command(_ key: String) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: fixture.window.window.windowNumber,
            context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 40)!
    }

    // ⌘K: the capture panel with the organizer's tasks; its answers go through the engine.
    var presented: [CapturePanelView] = []
    organizer.presentCapture = { presented.append($0) }
    try check("⌘K opens the capture panel with the open tasks to search", shell.handleKey(command("k")) && presented.count == 1
        && presented[0] === capture && capture.rows.contains { $0.id == t4 && $0.detail == "Todoist · Tienda" }
        && capture.context.defaultDestination.label == "Todoist")
    // ⌘↵ with nothing under way never starts a session without a name; with a block ahead, it is that one. ⌘P goes both ways.
    try check("⌘↵ with no block left says so and starts nothing", shell.handleKey(command("\r")) && organizer.openSession == nil && shell.view.notice.stringValue.hasPrefix("Hoy no queda"))
    let chosen = organizer.runtime.calendar.settings.visibleIDs
    try organizer.runtime.calendar.configure(enabled: true, visibleIDs: chosen + ["solo-del-mac"]); fixture.service.gap = .silent; organizer.render()
    try check("⌘↵ without all his calendars does not say that there is none", shell.handleKey(command("\r")) && organizer.openSession == nil && shell.view.notice.stringValue.hasPrefix("No se sabe"))
    fixture.service.gap = nil; try organizer.runtime.calendar.configure(enabled: true, visibleIDs: chosen); organizer.render()
    let ahead = fixture.event("Repasar", Date(timeIntervalSince1970: fixture.clock.now / 1000 + 1800), Date(timeIntervalSince1970: fixture.clock.now / 1000 + 5400))
    fixture.service.events.append(ahead); organizer.render()
    try check("⌘↵ starts today's next block", shell.handleKey(command("\r")) && organizer.openSession?.objective == "Repasar")
    _ = shell.handleKey(command("p")); let paused = organizer.openSession?.phase
    _ = shell.handleKey(command("p"))
    try check("⌘P pauses and resumes", paused == "paused" && organizer.openSession?.phase == "running")
    try fixture.runtime.commands.finish(); if organizer.openSession != nil { try fixture.runtime.commands.finish() }
    fixture.service.events = []; organizer.render()
    capture.text = "Comprar pilas mañana"
    capture.confirm()
    try check("⌘K creates the task in its origin through the engine, with the day read out of its title",
        spin { source.items.values.contains { $0.title == "Comprar pilas" && $0.due == TaskDue(date: tomorrowKey) } }
        && { if case let .create(title, due, origin, parent, _, _, _)? = source.writes.last?.change { title == "Comprar pilas" && due?.date == tomorrowKey && origin == .todoist && parent == nil } else { false } }())
    try check("The created task joins the column", spin { organizer.tasks.items.contains { $0.title == "Comprar pilas" } })
    spin { !shell.view.undoButton.isHidden }
    shell.undoNotice()
    try check("Undo removes the created task from its origin", spin { !source.items.values.contains { $0.title == "Comprar pilas" } })
    // With no calendar to write to, what carries an hour is kept as a task with its day and hour.
    try fixture.runtime.calendar.configure(enabled: false, destination: "work", visibleIDs: ["work"]); organizer.render()
    capture.text = "Dentista mañana a las 10"; capture.confirm()
    try check("Without a calendar a block is kept as a dated task, and it is said", spin {
        source.items.values.contains { $0.title == "Dentista" && $0.due == TaskDue(date: tomorrowKey, time: "10:00") } && shell.view.notice.stringValue.hasPrefix("Sin calendario") })
    shell.undoNotice()
    spin { !source.items.values.contains { $0.title == "Dentista" } }
    try fixture.runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"]); organizer.render()
    // The page in front goes with the task, late or never without holding the field; undoing takes both.
    let page = CaptureLink(url: "https://github.com/a", title: "Mi repositorio")
    var asked = 0, slow: CheckedContinuation<CaptureLink?, Never>?
    organizer.services.frontPage = { asked += 1; return { await withCheckedContinuation { next in DispatchQueue.main.async { slow = next } } } }
    organizer.openCapture()
    let noted = asked == 1 && capture.link == nil
    capture.text = "Revisar esto"; spin { slow != nil }; slow?.resume(returning: page)
    try check("The capture opens at once and the page arrives apart", noted && spin { capture.link == page } && capture.text == "Revisar esto")
    capture.confirm()
    try check("The link is saved in the task's notes and the row can open it", spin { source.items.values.contains { $0.title == "Revisar esto" && $0.notes == page.url } && organizer.tasks.items.contains { $0.title == "Revisar esto" && $0.link == page.url } })
    var urls: [URL] = []; organizer.openURL = { urls.append($0) }
    organizer.screen.column.onOpenLink(organizer.tasks.items.first { $0.title == "Revisar esto" }?.id ?? "")
    try check("«Abrir» opens it", urls.map(\.absoluteString) == [page.url])
    spin { shell.view.undoButton.title == "Deshacer" && !shell.view.undoButton.isHidden }; shell.undoNotice()
    try check("Undoing the capture leaves nothing", spin { !source.items.values.contains { $0.title == "Revisar esto" } })
    slow = nil; organizer.openCapture(); spin { slow != nil }; let earlier = slow
    organizer.services.frontPage = { nil }; organizer.openCapture(); earlier?.resume(returning: page)
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    try check("A page read for an earlier capture is not put in this one", capture.link == nil)

    // A birthday goes to Reminders as a yearly reminder; without access it is a dated task instead (the parser's rule).
    let reminders = TaskSourceFake(origin: .reminders, key: "reminders", items: [])
    try check("Without Reminders the field knows it cannot keep birthdays", !capture.context.birthdays)
    organizer.services.sources.append(reminders); organizer.services.destinations = [DesktopOrganizer.remindersDestination]
    organizer.tasks.replace(TaskSyncEngine(store: organizer.tasks.store, sources: organizer.services.sources, now: organizer.now, calendar: calendar, sleep: shortPause))
    organizer.openCapture()
    capture.text = "Cumpleaños de Luis mañana"; capture.confirm()
    try check("A birthday is written to Reminders to repeat every year", spin { reminders.writes.contains {
        if case let .create(title, due, .reminders, _, place, _, _) = $0.change { title == "Cumpleaños de Luis" && due?.date == tomorrowKey && place == TaskRepeat.yearly } else { false } } })
    spin { shell.view.notice.stringValue == "Te lo recordaré cada año." }
    shell.undoNotice()
    try check("Its undo removes it", spin { reminders.items.isEmpty })
    try check("⌘K knows the projects of the open tasks", Set(capture.context.projects.map(\.name)).isSuperset(of: ["Universidad", "Tienda", "Personal"])
        && capture.context.projects.allSatisfy { $0.destination.label.hasPrefix("Todoist · ") })
    capture.text = "Ensayar 30 min"; capture.confirm()
    try check("Without an hour «30 min» is part of the title: no length is noted anywhere", spin {
        source.items.values.contains { $0.title == "Ensayar 30 min" && $0.estimateMinutes == nil } })
    capture.text = "Comprar cables #tienda"
    capture.chosenPriority = 1
    capture.confirm()
    try check("⌘K creates in the project's origin and saves its priority through the engine", spin {
        source.items.values.contains { $0.title == "Comprar cables" && $0.priority == 1 } })
    // Its own notice: the one of the task just before may still be up.
    spin { shell.view.notice.stringValue.contains("Tienda") && !shell.view.undoButton.isHidden }
    shell.undoNotice()
    try check("One undo removes the task created with its priority", spin { !source.items.values.contains { $0.title == "Comprar cables" } })
    // A project's tasks live in a Todoist project: «#» writes there, not in the default list.
    for (id, item) in source.items where item.project == "Tienda" { source.items[id]?.placeID = "p-tienda/sec" }
    var refreshed = false
    Task { await organizer.refresh(); refreshed = true }
    spin { refreshed }
    organizer.openCapture()
    try check("«#» offers the project with its Todoist project", capture.context.projects.first { $0.name == "Tienda" }?.place == "p-tienda")
    capture.text = "Revisar logo #tie"
    try check("«#tie» lists Tienda to pick", capture.lines.first?.title == "Tienda")
    capture.confirm()
    try check("Picking completes the tag without creating", capture.text == "Revisar logo #Tienda " && !source.items.values.contains { $0.title == "Revisar logo" })
    capture.confirm()
    try check("The task is created inside the project's Todoist project", spin {
        source.writes.contains { if case let .create(title, _, _, _, place, _, _) = $0.change { title == "Revisar logo" && place == "p-tienda" } else { false } } })
    spin { !shell.view.undoButton.isHidden }
    shell.undoNotice()
    spin { !source.items.values.contains { $0.title == "Revisar logo" } }
    let previousMode = organizer.mode, previousDate = organizer.anchor
    capture.onOpenResult(CaptureRow(id: t4, title: "Preparar demo", detail: ""))
    try check("A search result takes the planner to the task's day", RoutineDays.key(organizer.anchor, calendar) == tomorrowKey && organizer.mode == .day
        && screen.planner.state.anchor == organizer.anchor)
    try check("Search locates the chosen ID, not just its day", screen.column.rows[t4] != nil && screen.planner.relatedTask == t4)
    try check("First run guides setup, reconnect and creation separately", DesktopOrganizer.firstAction("off")?.contains("Configurar") == true
        && DesktopOrganizer.firstAction("signin")?.contains("Reconectar") == true && DesktopOrganizer.firstAction("ready") == "+ Crear un bloque"
        && DesktopOrganizer.firstAction("loading") == nil)
    let beforePlan = fixture.service.events
    try check("An empty day offers a first block before any history", screen.planner.emptyAction == "+ Crear un bloque")
    screen.planner.onFirstBlock()
    try check("A first block opens a one-hour composition draft", organizer.composing?.title == ""
        && organizer.composing.map { $0.end.timeIntervalSince($0.start) } == 3600)
    organizer.cancelComposing(offerRecovery: false)
    screen.column.onPlan?(t4)
    try check("Plan opens composition with the task checked on its day", organizer.composing?.tasks == [t4]
        && organizer.composing.map { calendar.isDate($0.start, inSameDayAs: organizer.anchor) } == true)
    organizer.cancelComposing(offerRecovery: false)
    try check("Cancel is inert, then Escape restores the previous context", organizer.composing == nil && screen.blockEditor == nil && fixture.service.events == beforePlan
        && screen.column.onReturnFromResult() && organizer.mode == previousMode && organizer.anchor == previousDate)
    organizer.anchor = fixture.today; organizer.render()

    // «Preparar bloque» from now; the notch carries its title; when it ends Deep Work offers
    // to mark the task done.
    setClock(fixture.at(19, 30))
    organizer.startTask(t1, minutes: 60)
    organizer.commitComposing()
    try check("The notch shows the block name, with the task still in focus", shell.presentation.objective == "Universidad" && organizer.activeTask == t1
        && shell.presentation.planned == "1 h"
        && fixture.runtime.sessions.snapshot().active?.phase == "running")
    setClock(fixture.at(20, 5))
    try fixture.runtime.commands.finish()
    organizer.sessionChanged(); organizer.render()
    try check("Ending it offers to mark the task done", shell.view.undoButton.title == "Marcar hecha" && !shell.view.undoButton.isHidden
        && shell.view.notice.stringValue.contains("Práctica 4 de Danza") && source.items["t1"]?.completed == false)
    try check("Ending a session asks nothing else in the notch", shell.notchNotice == nil)
    try check("Once there is a session no day offers a first block", screen.planner.emptyAction == nil)
    shell.undoNotice()
    try check("«Marcar hecha» completes the task in its origin", spin { source.items["t1"]?.completed == true })
    try check("…and offers its undo", spin { shell.view.undoButton.title == "Deshacer" && !shell.view.undoButton.isHidden })
    shell.undoNotice()
    try check("Undo reopens the task in its origin", spin { source.items["t1"]?.completed == false })

    for (name, size) in [("normal", NSSize(width: 1440, height: 900)), ("compact", NSSize(width: 960, height: 600))] {
        let url = root.appendingPathComponent("organizer-bar-\(name).png")
        try fixture.render(size, to: url)
        try check("Organizer \(name) keeps its date inside the window",
            screen.title.frame.maxX <= size.width - 16 + 0.5 && !screen.planner.isHidden && FileManager.default.fileExists(atPath: url.path))
    }
    let stateFile = fixture.directory.appendingPathComponent("organizer-state.json")
    let stored = try JSONDecoder().decode(OrganizerState.self, from: Data(contentsOf: stateFile))
    try check("The session's task link is saved with the organizer state", stored.sessionTasks.values.contains(t1))
    setClock(fixture.at(14)); organizer.anchor = fixture.today; organizer.render()

    // «Ajustes»: the calendar chooser plus tokens (saved only on «Guardar»).
    try check("«Ajustes» (⌘,) has no button: its popover points at the window's corner", shell.settingsAnchor.view === shell.view)
    screen.onSettings()
    let panel = shell.calendarPopover?.contentViewController?.view as? OrganizerSettingsPanel
    shell.calendarPopover?.close(); panel?.layoutSubtreeIfNeeded()
    try check("«Ajustes» opens on «Calendarios» with the chooser filling the tab", panel?.tab == .calendars
              && panel?.calendars.isHidden == false && panel?.generalScroll.isHidden == true && (panel?.calendars.frame.width ?? 0) >= 560)
    panel?.show(.general)
    try check("«General» keeps the tokens and the day", panel?.tab == .general && panel?.generalScroll.isHidden == false && panel?.calendars.isHidden == true)
    if let chooser = panel?.calendars {
        chooser.layoutSubtreeIfNeeded()
        let note = chooser.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == DesktopOrganizer.calendarNote }
        let status = chooser.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue.hasPrefix("Conectado") || $0.stringValue.hasPrefix("Acceso") || $0.stringValue.hasPrefix("Sin conectar") }
        try check("Ajustes › Calendarios says what Google receives, under the connection status", note != nil && !note!.isHidden
                  && status.map { note!.frame.minY >= $0.frame.maxY } != false && chooser.bounds.contains(note!.frame))
    } else { try check("Ajustes › Calendarios says what Google receives", false) }
    let permits = PermitsFake(); organizer.services.frontPermits = permits
    try organizerFrontSettingsChecks(organizer, permits, check)
    let view = organizer.settingsView()
    view.todoist.stringValue = "typed-token"
    try check("Typing a token saves nothing", fixture.tokens.saved.isEmpty)
    view.todoistSave.performClick(nil)
    try check("«Guardar» saves the Todoist token once", fixture.tokens.saved.count == 1 && fixture.tokens.saved[0].0 == .todoist
        && fixture.tokens.saved[0].1 == "typed-token" && view.todoist.stringValue.isEmpty && view.status.stringValue.contains("llavero"))
    try check("Without organizer.json, Notion says it is not configured", view.notion.isEmpty
        && view.subviews.contains { ($0 as? NSTextField)?.stringValue.contains("Notion: sin configurar") == true })
    try check("«General» has no assistant section", !view.subviews.contains { ($0 as? NSTextField)?.stringValue.contains("MCP") == true }
        && !view.subviews.contains { ($0 as? NSTextField)?.stringValue.contains("Cierre del día") == true })
    // The popover draws the background in the app; the snapshot gives the view the same window colour.
    let fresh = PermitsFake(); fresh.states["helium"] = .allowed; organizer.services.frontPermits = fresh
    let shot = organizer.settingsPanel(calendar: calendarSettingsView(controller: fixture.runtime.calendar, note: DesktopOrganizer.calendarNote))
    shot.general.show(view.status.stringValue)
    let appearance = NSAppearance(named: .darkAqua)!, backdrop = NSView(frame: shot.bounds)
    backdrop.appearance = appearance; backdrop.wantsLayer = true
    appearance.performAsCurrentDrawingAppearance { backdrop.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
    backdrop.addSubview(shot)
    try snapshot(backdrop, root.appendingPathComponent("organizer-settings.png"))
    spin { shot.general.frontRows.allSatisfy { $0.permit != nil } }
    shot.show(.general); shot.layoutSubtreeIfNeeded()
    try snapshot(backdrop, root.appendingPathComponent("organizer-settings-general.png"))
    try check("«Ajustes» fits its controls inside the view", shot.general.subviews.allSatisfy { $0.isHidden || shot.general.bounds.contains($0.frame) })

    // organizer.json: mappings take NotionDatabaseMapping's defaults; a missing file is «sin configurar».
    let configURL = root.appendingPathComponent("organizer.json")
    try check("A missing organizer.json leaves Notion off", OrganizerConfiguration.load(configURL) == .missing)
    try Data("""
    {"notion": [{"workspace": "personal", "databases": [{"databaseID": "db1", "titleProperty": "Nombre", "dateProperty": "Fecha",
      "statusProperty": "Estado", "doneValue": "Hecho", "openValue": "Pendiente"}]}],
     "todoist": {"createProjectID": null, "createSectionID": null}}
    """.utf8).write(to: configURL)
    if case let .loaded(config) = OrganizerConfiguration.load(configURL), let mapping = config.notion.first?.databases.first {
        try check("organizer.json decodes with the mapping defaults", config.notion.first?.workspace == "personal" && mapping.statusKind == .status
            && mapping.deepWorkIDProperty == "Deep Work id" && mapping.dateProperty == "Fecha" && config.todoist.createProjectID == nil)
    } else { try check("organizer.json decodes with the mapping defaults", false) }
    try Data(#"{"notion": [{"workspace": "personal", "databases": [{"titleProperty": "Nombre"}]}]}"#.utf8).write(to: configURL)
    try check("An invalid organizer.json says what is missing", OrganizerConfiguration.load(configURL) == .invalid("falta «databaseID»"))

    // A file written for the retired assistant still loads: its «assistant» key is ignored and the file is left as it was.
    let legacy = Data(#"{"notion": [], "assistant": {"notes": [{"scope": "Bazar", "path": "/tmp/x.md"}], "meetings": {"workspace": "tienda", "databaseID": "r"}}}"#.utf8)
    try legacy.write(to: configURL)
    if case .loaded = OrganizerConfiguration.load(configURL) {
        try check("organizer.json with the old «assistant» key loads and is never rewritten", (try? Data(contentsOf: configURL)) == legacy)
    } else { try check("organizer.json with the old «assistant» key loads and is never rewritten", false) }
    // A state file from before (with «closeDay», «gestorPlans», the day review, distractions, the usage strip and the
    // mobile inbox) loads without losing what still counts.
    let old = Data("""
    {"sessionTasks": {"s1": "todoist:t1"}, "blockTasks": {"b1": [{"taskID": "todoist:t2", "minutes": 30, "outcome": "partial"}]},
     "dayReview": {"day": "2026-11-15", "closed": true}, "usageStrip": true, "importedCaptures": ["c1"],
     "distractions": {"apps": []}, "distractionAllowed": {"s1": ["com.burbn.instagram"]},
     "closeDay": {"day": "2026-11-15", "minutes": 1200, "status": "folded"},
     "gestorPlans": {"2026-11-15": {"status": "applied"}}}
    """.utf8)
    let oldState = try? JSONDecoder().decode(OrganizerState.self, from: old)
    try check("An old organizer-state.json with retired keys keeps its session and block links",
        oldState?.sessionTasks == ["s1": "todoist:t1"] && oldState?.blockTasks == ["b1": [BlockTask(taskID: "todoist:t2", minutes: 30, outcome: "partial")]])
    // ▶ while a block runs: the task joins that block (un bloque = una sesión), no offer, no second session.
    if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }
    organizer.sessionChanged(); organizer.render()
    organizer.startTask(t1, minutes: 30)
    organizer.commitComposing()
    let first = fixture.runtime.sessions.snapshot().active?.id
    organizer.startTask(t4, minutes: 20)
    try check("▶ on another task while a block runs switches it in: same session, no «Terminar y cambiar»",
              first != nil && fixture.runtime.sessions.snapshot().active?.id == first && organizer.activeTask == t4
              && shell.view.undoButton.title != "Terminar y cambiar")
    try fixture.runtime.commands.finish(); organizer.sessionChanged(); organizer.render()
    // A free timer is still named before a block replaces it.
    try fixture.runtime.commands.start(objective: "Repaso libre")
    let freeID = organizer.openSession?.id
    organizer.startTask(t4, minutes: 20)
    try check("A task never attaches to a free timer", freeID != nil && organizer.openSession?.id == freeID
        && organizer.activeTask == nil && organizer.composing == nil)
    // The planner's block ▶ takes the same path: the open session is named and switched, never a dead end.
    let block = try fixture.runtime.calendar.create(title: "Bloque de Danza", start: CalendarDates.text(fixture.at(15)), end: CalendarDates.text(fixture.at(16)),
        kind: "deep", url: OrganizerPlan.blockURL(taskID: t1))
    organizer.render()
    let beforeBlock = fixture.runtime.sessions.snapshot().active?.id
    organizer.startBlock(block.eventID)
    try check("A planner block ▶ with a session open offers «Terminar y cambiar» without touching it",
              shell.view.undoButton.title == "Terminar y cambiar" && !shell.view.undoButton.isHidden
              && fixture.runtime.sessions.snapshot().active?.id == beforeBlock)
    shell.undoNotice()
    // The session takes the block's own name (the calendar's), and the task stays linked to it.
    try check("«Terminar y cambiar» from a block finishes the open session and starts the block for its task", spin {
        fixture.runtime.sessions.snapshot().active?.objective == "Bloque de Danza"
    } && fixture.runtime.sessions.records().contains { $0.id == beforeBlock && $0.phase == "finished" }
      && fixture.runtime.sessions.snapshot().active.flatMap { organizer.state.sessionTasks[$0.id] } == t1)
    fixture.service.events.removeAll { $0.eventID == block.eventID }
    try fixture.runtime.commands.finish()
    try check("Day fixtures stay hidden", !fixture.window.window.isVisible && !NSApp.isActive)
}
