import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
import AssistantDomain
@testable import AssistantUI
import PlannerUI
import TasksUI
@testable import AppShell

/// The AI panel in the organizer window with a fake local AI: streamed reply, proposal → «Guardar» → applied in
/// Todoist and Google → «Deshacer», per-item errors and dependencies, «Pasar a mañana», unavailable and cancel.
@MainActor func organizerAIChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let ai = AssistantFake()
    let fixture = try OrganizerFixture(root.appendingPathComponent("flows"), assistant: ai)
    try check("AI fixture starts", try fixture.start())
    let organizer = fixture.organizer, composer = organizer.composer, screen = organizer.screen
    let iso = ISO8601DateFormatter(); iso.timeZone = .current
    let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: fixture.today)!
    let tomorrowKey = OrganizerFixture.day(fixture.today, 1)
    func at(_ hour: Int, _ minute: Int = 0) -> String { iso.string(from: Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: tomorrow)!) }
    let t2 = fixture.taskID("t2"), t3 = fixture.taskID("t3"), t4 = fixture.taskID("t4"), t5 = fixture.taskID("t5")
    let reply = """
    {"message": "Te propongo esto.", "items": [
      {"id": "i1", "kind": "createBlock", "taskID": "\(t4)", "start": "\(at(10))", "end": "\(at(11))", "summary": "Preparar demo mañana a las 10", "destination": "Google Calendar"},
      {"id": "i2", "kind": "setDue", "taskID": "\(t2)", "due": "\(tomorrowKey)", "summary": "Revisar presupuesto pasa a mañana", "destination": "Todoist"},
      {"id": "i3", "kind": "createBlock", "taskID": "\(t2)", "start": "\(at(12))", "end": "\(at(12, 30))", "dependsOn": ["i2"], "summary": "Revisar presupuesto a las 12", "destination": "Google Calendar"},
      {"id": "x", "kind": "archiveTask", "taskID": "\(t5)", "summary": "Archivar ideas", "destination": "Todoist"}
    ]}
    """
    func blocks() -> [CalendarEvent] { fixture.service.events.filter { OrganizerPlan.taskID(url: $0.url) != nil } }
    func saved() -> [String: ProposalItemResult]? { if case let .saved(results) = composer.proposals.saving { results } else { nil } }

    screen.claude.handler()
    try check("The bar's Claude button opens the panel in the same window, pressed", screen.aiOpen
        && !screen.aiPanel.isHidden && composer.superview === screen.aiPanel && screen.column.aiMode && screen.claude.selected)
    screen.claude.handler()
    try check("The Claude button closes the open panel again", !screen.aiOpen && screen.aiPanel.isHidden && !screen.claude.selected)
    fixture.app.shell.onCommandJ?()
    try check("⌘J toggles the Claude panel", screen.aiOpen)
    try check("Opening Claude starts a free conversation without sending anything", spin { composer.flow == .chat } && composer.messages.isEmpty
        && ai.turns.isEmpty && organizer.mode == .threeDays)

    ai.answer(reply, tokens: ["Te ", "propongo"], hold: true)
    composer.onChooseFlow(.organizeTomorrow)
    let streamed = spin { composer.phase == .streaming && composer.draft == "Te propongo" }
    try check("Organizar mañana sends its context and streams the tokens in order", streamed && ai.turns.count == 1
        && ai.turns[0].0 == .organizeTomorrow && ai.turns[0].1.day == tomorrowKey
        && Set(ai.turns[0].1.tasks?.map(\.id) ?? []).isSuperset(of: [t2, t4])
        && ai.turns[0].1.tasks?.first { $0.id == t2 }?.overdue == true)
    try check("The context never carries routines as changeable blocks", ai.turns[0].1.routines?.contains { $0.title == "Caminar" } == true
        && !(ai.turns[0].1.blocks ?? []).contains { $0.title == "Caminar" })
    ai.release()
    try check("The reply ends the turn and shows the parsed proposal", spin { composer.phase == .idle && composer.proposals.proposal != nil }
        && composer.messages.last?.text == "Te propongo esto." && composer.proposals.proposal?.items.map(\.id) == ["i1", "i2", "i3"])
    try check("A proposal to archive a task is refused: deleting goes only through deleteTask", composer.proposals.proposal?.rejected
        .contains { $0.id == "x" && $0.reason == "una tarea solo se borra si la pides borrar" } == true)
    try check("Ticked changes with a time show as dashed proposals in the planner", screen.planner.state.items
        .contains { $0.id == "proposal:i1" && $0.kind == .proposal && $0.taskID == t4 })

    try check("With Claude open the bar keeps the view switch, the theme and the pressed Claude button",
              !screen.segments.isHidden && !screen.theme.isHidden && screen.claude.selected && !screen.today.isHidden
                && organizer.mode == .day && organizer.anchor > fixture.today && screen.column.tab == .tomorrow)
    for (name, size) in [("normal", NSSize(width: 1440, height: 900)), ("compact", NSSize(width: 960, height: 600))] {
        let url = root.appendingPathComponent("organizer-ai-\(name).png")
        try fixture.render(size, to: url)
        try check("AI panel \(name) is the 420 px aside next to the planner (or replaces it when narrow)",
            screen.aiPanel.frame.maxX <= screen.bounds.width + 0.5 && composer.frame == screen.aiPanel.bounds
            && (name == "compact" ? screen.planner.isHidden : screen.planner.frame.maxX <= screen.aiPanel.frame.minX && screen.aiPanel.frame.width == 420)
            && FileManager.default.fileExists(atPath: url.path))
    }

    composer.proposals.save()
    try check("«Guardar» applies every item through the engine and the calendar", spin { saved() != nil }
        && saved() == ["i1": .applied, "i2": .applied, "i3": .applied])
    try check("Created blocks are linked to their tasks in Google", blocks().count == 2
        && blocks().contains { OrganizerPlan.taskID(url: $0.url) == t4 && $0.start == CalendarDates.text(iso.date(from: at(10))!) }
        && blocks().contains { OrganizerPlan.taskID(url: $0.url) == t2 })
    try check("The new day is written in the task's origin", fixture.source.items["t2"]?.due?.date == tomorrowKey
        && fixture.source.writes.allSatisfy { if case .create = $0.change { false } else { true } })

    composer.proposals.onUndo()
    try check("«Deshacer» reverts the blocks and the origin", spin { composer.proposals.saving == .editing && fixture.source.items["t2"]?.due?.date == OrganizerFixture.day(fixture.today, -3) }
        && blocks().isEmpty)

    fixture.source.rejected = ["t2"]
    ai.answer(reply)
    composer.onChooseFlow(.organizeTomorrow)
    _ = spin { composer.phase == .idle && composer.proposals.proposal != nil && ai.turns.count == 2 }
    composer.proposals.save()
    try check("An origin error stays on its item and its dependent waits; the rest applies", spin { saved() != nil }
        && saved()?["i1"] == .applied && saved()?["i2"].map { if case .failed = $0 { true } else { false } } == true
        && saved()?["i3"] == .waiting(on: "i2") && blocks().count == 1)
    composer.proposals.onUndo()
    _ = spin { composer.proposals.saving == .editing && blocks().isEmpty }
    fixture.source.rejected = []

    // One unit per item: blocks are checked against the version the proposal saw, and a later failure reverts them.
    let seeded = try fixture.runtime.calendar.create(title: "Preparar demo", start: at(10), end: at(11), kind: "deep", url: OrganizerPlan.blockURL(taskID: t4))
    fixture.source.rejected = ["t4"]
    ai.answer("""
    {"message": "Paso la demo.", "items": [{"id": "d1", "kind": "setDue", "taskID": "\(t4)", "due": "\(OrganizerFixture.day(fixture.today, 2))", "summary": "Preparar demo pasado mañana", "destination": "Todoist"}]}
    """)
    composer.onChooseFlow(.organizeTomorrow)
    _ = spin { composer.phase == .idle && composer.proposals.proposal?.items.first?.id == "d1" }
    composer.proposals.save()
    try check("A new day refused by the origin puts back the task's blocks it had removed from Google", spin { saved() != nil }
        && saved()?["d1"].map { if case .failed = $0 { true } else { false } } == true
        && blocks().contains { OrganizerPlan.taskID(url: $0.url) == t4 && CalendarDates.parse($0.start) == CalendarDates.parse(seeded.start) })
    composer.proposals.onUndo()
    _ = spin { composer.proposals.saving == .editing }
    fixture.source.rejected = []
    let block = blocks().first { OrganizerPlan.taskID(url: $0.url) == t4 }!
    ai.answer("""
    {"message": "Muevo la demo.", "items": [{"id": "b1", "kind": "moveBlock", "blockID": "\(block.eventID)", "start": "\(at(15))", "end": "\(at(16))", "summary": "Demo a las 15", "destination": "Google Calendar"}]}
    """)
    composer.onChooseFlow(.organizeTomorrow)
    _ = spin { composer.phase == .idle && composer.proposals.proposal?.items.first?.id == "b1" }
    if let index = fixture.service.events.firstIndex(where: { $0.eventID == block.eventID }) { fixture.service.events[index].title = "Preparar demo (con notas)" }
    fixture.runtime.calendar.refresh()
    // A follow-up without a list reads the calendar again; the list on screen keeps the versions it was proposed with.
    ai.answer("Mirado: hoy\n**Sigue en pie.**")
    composer.send("¿Sigue bien?")
    _ = spin { composer.phase == .idle && composer.messages.last?.text.contains("Sigue en pie") == true }
    composer.proposals.save()
    try check("A block edited in Google after the proposal is left as it is, even after a later message", spin { saved() != nil }
        && saved()?["b1"] == .failed("El bloque cambió en Google desde la propuesta; no se tocó.")
        && fixture.service.events.first { $0.eventID == block.eventID }.map { CalendarDates.parse($0.start) == CalendarDates.parse(block.start) } == true)
    composer.proposals.onUndo()
    _ = spin { composer.proposals.saving == .editing }
    fixture.service.events.removeAll { OrganizerPlan.taskID(url: $0.url) == t4 }

    ai.answer("Hoy hiciste la práctica. ¿Qué te frenó con el gestor?")
    composer.onChooseFlow(.closeDay)
    _ = spin { composer.phase == .idle && ai.turns.count == 5 }
    composer.proposals.onMoveToTomorrow([t3])
    try check("Cierre «Pasar a mañana» moves the task's day and reports by task id", spin { saved() != nil }
        && saved() == [t3: .applied] && fixture.source.items["t3"]?.due == TaskDue(date: tomorrowKey, time: "17:30"))
    composer.proposals.onUndo()
    _ = spin { composer.proposals.saving == .editing }

    // «Apúntame la presentación del 30»: an event on a day far beyond the context, created in Google and undone.
    let far = Calendar.current.date(byAdding: .day, value: 40, to: tomorrow)!
    func farAt(_ hour: Int) -> String { iso.string(from: Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: far)!) }
    ai.answer("""
    {"message": "Te la apunto.", "items": [{"id": "v1", "kind": "createEvent", "title": "Presentación vulnerabilidades", "start": "\(farAt(10))", "end": "\(farAt(11))", "summary": "Presentación el día 30", "destination": "Google Calendar"}]}
    """)
    composer.send("Apunta la presentación del trabajo")
    _ = spin { composer.phase == .idle && composer.proposals.proposal?.items.first?.id == "v1" }
    composer.proposals.save()
    func talk() -> CalendarEvent? { fixture.service.events.first { $0.title == "Presentación vulnerabilidades" } }
    try check("«Aplicar» on a new event creates it in Google at its day and hours, without a task link",
              spin { saved() != nil } && saved() == ["v1": .applied] && talk().map { CalendarDates.parse($0.start) == iso.date(from: farAt(10))
                && CalendarDates.parse($0.end) == iso.date(from: farAt(11)) && OrganizerPlan.taskID(url: $0.url) == nil } == true)
    composer.proposals.onUndo()
    try check("«Deshacer» removes the new event", spin { composer.proposals.saving == .editing && talk() == nil })

    let turnsBefore = ai.turns.count
    screen.planner.onReplan()
    _ = spin { composer.flow == .replan && composer.phase == .idle && composer.proposals.proposal != nil }
    try check("«Replanificar» opens the day plan at once, computed here without a Claude turn",
              composer.flow == .replan && composer.phase == .idle && ai.turns.count == turnsBefore
                && composer.messages.last?.text.hasPrefix("**Te caben") == true && (composer.proposals.proposal?.items.count ?? 0) > 1)
    // A proposed block dragged in the calendar takes the new time in the list; onto another block it goes back.
    if let plan = composer.proposals.proposal, let first = plan.items.first, let second = plan.items.dropFirst().first,
       let length = first.end.flatMap({ end in first.start.map { end.timeIntervalSince($0) } }) {
        let later = fixture.at(18)
        screen.planner.onChangeBlock("proposal:" + first.id, later, later.addingTimeInterval(length))
        try check("A proposed block dragged to free time in the calendar moves in the list and on the calendar",
                  composer.proposals.proposal?.items.first?.start == later
                    && organizer.proposalItems().contains { $0.id == "proposal:" + first.id && $0.start == later && $0.editable })
        screen.planner.onChangeBlock("proposal:" + first.id, second.start!, second.start!.addingTimeInterval(length))
        try check("A proposed block dragged onto another proposal goes back and the list keeps its time",
                  composer.proposals.proposal?.items.first?.start == later)
    } else { try check("The day plan has two blocks to drag", false) }
    try check("The day plan offers its adjustment chips over the field",
              composer.suggestions == ["Empezar una hora más tarde", "Solo lo urgente", "Más descansos"])
    composer.send("Empezar una hora más tarde")
    try check("An adjustment chip is answered here at once, without a Claude turn, and the chips stay",
              composer.phase == .idle && ai.turns.count == turnsBefore && composer.messages.last?.role == .assistant
                && composer.messages.last?.text.contains("- Empiezo a partir de las ") == true && composer.suggestions.count == 3)
    ai.answer("Vale.", hold: true)
    composer.send("Ponme más descansos")
    _ = spin { ai.turns.last?.0 == .replan }
    try check("A change asked after the day plan goes to Claude in the same flow", ai.turns.count == turnsBefore + 1
        && ai.turns.last?.0 == .replan && ai.turns.last?.2.last?.text == "Ponme más descansos" && composer.suggestions.isEmpty)
    composer.cancel()
    ai.release()
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))

    try check("Cancel stops the turn: the late reply is dropped and nothing is saved", composer.phase == .idle
        && composer.messages.last?.role == .user && organizer.aiTurn == nil)

    // «Planificar mi día»: while the list is decided, today's load in the column counts its blocks.
    composer.proposals.onDiscard()
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    let loadBefore = screen.column.context.capacities[.today]
    composer.onChooseFlow(.replan)
    _ = spin { composer.phase == .idle && composer.proposals.proposal != nil }
    let loadWith = screen.column.context.capacities[.today]
    try check("While a day plan is decided, today's load counts its blocks («· con la propuesta»)",
              loadWith?.withProposal == true && loadBefore?.withProposal == false
                && (loadWith?.freeMinutes ?? 0) < (loadBefore?.freeMinutes ?? 0))
    // With a project filter the column keeps counting the list (the free time is the same calendar).
    let catalog = organizer.catalog
    organizer.catalog = ProjectCatalog(settings: ProjectSettings(list: [.init(name: "CutMax"), .init(name: "Personal")]))
    screen.column.onFilterProjects(["Personal"])
    let scoped = screen.column.context.capacities[.today]
    try check("With a project filter today's load still counts the list being decided", scoped?.scope == "Personal"
        && scoped?.withProposal == true && scoped?.freeMinutes == loadWith?.freeMinutes)
    screen.column.onFilterProjects([])
    organizer.catalog = catalog
    composer.proposals.onDiscard()
    _ = spin { screen.column.context.capacities[.today]?.withProposal == false }
    // A list for tomorrow leaves today's load as it is.
    ai.answer("""
    {"message": "Mañana.", "items": [{"id": "m1", "kind": "createBlock", "taskID": "\(t4)", "start": "\(at(10))", "end": "\(at(11))", "summary": "Demo mañana", "destination": "Google Calendar"}]}
    """)
    composer.onChooseFlow(.organizeTomorrow)
    _ = spin { composer.phase == .idle && composer.proposals.proposal?.items.first?.id == "m1" }
    let tomorrowLoad = screen.column.context.capacities[.today]
    try check("A list for tomorrow does not change today's load", composer.proposals.proposal?.items.first?.id == "m1"
        && tomorrowLoad?.withProposal == false && tomorrowLoad?.freeMinutes == loadBefore?.freeMinutes)
    composer.proposals.onDiscard()
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    let loadAfter = screen.column.context.capacities[.today]
    try check("Discarding the list puts today's load back", loadAfter?.withProposal == false
        && loadAfter?.freeMinutes == loadBefore?.freeMinutes && loadAfter?.committedMinutes == loadBefore?.committedMinutes)

    ai.answer("Rindes más por la mañana.")
    screen.planner.onAskHistory("¿Cuándo rindo más?")
    try check("A history question from the review goes to the question flow as typed", spin { composer.phase == .idle && ai.turns.last?.0 == .question }
        && ai.turns.last?.2.last?.text == "¿Cuándo rindo más?" && !(ai.turns.last?.1.periods ?? []).isEmpty)

    try check("The empty panel offers the older flows and questions as chips",
              composer.starters.map(\.title).prefix(2) == ["Planificar mi día", "¿Qué hago ahora?"]
                && composer.starters.contains { $0.title.hasPrefix("Ordenar bandeja") && $0.action == .flow(.inbox) }
                && composer.starters.contains { $0.action == .ask("¿Qué hago ahora?") })
    ai.answer("Mirado: hoy, tus tareas y tu actividad\nEmpieza por la demo.")
    composer.onAsk("¿Qué hago ahora?")
    try check("A question goes to the free chat with tasks, calendar and activity", spin { composer.phase == .idle && ai.turns.last?.0 == .chat }
        && ai.turns.last?.2.last?.text == "¿Qué hago ahora?" && ai.turns.last?.1.tasks != nil && ai.turns.last?.1.events != nil
        && ai.turns.last?.1.periods?.isEmpty == false && composer.flow == .chat)

    let opened = composer.context
    fixture.clock.now += 3 * 3600 * 1000
    composer.onAsk("Tengo veinte minutos, ¿qué hago ahora?")
    let later = Date(timeIntervalSince1970: fixture.clock.now / 1000)
    try check("A question sent hours after opening plans from the hour it is sent, not the hour the chat opened",
              spin { composer.phase == .idle && ai.turns.last?.2.last?.text == "Tengo veinte minutos, ¿qué hago ahora?" }
                && ai.turns.last.map { AssistantPrompt.user(context: $0.1, messages: []).hasPrefix("Ahora: " + {
                    let format = ISO8601DateFormatter(); format.timeZone = organizer.calendar.timeZone; return format.string(from: later) }()) } == true
                && composer.context != opened)
    fixture.clock.now -= 3 * 3600 * 1000

    ai.answer("""
    {"message": "Lo ajusto.", "items": [
      {"id": "r1", "kind": "rename", "taskID": "\(t3)", "title": "Práctica de redes", "summary": "Renombrar", "destination": "Todoist"},
      {"id": "e1", "kind": "setEstimate", "taskID": "\(t3)", "minutes": 45, "summary": "Estimar 45 min", "destination": "Todoist"}
    ]}
    """)
    composer.onAsk("Renómbrala y estímala")
    _ = spin { composer.phase == .idle && composer.proposals.proposal?.items.map(\.id) == ["r1", "e1"] }
    let before = fixture.source.items["t3"]
    composer.proposals.save()
    try check("The chat renames and estimates a task through the engine, and «Deshacer» puts both back", spin { saved() != nil }
        && saved() == ["r1": .applied, "e1": .applied]
        && fixture.source.items["t3"]?.title == "Práctica de redes" && fixture.source.items["t3"]?.estimateMinutes == 45
        && { composer.proposals.onUndo()
             return spin { composer.proposals.saving == .editing && fixture.source.items["t3"]?.title == before?.title }
                 && fixture.source.items["t3"]?.estimateMinutes == before?.estimateMinutes }())

    ai.answer("""
    {"message": "La borro.", "items": [{"id": "x1", "kind": "deleteTask", "taskID": "\(t3)", "summary": "Borrar", "destination": "Todoist"}]}
    """)
    composer.onAsk("Bórrala")
    _ = spin { composer.phase == .idle && composer.proposals.proposal?.items.map(\.id) == ["x1"] }
    composer.proposals.save()
    try check("The chat deletes a task only on «Guardar», and «Deshacer» brings it back under the same id", spin { saved() != nil }
        && saved() == ["x1": .applied] && fixture.source.items["t3"] == nil && organizer.tasks.item(id: t3) == nil
        && { composer.proposals.onUndo()
             return spin { composer.proposals.saving == .editing && organizer.tasks.item(id: t3)?.title == before?.title } }())

    fixture.source.items["t9"] = TaskItem(origin: .todoist, originID: "t9", title: "Subtarea", parentOriginID: "t2", version: "v1")
    var refreshed = false
    Task { await organizer.tasks.refresh(now: Date()); refreshed = true }
    _ = spin { refreshed }
    ai.answer("""
    {"message": "La borro.", "items": [{"id": "x2", "kind": "deleteTask", "taskID": "\(t2)", "summary": "Borrar", "destination": "Todoist"}]}
    """)
    composer.onAsk("Borra la del presupuesto")
    _ = spin { composer.phase == .idle && composer.proposals.proposal?.items.map(\.id) == ["x2"] }
    composer.proposals.save()
    try check("A Todoist task with subtasks is not deleted: Todoist would take the subtasks and «Deshacer» could not bring them back",
        spin { saved() != nil } && saved() == ["x2": .failed("Tiene subtareas: bórrala en Todoist.")] && fixture.source.items["t2"] != nil)
    composer.proposals.onUndo()
    _ = spin { composer.proposals.saving == .editing }

    ai.answer("Uno.", hold: true)
    let base = ai.turns.count
    composer.onAsk("Primera")
    _ = spin { ai.turns.count == base + 1 }
    composer.send("Segunda")
    ai.release(later: true)
    let next = spin { ai.turns.count == base + 2 }
    try check("A queued message's turn stays the running one, so Cancelar stops it", next && organizer.aiTurn != nil
        && { composer.cancel(); return organizer.aiTurn == nil }())
    ai.release()
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    try check("The cancelled queued turn's late reply is dropped", composer.phase == .idle && composer.messages.last?.text == "Segunda")

    composer.onHide(); screen.layoutSubtreeIfNeeded()
    try check("Closing Claude gives the planner back with the range it had", !screen.aiOpen && screen.aiPanel.isHidden
        && !screen.planner.isHidden && organizer.mode == .threeDays && screen.claude.title == "Claude" && !screen.claude.selected)
    screen.column.onAlertAction()
    try check("«Preguntar a Claude» on the risk notice opens the panel", screen.aiOpen && screen.claude.selected)
    composer.onHide()

    // A delayed origin rejection restores Google; a failed restore remains undoable without duplicates.
    let delayed = try OrganizerFixture(root.appendingPathComponent("delayed-day"))
    _ = try delayed.start()
    let owner = delayed.organizer, taskID = delayed.taskID("t4")
    for (title, hour) in [("First", 10), ("Second", 12)] {
        _ = try delayed.runtime.calendar.create(title: title, start: at(hour), end: at(hour + 1), kind: "deep", url: OrganizerPlan.blockURL(taskID: taskID))
    }
    owner.proposalVersions = Dictionary(delayed.service.events.map { ($0.eventID, $0.fingerprint) }, uniquingKeysWith: { a, _ in a })
    delayed.source.offline = ["t4"]
    var pendingResult: ProposalItemResult?
    Task { @MainActor in
        let (result, steps) = await owner.setDue(taskID, day: OrganizerFixture.day(delayed.today, 2))
        owner.finishSaving([taskID: result], steps: steps); pendingResult = result
    }
    try check("A waiting origin keeps the calendar changes pending", spin { pendingResult != nil }
        && pendingResult == .waiting(on: "Todoist") && delayed.service.events.isEmpty)
    delayed.source.offline = []; delayed.source.rejected = ["t4"]
    delayed.service.rejectedCreates = ["Second"]
    delayed.clock.now += 60000
    var retried = false
    Task { @MainActor in await owner.tasks.refresh(now: Date(timeIntervalSince1970: delayed.clock.now / 1000)); retried = true }
    try check("A later rejected origin write restores each recoverable block", spin { retried }
        && owner.tasks.units.last?.status == .failed && delayed.service.events.map(\.title) == ["First"])
    delayed.service.rejectedCreates = []
    owner.undoProposal()
    try check("Undo after partial rollback restores only the remaining block, without duplicating the recovered one",
        spin { owner.composer.proposals.saving == .editing } && delayed.service.events.count == 2
            && Set(delayed.service.events.map(\.title)) == ["First", "Second"])

    // Reopened later, a day plan that already went to Claude does not offer the chips again; one made of chips does.
    let turnsAtReopen = ai.turns.count
    let opener = AssistantMessage(role: .user, text: "Planificar mi día"), planned = AssistantMessage(role: .assistant, text: "**Te caben…**")
    let chipsOnly = [opener, planned, AssistantMessage(role: .user, text: "Solo lo urgente"), planned]
    organizer.openFlow(.replan, resume: AIConversation(id: 998, flow: .replan, messages: chipsOnly))
    _ = spin { composer.flow == .replan && composer.messages == chipsOnly }
    let offered = composer.suggestions.count
    let talked = chipsOnly + [AssistantMessage(role: .user, text: "Quita el informe"), AssistantMessage(role: .assistant, text: "Hecho.")]
    organizer.openFlow(.replan, resume: AIConversation(id: 999, flow: .replan, messages: talked))
    _ = spin { composer.flow == .replan && composer.messages == talked }
    try check("A reopened day plan that already went to Claude has no adjustment chips",
              composer.messages == talked && composer.suggestions.isEmpty && offered == 3 && ai.turns.count == turnsAtReopen)

    let missing = AssistantFake(unavailable: .tokenMissing)
    let other = try OrganizerFixture(root.appendingPathComponent("unavailable"), assistant: missing)
    _ = try other.start()
    other.organizer.screen.claude.handler()
    try check("Without the Claude Code token the panel says why and sends nothing", spin { other.organizer.composer.phase == .unavailable(AssistantUnavailable.tokenMissing.message) }
        && { other.organizer.composer.onChooseFlow(.organizeTomorrow); return spin(timeout: 0.3) { false } || missing.turns.isEmpty }())
    try check("AI fixtures stay hidden", !fixture.window.window.isVisible && !other.window.window.isVisible && !NSApp.isActive)

    // Focus hours count only worked segments (a pause or the gap between two sessions is not focus) and real sessions.
    var day = Calendar(identifier: .gregorian); day.timeZone = .current
    let focusBase = day.date(bySettingHour: 9, minute: 0, second: 0, of: fixture.today)!
    func span(_ from: Double, _ to: Double) -> DateInterval { DateInterval(start: focusBase.addingTimeInterval(from * 3600), end: focusBase.addingTimeInterval(to * 3600)) }
    let split = OrganizerPlan.Session(id: "s1", blockID: "b", taskID: nil, start: span(0, 7).start, end: span(0, 7).end, kind: "deep", title: "",
                                      elapsed: 7200, plan: nil, worked: [span(0, 1), span(6, 7)])
    let shallowOne = OrganizerPlan.Session(id: "s2", blockID: "b", taskID: nil, start: span(2, 3).start, end: span(2, 3).end, kind: "shallow", title: "",
                                           elapsed: 3600, plan: nil, worked: [span(2, 3)])
    let focus = DesktopOrganizer.deepByHour([split, shallowOne], iphone: [span(0, 0.25)], since: focusBase.addingTimeInterval(-3600), calendar: day)
    try check("Focus hours count worked segments only, without iPhone time, and each deep session once",
              focus.byHour.map { "\($0.hour):\($0.minutes)" } == ["9:45", "15:60"] && focus.sessions == 1 && focus.days == 1)
}
