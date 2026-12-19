import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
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

    // ⌘K: the capture panel with the organizer's tasks; its answers go through the engine and routines.
    var presented: [CapturePanelView] = []
    organizer.presentCapture = { presented.append($0) }
    try check("⌘K opens the capture panel with the open tasks to search", shell.handleKey(command("k")) && presented.count == 1
        && presented[0] === capture && capture.rows.contains { $0.id == t4 && $0.detail == "Todoist · CutMax" }
        && capture.context.defaultDestination.label == "Todoist")
    capture.text = "Comprar pilas mañana"
    capture.confirm()
    let created = spin { source.items.values.contains { $0.title == "Comprar pilas" } }
    let createWrite = source.writes.last
    try check("⌘K creates the task in its origin through the engine, with its day", created
        && { if case let .create(title, due, origin, parent)? = createWrite?.change { title == "Comprar pilas" && due?.date == tomorrowKey && origin == .todoist && parent == nil } else { false } }())
    try check("The created task joins the column", spin { organizer.tasks.items.contains { $0.title == "Comprar pilas" } })
    spin { !shell.view.undoButton.isHidden }
    shell.undoNotice()
    try check("Undo removes the created task from its origin", spin { !source.items.values.contains { $0.title == "Comprar pilas" } })
    try check("⌘K knows the projects of the open tasks", Set(capture.context.projects.map(\.name)).isSuperset(of: ["Universidad", "CutMax", "Personal"])
        && capture.context.projects.allSatisfy { $0.destination.label == "Todoist" })
    capture.text = "Comprar cables mañana #cutmax 45 min"
    capture.confirm()
    try check("⌘K creates in the project's origin and saves its duration through the engine", spin {
        source.items.values.contains { $0.title == "Comprar cables" && $0.estimateMinutes == 45 && $0.due?.date == tomorrowKey } })
    spin { !shell.view.undoButton.isHidden }
    shell.undoNotice()
    try check("One undo removes the task created with its duration", spin { !source.items.values.contains { $0.title == "Comprar cables" } })
    capture.text = "Meditar cada día 7:30"
    capture.confirm()
    try check("⌘K creates a routine in RoutinesDomain", organizer.routines.routines.contains { $0.title == "Meditar" && $0.startMinutes == 7 * 60 + 30 })
    shell.undoNotice()
    try check("Routine creation has undo", !organizer.routines.routines.contains { $0.title == "Meditar" })
    let previousTab = screen.column.tab, previousMode = organizer.mode, previousDate = organizer.anchor
    capture.onOpenResult(CaptureRow(id: t4, title: "Preparar demo", detail: ""))
    try check("A search result takes the planner to the task's day", RoutineDays.key(organizer.anchor, calendar) == tomorrowKey && organizer.mode == .day
        && screen.planner.state.anchor == organizer.anchor)
    try check("Search locates the chosen ID, not just its day", screen.column.rows[t4] != nil && screen.planner.relatedTask == t4)
    try check("First run guides setup, reconnect and creation separately", DesktopOrganizer.firstAction("off")?.contains("Configurar") == true
        && DesktopOrganizer.firstAction("signin")?.contains("Reconectar") == true && DesktopOrganizer.firstAction("ready") == "+ Crear un bloque"
        && DesktopOrganizer.firstAction("loading") == nil)
    let beforePlan = fixture.service.events
    screen.planner.onFirstBlock()
    try check("A first block is a one-hour draft", screen.blockEditor?.draft.title == ""
        && screen.blockEditor.map { $0.draft.end.timeIntervalSince($0.draft.start) } == 3600)
    screen.blockEditor?.onCancel()
    screen.column.onPlan?(t4)
    try check("Plan offers the same linked task in the editor", screen.blockEditor?.draft.task?.id == t4
        && screen.blockEditor.map { calendar.isDate($0.draft.start, inSameDayAs: organizer.anchor) } == true)
    screen.blockEditor?.onCancel()
    try check("Cancel is inert, then Escape restores the previous context", screen.blockEditor == nil && fixture.service.events == beforePlan
        && screen.column.onReturnFromResult() && screen.column.tab == previousTab && organizer.mode == previousMode && organizer.anchor == previousDate)
    organizer.anchor = fixture.today; organizer.render()

    // Notch timer of a task: the session carries the task title; when it ends Deep Work offers to mark it done.
    setClock(fixture.at(19, 30))
    organizer.startTask(t1, minutes: 60)
    try check("A task session shows the task title and its progress in the notch", shell.presentation.objective == "Práctica 4 de Redes"
        && shell.presentation.progressMinutes == "0 / 60 min"
        && fixture.runtime.sessions.snapshot().active?.phase == "running")
    setClock(fixture.at(20, 5))
    try fixture.runtime.commands.finish()
    try check("Ending a task session offers to mark the task done", shell.view.undoButton.title == "Marcar hecha" && !shell.view.undoButton.isHidden
        && shell.view.notice.stringValue.contains("Práctica 4 de Redes") && source.items["t1"]?.completed == false)
    try check("Ending a session asks nothing else in the notch", shell.notchNotice == nil)
    shell.undoNotice()
    try check("«Marcar hecha» completes the task in its origin", spin { source.items["t1"]?.completed == true })
    try check("…and offers its undo", spin { shell.view.undoButton.title == "Deshacer" && !shell.view.undoButton.isHidden })
    shell.undoNotice()
    try check("Undo reopens the task in its origin", spin { source.items["t1"]?.completed == false })

    // The bar holds no assistant: today, ‹ ›, the notice, the gear and the theme, at both widths.
    for (name, size) in [("normal", NSSize(width: 1440, height: 900)), ("compact", NSSize(width: 960, height: 600))] {
        let url = root.appendingPathComponent("organizer-bar-\(name).png")
        try fixture.render(size, to: url)
        try check("Bar \(name) keeps the theme button inside the window and the view switch on the calendar card",
            screen.theme.frame.maxX <= size.width - 16 + 0.5
            && screen.segments.frame.maxX <= screen.planner.frame.maxX && screen.title.frame.maxX <= screen.segments.frame.minX
            && !screen.planner.isHidden && FileManager.default.fileExists(atPath: url.path))
    }
    let stateFile = fixture.directory.appendingPathComponent("organizer-state.json")
    let stored = try JSONDecoder().decode(OrganizerState.self, from: Data(contentsOf: stateFile))
    try check("The session's task link is saved with the organizer state", stored.sessionTasks.values.contains(t1))
    setClock(fixture.at(14)); organizer.anchor = fixture.today; organizer.render()

    // «Ajustes»: the calendar chooser plus tokens (saved only on «Guardar») and the distractions.
    try check("The settings menu item reads «Ajustes…» with the organizer", shell.settingsTitle == "Ajustes…")
    try check("«Ajustes» opens from a visible view while the single screen hides «⋯»",
              shell.view.more.isHidden && !shell.settingsAnchor.view.isHidden)
    try check("The bar's gear opens «Ajustes» and the popover points at it", shell.settingsButton === screen.settings && !screen.settings.isHidden
              && screen.settings.frame.maxX <= screen.theme.frame.minX && screen.accessibilityChildren()?.contains { ($0 as? NSView) === screen.settings } == true)
    screen.settings.handler()
    let panel = shell.calendarPopover?.contentViewController?.view as? OrganizerSettingsPanel
    shell.calendarPopover?.close(); panel?.layoutSubtreeIfNeeded()
    try check("«Ajustes» opens on «Calendarios» with the chooser filling the tab", panel?.tab == .calendars
              && panel?.calendars.isHidden == false && panel?.general.isHidden == true && (panel?.calendars.frame.width ?? 0) >= 560)
    panel?.generalTab.performClick(nil)
    try check("«General» keeps the tokens and the day", panel?.tab == .general && panel?.general.isHidden == false && panel?.calendars.isHidden == true)
    if let chooser = panel?.calendars {
        chooser.layoutSubtreeIfNeeded()
        let note = chooser.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == DesktopOrganizer.calendarNote }
        let status = chooser.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue.hasPrefix("Conectado") || $0.stringValue.hasPrefix("Acceso") || $0.stringValue.hasPrefix("Sin conectar") }
        try check("Ajustes › Calendarios says what Google receives, under the connection status", note != nil && !note!.isHidden
                  && status.map { note!.frame.minY >= $0.frame.maxY } != false && chooser.bounds.contains(note!.frame))
    } else { try check("Ajustes › Calendarios says what Google receives", false) }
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
    for dark in [false, true] {
        // The popover draws the background in the app; the snapshot gives the view the same window colour.
        // The calendar chooser follows the app theme, so each appearance gets the view as the app would build it.
        shell.chooseAppearance(dark ? .dark : .light)
        let shot = organizer.settingsPanel(calendar: fixture.app.calendar.settingsView(note: DesktopOrganizer.calendarNote))
        shot.general.show(view.status.stringValue)
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!, backdrop = NSView(frame: shot.bounds)
        backdrop.appearance = appearance; backdrop.wantsLayer = true
        appearance.performAsCurrentDrawingAppearance { backdrop.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
        backdrop.addSubview(shot)
        let url = root.appendingPathComponent("organizer-settings-\(dark ? "dark" : "light").png")
        try snapshot(backdrop, url)
        shot.show(.general); shot.layoutSubtreeIfNeeded()
        let general = root.appendingPathComponent("organizer-settings-general-\(dark ? "dark" : "light").png")
        try snapshot(backdrop, general)
        try check("«Ajustes» \(dark ? "dark" : "light") fits its controls inside the view", shot.general.subviews.allSatisfy { $0.isHidden || shot.general.bounds.contains($0.frame) }
            && FileManager.default.fileExists(atPath: url.path) && FileManager.default.fileExists(atPath: general.path))
    }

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
    let legacy = Data(#"{"notion": [], "assistant": {"notes": [{"scope": "Budgy", "path": "/tmp/x.md"}], "meetings": {"workspace": "cutmax", "databaseID": "r"}}}"#.utf8)
    try legacy.write(to: configURL)
    if case .loaded = OrganizerConfiguration.load(configURL) {
        try check("organizer.json with the old «assistant» key loads and is never rewritten", (try? Data(contentsOf: configURL)) == legacy)
    } else { try check("organizer.json with the old «assistant» key loads and is never rewritten", false) }
    // A state file from before (with «closeDay» and «gestorPlans») loads without losing what still counts.
    let old = Data("""
    {"sessionTasks": {"s1": "todoist:t1"}, "blockTasks": {"b1": [{"taskID": "todoist:t2", "minutes": 30, "outcome": "partial"}]},
     "dayReview": {"day": "2026-11-15", "closed": true},
     "closeDay": {"day": "2026-11-15", "minutes": 1200, "status": "folded"},
     "gestorPlans": {"2026-11-15": {"status": "applied"}}}
    """.utf8)
    let oldState = try? JSONDecoder().decode(OrganizerState.self, from: old)
    try check("An old organizer-state.json with «closeDay» and «gestorPlans» keeps its session and block links and the day review",
        oldState?.sessionTasks == ["s1": "todoist:t1"] && oldState?.blockTasks == ["b1": [BlockTask(taskID: "todoist:t2", minutes: 30, outcome: "partial")]]
        && oldState?.dayReview == DayReviewState(day: "2026-11-15", closed: true))
    // ▶ while another session is open: the notice offers «Terminar y cambiar» instead of a dead end.
    if fixture.runtime.sessions.snapshot().active != nil { try fixture.runtime.commands.finish() }
    organizer.startTask(t1, minutes: 30)
    organizer.startTask(t4, minutes: 20)
    try check("▶ with a session open names it and offers to switch, without touching it",
              shell.view.undoButton.title == "Terminar y cambiar" && !shell.view.undoButton.isHidden
              && shell.view.notice.stringValue.contains("Práctica 4 de Redes") && shell.view.notice.stringValue.contains("Preparar demo")
              && fixture.runtime.sessions.snapshot().active?.objective == "Práctica 4 de Redes"
              && fixture.runtime.sessions.snapshot().active?.phase == "running")
    let switched = fixture.runtime.sessions.snapshot().active?.id
    shell.undoNotice()
    try check("«Terminar y cambiar» saves the open session and starts the new one linked to its task", spin {
        fixture.runtime.sessions.snapshot().active?.objective == "Preparar demo"
    } && fixture.runtime.sessions.records().contains { $0.id == switched && $0.phase == "finished" }
      && fixture.runtime.sessions.snapshot().active.flatMap { organizer.state.sessionTasks[$0.id] } == t4)
    try check("…and the finished task session still offers «Marcar hecha»", spin { shell.view.undoButton.title == "Marcar hecha" }
        && shell.view.notice.stringValue.contains("Práctica 4 de Redes"))
    // The planner's block ▶ takes the same path: the open session is named and switched, never a dead end.
    let block = try fixture.runtime.calendar.create(title: "Bloque de Redes", start: CalendarDates.text(fixture.at(15)), end: CalendarDates.text(fixture.at(16)),
        kind: "deep", url: OrganizerPlan.blockURL(taskID: t1))
    organizer.render()
    let beforeBlock = fixture.runtime.sessions.snapshot().active?.id
    organizer.startBlock(block.eventID)
    try check("A planner block ▶ with a session open offers «Terminar y cambiar» without touching it",
              shell.view.undoButton.title == "Terminar y cambiar" && !shell.view.undoButton.isHidden
              && fixture.runtime.sessions.snapshot().active?.id == beforeBlock)
    shell.undoNotice()
    try check("«Terminar y cambiar» from a block finishes the open session and starts the block for its task", spin {
        fixture.runtime.sessions.snapshot().active?.objective == "Práctica 4 de Redes"
    } && fixture.runtime.sessions.records().contains { $0.id == beforeBlock && $0.phase == "finished" }
      && fixture.runtime.sessions.snapshot().active.flatMap { organizer.state.sessionTasks[$0.id] } == t1)
    fixture.service.events.removeAll { $0.eventID == block.eventID }
    try fixture.runtime.commands.finish()
    try check("Day fixtures stay hidden", !fixture.window.window.isVisible && !NSApp.isActive)
}
