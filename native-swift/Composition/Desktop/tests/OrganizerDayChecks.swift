import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
import RoutinesDomain
import AssistantDomain
@testable import AssistantUI
@testable import CaptureUI
import DeepWorkMCP
import TasksAdapter
@testable import AppShell

/// ⌘K capture, «Cerrar el día», the notch's «Marcar hecha», the MCP channel and «Ajustes», with fakes: the panel is
/// never presented, the server never listens and no token reaches the keychain.
@MainActor func organizerDayChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let ai = AssistantFake()
    ai.answer("De acuerdo.")
    let fixture = try OrganizerFixture(root.appendingPathComponent("day"), assistant: ai)
    try check("Day fixture starts", try fixture.start())
    let organizer = fixture.organizer, shell = fixture.app.shell!, screen = organizer.screen, source = fixture.source
    let capture = organizer.capture, calendar = Calendar.current
    let tomorrowKey = OrganizerFixture.day(fixture.today, 1)
    let t1 = fixture.taskID("t1"), t2 = fixture.taskID("t2"), t3 = fixture.taskID("t3"), t4 = fixture.taskID("t4")
    func setClock(_ date: Date) { fixture.clock.now = date.timeIntervalSince1970 * 1000 }
    func command(_ key: String) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: fixture.window.window.windowNumber,
            context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 40)!
    }

    // ⌘K: the capture panel with the organizer's tasks; its answers go through the engine, routines and the AI.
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
    capture.onOpenResult(CaptureRow(id: t4, title: "Preparar demo", detail: ""))
    try check("A search result takes the planner to the task's day", RoutineDays.key(organizer.anchor, calendar) == tomorrowKey && organizer.mode == .day
        && screen.planner.state.anchor == organizer.anchor)
    capture.onAsk("¿Cuánto trabajé esta semana?")
    try check("A question from ⌘K goes to the AI's question flow", spin { ai.turns.last?.0 == .question }
        && ai.turns.last?.2.last?.text == "¿Cuánto trabajé esta semana?" && screen.aiOpen)
    organizer.setAIOpen(false)
    organizer.anchor = fixture.today; organizer.render()

    // Notch timer of a task: the session carries the task title; when it ends Deep Work offers to mark it done.
    try check("Close day waits before its time", organizer.state.closeDay.status == .waiting && shell.notchNotice == nil
        && !screen.closeDayOpen)
    setClock(fixture.at(19, 30))
    organizer.startTask(t1, minutes: 60)
    try check("A task session shows the task title and its progress in the notch", shell.presentation.objective == "Práctica 4 de Redes"
        && shell.presentation.progressMinutes == "0 / 60 min"
        && fixture.runtime.sessions.snapshot().active?.phase == "running")
    setClock(fixture.at(20, 5))
    organizer.advanceCloseDay()
    try check("A session running at the close time is left to end first", organizer.state.closeDay.status == .waiting && shell.notchNotice == nil)
    try fixture.runtime.commands.finish()
    try check("Ending a task session offers to mark the task done", shell.view.undoButton.title == "Marcar hecha" && !shell.view.undoButton.isHidden
        && shell.view.notice.stringValue.contains("Práctica 4 de Redes") && source.items["t1"]?.completed == false)
    try check("The close is offered when that session ends", organizer.state.closeDay.status == .pending
        && shell.notchNotice?.text == "¿Cerramos el día?" && shell.notchNotice?.fold == "Más tarde")
    try check("While offered, «Cerrar el día» carries its dot (Claude's chip) and ⌘K offers it", screen.closeDayOpen && capture.closeDayAvailable)
    shell.undoNotice()
    try check("«Marcar hecha» completes the task in its origin", spin { source.items["t1"]?.completed == true })
    try check("…and offers its undo", spin { shell.view.undoButton.title == "Deshacer" && !shell.view.undoButton.isHidden })
    shell.undoNotice()
    try check("Undo reopens the task in its origin", spin { source.items["t1"]?.completed == false })

    // «Cerrar el día»: fold, persistence, expiry at the next day's start, open from Claude.
    for (name, size) in [("normal", NSSize(width: 1440, height: 900)), ("compact", NSSize(width: 960, height: 600))] {
        let url = root.appendingPathComponent("organizer-closeday-\(name).png")
        try fixture.render(size, to: url)
        try check("Close-day bar \(name) has no close buttons and keeps Claude inside the bar", screen.claude.frame.maxX <= size.width - 16 + 0.5
            && screen.segments.frame.maxX <= screen.planner.frame.maxX && screen.title.frame.maxX <= screen.segments.frame.minX
            && FileManager.default.fileExists(atPath: url.path))
    }
    shell.notchNotice?.onFold()
    try check("«Más tarde» folds the notch notice and keeps the close offered", organizer.state.closeDay.status == .folded
        && shell.notchNotice == nil && screen.closeDayOpen)
    let present = organizer.presentCapture
    let stateFile = fixture.directory.appendingPathComponent("organizer-state.json")
    let stored = try JSONDecoder().decode(OrganizerState.self, from: Data(contentsOf: stateFile))
    try check("The close-day state is saved with the organizer state, beside the session links", stored.closeDay.status == .folded
        && stored.sessionTasks.values.contains(t1))
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: fixture.today)!
    setClock(calendar.date(bySettingHour: 7, minute: 59, second: 0, of: tomorrow)!); organizer.advanceCloseDay()
    try check("After midnight the close is still the previous day's", organizer.state.closeDay.status == .folded)
    setClock(calendar.date(bySettingHour: 8, minute: 0, second: 0, of: tomorrow)!); organizer.advanceCloseDay()
    try check("The close expires when the next day's schedule starts", organizer.state.closeDay.status == .waiting
        && organizer.state.closeDay.day == tomorrowKey && !screen.closeDayOpen
        && { organizer.presentCapture = { _ in }; organizer.openCapture(); organizer.presentCapture = present; return !capture.closeDayAvailable }())
    setClock(calendar.date(bySettingHour: 20, minute: 30, second: 0, of: tomorrow)!); organizer.advanceCloseDay()
    try check("At the configured time with no session, the notch asks", organizer.state.closeDay.status == .pending && shell.notchNotice != nil)
    organizer.openCloseDay()
    try check("«Cerrar el día» opens the close flow in Claude and keeps the close open until it is answered", organizer.state.closeDay.status == .folded
        && spin { ai.turns.last?.0 == .closeDay } && shell.notchNotice == nil && screen.closeDayOpen && screen.aiOpen)
    composer(organizer).proposals.onDiscard()
    try check("Dismissing the close-day list answers the close", organizer.state.closeDay.status == .done && !screen.closeDayOpen)
    organizer.setAIOpen(false)
    try check("A wrong close-day time is refused", !organizer.setCloseDayTime("25:00") && organizer.state.closeDay.minutes == 20 * 60)
    let late = calendar.date(byAdding: .day, value: 2, to: fixture.today)!
    setClock(calendar.date(bySettingHour: 20, minute: 30, second: 0, of: late)!)
    _ = organizer.setCloseDayTime("21:00")
    try check("A later close-day time moves today's notice", organizer.state.closeDay.status == .waiting)
    setClock(calendar.date(bySettingHour: 21, minute: 1, second: 0, of: late)!); organizer.advanceCloseDay()
    capture.closeDayAvailable = false; organizer.presentCapture = { _ in }; organizer.openCapture()
    try check("⌘K offers «Cerrar el día» while the close is open", capture.closeDayAvailable)
    capture.onCloseDay()
    try check("«Cerrar el día» from ⌘K opens the same flow", spin { ai.turns.last?.0 == .closeDay && organizer.aiContext?.flow == .closeDay }
        && organizer.state.closeDay.status == .folded)
    organizer.finishSaving([:], steps: [])
    try check("Saving the close-day list answers the close", organizer.state.closeDay.status == .done)
    organizer.setAIOpen(false)
    setClock(fixture.at(14)); organizer.anchor = fixture.today; organizer.render()

    // MCP: read_day from the planner data, proposals into ProposalList (nothing written before «Guardar»).
    let mcp = organizer.mcpHandlers
    let worked = try fixture.runtime.calendar.create(title: "Llamar al gestor", start: CalendarDates.text(fixture.at(10)), end: CalendarDates.text(fixture.at(10, 30)),
        kind: "deep", url: OrganizerPlan.blockURL(taskID: t3))
    try fixture.finishedSession(from: worked, fixture.at(10), fixture.at(10, 25))
    fixture.service.events.removeAll { $0.eventID == worked.eventID }
    var day: MCPDay?, next: MCPDay?
    Task { day = try await mcp.readDay(MCPDate(fixture.today, timeZone: .current)) }
    spin { day != nil }
    Task { next = try await mcp.readDay(MCPDate(tomorrow, timeZone: .current)) }
    spin { next != nil }
    try check("MCP read_day lists the day's sessions from the ledger, those of a block too, and only that day's",
        day?.sessions.contains { $0.start == fixture.at(10) } == true && day?.sessions.contains { $0.taskID == t1 && $0.title == "Práctica 4 de Redes" } == true
        && next?.sessions.isEmpty == true)
    try check("MCP read_day lists the day's and overdue tasks, blocks, events, routines and sessions", Set(day?.tasks.map(\.id) ?? []).isSuperset(of: [t1, t2, t3])
        && !(day?.tasks.contains { $0.id == t4 } ?? true) && day?.routines.contains { $0.title == "Caminar" } == true
        && day?.tasks.first { $0.id == t2 }?.source == "Todoist")
    let writes = source.writes.count
    var sent = false
    Task {
        try await mcp.propose(MCPProposal(id: UUID(), receivedAt: Date(), summary: "Plan de Claude Code",
            content: .tasks([.postpone(taskID: t2, date: MCPDate(tomorrow, timeZone: .current)), .create(title: "Nueva", due: nil, estimateMinutes: nil, project: nil)])))
        sent = true
    }
    try check("An MCP proposal arrives in ProposalList, in the AI panel", spin { sent } && screen.aiOpen
        && composer(organizer).proposals.proposal?.items.map(\.kind) == [.setDue, .createTask] && composer(organizer).proposals.proposal?.rejected.isEmpty == true
        && source.writes.count == writes)
    try check("The MCP notice says it arrived", shell.view.notice.stringValue.contains("Propuesta recibida por MCP"))
    composer(organizer).proposals.save()
    try check("Saving the MCP proposal writes the new day and creates the task through the engine", spin { if case .saved = composer(organizer).proposals.saving { true } else { false } }
        && spin { source.items["t2"]?.due?.date == tomorrowKey && source.items.values.contains { $0.title == "Nueva" } })
    composer(organizer).proposals.onUndo()
    try check("Its undo reverts the day and removes the new task", spin { source.items["t2"]?.due?.date == OrganizerFixture.day(fixture.today, -3)
        && !source.items.values.contains { $0.title == "Nueva" } })
    sent = false
    Task {
        try await mcp.propose(MCPProposal(id: UUID(), receivedAt: Date(), summary: nil,
            content: .plan(date: MCPDate(tomorrow, timeZone: .current), blocks: [MCPPlannedBlock(title: "Demo", start: MCPTime(minutes: 10 * 60)!, end: MCPTime(minutes: 11 * 60)!, taskID: t4)])))
        sent = true
    }
    try check("A planned block of a task becomes a block proposal", spin { sent } && composer(organizer).proposals.proposal?.items.map(\.kind) == [.createBlock])
    composer(organizer).proposals.save()
    try check("Saving it creates the task's block in Google", spin { fixture.service.events.contains { OrganizerPlan.taskID(url: $0.url) == t4 } })
    composer(organizer).proposals.onUndo()
    spin { !fixture.service.events.contains { OrganizerPlan.taskID(url: $0.url) == t4 } }
    sent = false
    Task {
        try await mcp.propose(MCPProposal(id: UUID(), receivedAt: Date(), summary: nil,
            content: .plan(date: MCPDate(tomorrow, timeZone: .current), blocks: [MCPPlannedBlock(title: "Repaso semanal", start: MCPTime(minutes: 12 * 60)!, end: MCPTime(minutes: 13 * 60)!, taskID: nil)])))
        sent = true
    }
    try check("A planned block without a task becomes a block proposal with its own title", spin { sent }
        && composer(organizer).proposals.proposal?.items.first.map { $0.kind == .createBlock && $0.taskID == nil && $0.title == "Repaso semanal" } == true)
    composer(organizer).proposals.save()
    try check("Saving it creates that block in Google", spin { fixture.service.events.contains { $0.title == "Repaso semanal" && $0.url.isEmpty } })
    composer(organizer).proposals.onUndo()
    try check("…with undo", spin { !fixture.service.events.contains { $0.title == "Repaso semanal" } })
    organizer.setAIOpen(false)

    // «Ajustes»: the calendar chooser plus tokens (saved only on «Guardar»), the close-day time and the MCP command.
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
    try check("«General» keeps the tokens, the day and the MCP command", panel?.tab == .general && panel?.general.isHidden == false && panel?.calendars.isHidden == true)
    if let chooser = panel?.calendars {
        chooser.layoutSubtreeIfNeeded()
        let note = chooser.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == DesktopOrganizer.calendarNote }
        let status = chooser.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue.hasPrefix("Conectado") || $0.stringValue.hasPrefix("Acceso") || $0.stringValue.hasPrefix("Sin conectar") }
        try check("Ajustes › Calendarios says what Google receives, under the connection status", note != nil && !note!.isHidden
                  && status.map { note!.frame.minY >= $0.frame.maxY } != false && chooser.bounds.contains(note!.frame))
    } else { try check("Ajustes › Calendarios says what Google receives", false) }
    organizer.mcp = ("claude mcp add --transport http --scope user deep-work http://127.0.0.1:52731/mcp --header 'Authorization: Bearer s3cr3t-token'", "s3cr3t-token")
    var copied: [String] = []
    organizer.copyText = { copied.append($0) }
    let view = organizer.settingsView()
    view.todoist.stringValue = "typed-token"
    try check("Typing a token saves nothing", fixture.tokens.saved.isEmpty)
    view.todoistSave.performClick(nil)
    try check("«Guardar» saves the Todoist token once", fixture.tokens.saved.count == 1 && fixture.tokens.saved[0].0 == .todoist
        && fixture.tokens.saved[0].1 == "typed-token" && view.todoist.stringValue.isEmpty && view.status.stringValue.contains("llavero"))
    try check("Without organizer.json, Notion says it is not configured", view.notion.isEmpty
        && view.subviews.contains { ($0 as? NSTextField)?.stringValue.contains("Notion: sin configurar") == true })
    view.closeDay.stringValue = "21:30"; view.closeDaySave.performClick(nil)
    try check("The close-day time is saved from «Ajustes»", organizer.state.closeDay.minutes == 21 * 60 + 30 && view.status.stringValue.contains("21:30"))
    try check("The MCP command is shown with its token hidden", view.mcpCommand.stringValue.hasPrefix("claude mcp add")
        && !view.mcpCommand.stringValue.contains("s3cr3t-token") && view.copy.isEnabled)
    view.copy.performClick(nil)
    try check("«Copiar» copies the whole command", copied == [organizer.mcp!.command])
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
    organizer.mcp = nil; organizer.mcpProblem = "no se pudo abrir el puerto 52731"; organizer.renderStatus()
    try check("An MCP that cannot listen says so in the bar's notice and its detail", screen.detail.contains("MCP: no se pudo abrir el puerto 52731")
        && screen.barNotice == .error("MCP: 1 error"))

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

    // The free chat's reference: notes and meetings reach its context; what could not be read is said.
    organizer.services.reference = { _ in
        AssistantReference(notes: [AssistantNote(scope: "Organizador", text: "Plan realista.")],
                           meetings: [AssistantMeeting(title: "Daily", day: AssistantReferenceLoader.day(fixture.today, calendar), text: "Diseñar las pruebas.")],
                           missing: ["Reuniones: sin token"])
    }
    organizer.openFlow(.chat)
    try check("The chat context carries the planning notes, the meetings and what was not read", spin {
        organizer.aiContext?.flow == .chat && organizer.aiContext?.notes?.map(\.scope) == ["Organizador", "Sin leer"]
            && organizer.aiContext?.meetings?.map(\.title) == ["Daily"] })
    organizer.openFlow(.organizeTomorrow)
    try check("Other flows do not read the reference", spin { organizer.aiContext?.flow == .organizeTomorrow && organizer.aiContext?.notes == nil })
    organizer.services.reference = { _ in
        try? await Task.sleep(nanoseconds: 300_000_000)
        return AssistantReference(notes: [AssistantNote(scope: "Tarde", text: "x")])
    }
    organizer.openFlow(.chat)
    organizer.openFlow(.inbox)
    _ = spin { organizer.aiContext?.flow == .inbox }
    let settled = Date().addingTimeInterval(0.6)
    _ = spin { Date() > settled }
    try check("A slow chat read never replaces the flow chosen after it", organizer.aiContext?.flow == .inbox)
    organizer.openFlow(.chat)
    organizer.setAIOpen(false)
    organizer.setAIOpen(true)
    let reopened = Date().addingTimeInterval(0.6)
    _ = spin { Date() > reopened }
    try check("Closing the panel drops a slow chat read: reopening keeps the conversation that was there",
              organizer.aiContext?.flow == .inbox && composer(organizer).flow == .inbox)
    organizer.setAIOpen(false)
    let noteFile = root.appendingPathComponent("ACTIVE.md")
    try Data("# Memoria".utf8).write(to: noteFile)
    try Data("""
    {"assistant": {"notes": [{"scope": "Budgy", "path": "\(noteFile.path)"}, {"scope": "Falta", "path": "\(root.path)/no.md"}],
      "meetings": {"workspace": "cutmax", "databaseID": "reuniones"}}}
    """.utf8).write(to: configURL)
    if case let .loaded(config) = OrganizerConfiguration.load(configURL) {
        let loader = AssistantReferenceLoader(config.assistant, credentials: TaskCredentials(store: EmptySecrets()))
        var loaded: AssistantReference?
        Task { loaded = await loader.load(Date()) }
        _ = spin { loaded != nil }
        try check("organizer.json › assistant reads notes, says which file and which token are missing",
                  loaded?.notes == [AssistantNote(scope: "Budgy", text: "# Memoria")] && loaded?.meetings.isEmpty == true
                  && loaded?.missing.count == 2 && loaded?.missing[1].contains("sin token de Notion · cutmax") == true)
    } else { try check("organizer.json › assistant reads notes, says which file and which token are missing", false) }
    if case let .loaded(config) = OrganizerConfiguration.load(configURL) {
        let loader = AssistantReferenceLoader(config.assistant, credentials: TaskCredentials(store: TokenSecrets()),
                                              transport: SlowTransport(), wait: 0.2)
        var loaded: AssistantReference?
        let started = Date()
        Task { loaded = await loader.load(Date()) }
        _ = spin { loaded != nil }
        try check("A slow Notion never holds the chat past its wait: it says the meetings come later",
                  Date().timeIntervalSince(started) < 2 && loaded?.missing.last?.contains("Notion aún no ha respondido") == true)
    } else { try check("A slow Notion never holds the chat past its wait: it says the meetings come later", false) }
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

private final class EmptySecrets: TaskSecretStore {
    func read(service: String, account: String) throws -> String? { nil }
    func write(_ value: String?, service: String, account: String) throws {}
}

private final class TokenSecrets: TaskSecretStore {
    func read(service: String, account: String) throws -> String? { "token" }
    func write(_ value: String?, service: String, account: String) throws {}
}

private struct SlowTransport: TaskTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await Task.sleep(nanoseconds: 5_000_000_000)
        throw TaskSourceError.network("lento")
    }
}

@MainActor private func composer(_ organizer: DesktopOrganizer) -> AIComposer { organizer.composer }
