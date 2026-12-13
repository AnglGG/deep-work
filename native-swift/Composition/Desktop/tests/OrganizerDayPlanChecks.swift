import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
@testable import PlannerUI
@testable import AppShell

/// «Repaso del día», deadlines as marks and blocks holding several tasks, end to end through the fakes. The fixture
/// clock is Saturday 14:00.
@MainActor func organizerDayPlanChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    // The duration a dropped task proposes: estimate (or 1 h) + 25 %, rounded up to 5 minutes.
    try check("A dropped task proposes its estimate plus 25 % (1 h without one)",
        OrganizerDrop.minutes(estimate: nil) == 75 && OrganizerDrop.minutes(estimate: 120) == 150 && OrganizerDrop.minutes(estimate: 30) == 40)
    let due = Date()
    func assessment(need: Int?, free: Int) -> OrganizerDeadlines.Assessment { .init(id: "d", title: "D", due: due, need: need, free: free) }
    try check("A deadline warns only when the free time no longer covers it with margin: 4 h with 5 h free warns, 10 h stays silent",
        assessment(need: 240, free: 300).risk && !assessment(need: 240, free: 600).risk && !assessment(need: nil, free: 0).risk && !assessment(need: 0, free: 0).risk)
    var whole = assessment(need: 240, free: 300), split = whole
    whole.slots = [DateInterval(start: due, duration: 18000)]
    split.slots = (0..<5).map { DateInterval(start: due.addingTimeInterval(Double($0) * 7200), duration: 3600) }
    try check("Equal capacity can be continuous or split", whole.distribution == "5 h sin interrupciones" && split.distribution == "5 huecos · máximo 1 h")
    try check("Durations typed in the prompt are read in minutes",
        PlannerDurationPrompt.parse("50") == 50 && PlannerDurationPrompt.parse("1 h 30") == 90 && PlannerDurationPrompt.parse("1,5 h") == 90
            && PlannerDurationPrompt.parse("2 días") == nil && PlannerDurationPrompt.parse("0") == nil)

    // Only the part of a block before the deadline counts for it, also its share of a shared block.
    let eleven = Date(timeIntervalSince1970: 1_800_000_000), deadline = eleven.addingTimeInterval(3600)
    let own = PlannerItem(id: "b", kind: .block, title: "B", start: eleven, end: eleven.addingTimeInterval(4 * 3600), taskID: "d")
    let shared = PlannerItem(id: "s", kind: .block, title: "S", start: eleven, end: eleven.addingTimeInterval(2 * 3600))
    try check("A block crossing the deadline counts only its part before it",
        OrganizerCapacity.planned("d", items: [own], blockTasks: [:], now: eleven, until: deadline) == 60
            && OrganizerCapacity.planned("d", items: [shared], blockTasks: ["s": [BlockTask(taskID: "d", minutes: 60)]], now: eleven, until: deadline) == 30
            && OrganizerCapacity.planned("d", items: [own], blockTasks: [:], now: eleven, until: eleven) == 0
            && OrganizerCapacity.planned("d", items: [own], blockTasks: [:], now: eleven.addingTimeInterval(1800), until: deadline) == 30)

    do {
        let clock = Date(timeIntervalSince1970: Clock().now / 1000)
        let pair = ["a", "b"].map { TaskItem(origin: .todoist, originID: $0, title: "Ensayo", project: $0,
            due: TaskDue(date: OrganizerFixture.day(clock)), estimateMinutes: 480, version: "v1") }
        let fixture = try OrganizerFixture(root.appendingPathComponent("alerts"), tasks: pair)
        _ = try fixture.start()
        let organizer = fixture.organizer, column = organizer.screen.column
        organizer.render()
        try check("An overloaded day shows one alert", column.context.alert != nil)
        column.onAlertIgnore()
        try check("Ignoring one risk leaves another identically named task visible",
            column.context.alert != nil && organizer.riskIgnored.count == 1)
        column.onAlertIgnore()
        try check("Both risks can be dismissed independently by ID", column.context.alert == nil &&
            organizer.riskIgnored == Set(pair.map { fixture.taskID($0.originID) }))
    }
    try reviewChecks(root.appendingPathComponent("review"), check)
    try sharedBlockChecks(root.appendingPathComponent("shared"), check)
}

@MainActor private func reviewChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let now = Date(timeIntervalSince1970: Clock().now / 1000)
    let key = OrganizerFixture.day(now)
    let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Calendar.current.date(byAdding: .day, value: 1, to: now)!)!
    let fixture = try OrganizerFixture(root, tasks: [
        TaskItem(origin: .todoist, originID: "t1", title: "Práctica 4 de Redes", project: "Universidad", due: TaskDue(date: key), estimateMinutes: 120, version: "v1"),
        TaskItem(origin: .todoist, originID: "t2", title: "Revisar presupuesto", project: "CutMax", due: TaskDue(date: OrganizerFixture.day(now, -3)), estimateMinutes: 30, version: "v1"),
        TaskItem(origin: .todoist, originID: "t6", title: "Contestar a Lucía", due: TaskDue(date: OrganizerFixture.day(now, -1)), version: "v1"),
        TaskItem(origin: .todoist, originID: "t7", title: "Idea vieja", due: TaskDue(date: OrganizerFixture.day(now, -2)), version: "v1"),
        TaskItem(origin: .todoist, originID: "t8", title: "Tarea hija", due: TaskDue(date: OrganizerFixture.day(now, -1)), parentOriginID: "t1", version: "v1"),
        TaskItem(origin: .todoist, originID: "d1", title: "Entrega P2 Redes", project: "📅 Fechas fijas del curso",
                 due: TaskDue(date: OrganizerFixture.day(now, 1), time: "12:00"), estimateMinutes: 240, version: "v1"),
        TaskItem(origin: .todoist, originID: "d2", title: "Memoria TFG", labels: ["Entrega"], due: TaskDue(date: OrganizerFixture.day(now, 3)), version: "v1"),
    ], opensDayReview: true)
    _ = try fixture.start()
    let organizer = fixture.organizer, planner = organizer.screen.planner
    let d1 = fixture.taskID("d1"), d2 = fixture.taskID("d2"), t2 = fixture.taskID("t2"), t6 = fixture.taskID("t6"), t7 = fixture.taskID("t7"), t8 = fixture.taskID("t8")
    organizer.render()

    let draft = planner.previewDrop?(fixture.taskID("t1"), fixture.at(16), nil)
    let fallback = planner.previewDrop?(t6, fixture.at(16), nil)
    try check("The proposal previews the margin before writing", draft?.end == fixture.at(18,30) && fallback?.end == fixture.at(17,15)
        && OrganizerDrop.minutes(estimate: 20) == 25 && OrganizerDrop.minutes(estimate: 60) == 75)
    try check("Deadlines are not tasks of the column nor of the day's capacity",
        !organizer.workTasks.contains { $0.id == d1 || $0.id == d2 } && organizer.workTasks.count == 5)
    let marks = organizer.deadlineMarks(DateInterval(start: fixture.today, duration: 5 * 86400))
    try check("Deadlines are marks at their hour (23:59 without one)",
        marks.first { $0.id == d1 }?.at == noon
            && marks.first { $0.id == d2 }.map { Calendar.current.component(.hour, from: $0.at) == 23 } == true)

    let origin = organizer.anchor, originalMode = organizer.mode
    planner.onOpenTask(d1)
    let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: fixture.window.window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)!
    try check("A deadline outside the task column goes to its exact time, and Escape restores the range",
        organizer.mode == .day && organizer.anchor == noon && fixture.app.shell.view.keyFirst(esc)
            && organizer.anchor == origin && organizer.mode == originalMode && !fixture.app.shell.view.keyFirst(esc))

    // The review opens by itself the first time the day is shown.
    try check("The review opens once on the first render of the day", organizer.dayReviewOpen && planner.state.dayReview != nil)
    let review = planner.state.dayReview
    try check("Overdue tasks come first, oldest first, with their project and how late they are",
        review?.overdue.map(\.id) == [t2, t7, t6, t8]
            && review?.overdue.first?.meta == "CutMax · vencida hace 3 días" && review?.overdue.first { $0.id == t6 }?.meta == "vencida ayer")
    try check("With 10 h free before it, the 4 h deadline stays silent; the one without estimate asks for it",
        review?.deadlines.map(\.id) == [d2] && review?.deadlines.first?.needsEstimate == true && !organizer.deadlineRisk.contains(d1))

    // Overdue answers write to the origin.
    planner.onOverdue(t2, .today)
    planner.onOverdue(t6, .inbox)
    planner.onOverdue(t7, .delete)
    planner.onOverdue(t8, .tomorrow)
    try check("«Hoy», «Soltar» and «Borrar» write the overdue tasks in their origin", spin {
        fixture.source.items["t2"]?.due?.date == key && fixture.source.items["t6"].map { $0.due == nil } == true && fixture.source.items["t7"] == nil
            && fixture.source.items["t8"]?.due?.date == OrganizerFixture.day(now, 1)
    })
    try check("Answered tasks leave the review", spin { organizer.render(); return planner.state.dayReview?.overdue.isEmpty == true })
    planner.onDeadlineEstimate(d2, 120)
    try check("«Estimar» writes the deadline's estimate", spin { fixture.source.items["d2"]?.estimateMinutes == 120 })

    // 5 h busy today: 1 h left today + 4 h tomorrow morning = 5 h free for 4 h needed → warning.
    _ = try fixture.runtime.calendar.create(title: "Clase", start: CalendarDates.text(fixture.at(14)), end: CalendarDates.text(fixture.at(19)), kind: "deep", url: "")
    organizer.render()
    let risky = planner.state.dayReview?.deadlines.first
    try check("With only 5 h free before it, the 4 h deadline warns in the review", risky?.id == d1 && risky?.risk == true
        && risky?.note == "Necesita 4 h (5 h con margen) y quedan 5 h libres hasta entonces." && organizer.deadlineRisk.contains(d1))
    try check("Its mark turns to the warning colour",
        organizer.deadlineMarks(DateInterval(start: fixture.today, duration: 5 * 86400)).first { $0.id == d1 }?.risk == true)

    let shot = root.appendingPathComponent("repaso-del-dia.png")
    try fixture.render(NSSize(width: 1280, height: 820), to: shot)
    try check("The review is drawn beside the day (repaso-del-dia.png)", FileManager.default.fileExists(atPath: shot.path))
    let host = fixture.app.shell.view
    try check("A pending undo clears the legend when the day review changes width",
        !host.toast.isHidden && planner.legendFrame.map { !host.toast.frame.intersects(host.convert($0, from: planner)) } == true)
    try check("The shortfall names one hour in the singular", organizer.screen.column.context.alert?.title == "Falta 1 h")

    // «Listo» closes it for the day; it stays closed and can be reopened.
    planner.onDayReviewClose()
    organizer.render()
    let saved = (try? String(contentsOf: fixture.directory.appendingPathComponent("organizer-state.json"), encoding: .utf8)) ?? ""
    try check("«Listo» closes the review for today and it does not reopen", !organizer.dayReviewOpen && planner.state.dayReview == nil
        && organizer.state.dayReview == DayReviewState(day: key, closed: true) && saved.contains("dayReview"))
    planner.onDayReviewOpen()
    try check("The review can be reopened from the planner", organizer.dayReviewOpen && planner.state.dayReview != nil)
    planner.onDayReviewClose()

    // Dropping a task proposes its duration; over the day's free time it warns but writes.
    let practice = fixture.taskID("t1")
    planner.onDropTask(practice, fixture.at(19))
    try check("Dropping asks the duration with the estimate plus 25 % chosen", planner.durationPrompt?.minutes == 150
        && planner.durationPrompt?.confirm.title == "Crear · 2 h 30")
    let prompt = root.appendingPathComponent("duracion-al-soltar.png")
    try snapshot(fixture.app.shell.view, prompt)
    planner.confirmDuration(90)
    try check("The answered minutes make the block", fixture.service.events.contains {
        OrganizerPlan.taskID(url: $0.url) == practice && CalendarDates.parse($0.end) == fixture.at(20, 30)
    } && planner.durationPrompt == nil)
    planner.onDropTask(practice, fixture.at(9).addingTimeInterval(86400))
    planner.closeDuration()
    try check("Closing the prompt writes nothing", fixture.service.events.filter { OrganizerPlan.taskID(url: $0.url) == practice }.count == 1)
}

@MainActor private func sharedBlockChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer, planner = organizer.screen.planner, shell = fixture.app.shell!
    let practice = fixture.taskID("t1"), call = fixture.taskID("t3")
    organizer.createBlock(title: "Trabajo con IA", start: fixture.at(15), end: fixture.at(19), taskID: practice)
    let block = fixture.service.events.first { $0.title == "Trabajo con IA" }!.eventID
    organizer.render()
    func free() -> Int { OrganizerCapacity(items: organizer.todayItems(organizer.now()), tasks: [], now: organizer.now(), calendar: .current, blockTasks: organizer.state.blockTasks).free }
    try check("A one-task block takes its whole length off the day", free() == 120)

    planner.onDropTaskInBlock(call, block)
    try check("Dropping a task on a block asks for Ángel's attention, not the agent's time",
        planner.durationPrompt?.ask.note == "Cuenta tu atención, no el tiempo del agente." && planner.durationPrompt?.minutes == 40)
    planner.confirmDuration(30)
    try check("The block now holds its own task and the dropped one, each with its attention",
        organizer.state.blockTasks[block] == [BlockTask(taskID: practice, minutes: 150), BlockTask(taskID: call, minutes: 30)])
    try check("The day's capacity takes off the attention (3 h), not the block length times its tasks", free() == 180)
    try check("The block shows its tasks inside it, by title",
        planner.state.items.first { $0.id == block }?.subtitle == "Práctica 4 de Redes · Llamar al gestor")
    shell.undoNotice()
    try check("Undo takes the task out of the block", organizer.state.blockTasks[block] == nil && free() == 120)
    planner.onDropTaskInBlock(call, block); planner.confirmDuration(30)
    planner.onDropTaskInBlock(call, block)
    try check("A task already in the block is not added twice", planner.durationPrompt == nil && organizer.state.blockTasks[block]?.count == 2)

    try check("The card lists the block's tasks, not closable before it starts", organizer.blockDetail(block).map {
        $0.blockTasks.map(\.id) == [practice, call] && $0.blockTasks.last?.attention == "30 min de atención" && !$0.closable } ?? false)

    // After the block: each task is closed as Completado, Parcial or No hecho.
    fixture.clock.now = fixture.at(19, 30).timeIntervalSince1970 * 1000
    organizer.render()
    try check("Closing shows where completion writes and leaves the other outcomes local",
        organizer.blockDetail(block)?.blockTasks.first?.completionTitle == "Completar en Todoist")
    try check("Once started, the block's tasks can be closed", organizer.blockDetail(block)?.closable == true)
    planner.onBlockTaskOutcome(block, practice, .partial)
    planner.onBlockTaskOutcome(block, call, .complete)
    try check("Each outcome is kept on the block", organizer.state.blockTasks[block]?.map(\.outcome) == ["partial", "complete"]
        && organizer.blockDetail(block)?.blockTasks.map(\.outcome) == [.partial, .complete])
    try check("«Completado» completes the task in its origin; «Parcial» does not",
        spin { fixture.source.items["t3"]?.completed == true } && fixture.source.items["t1"]?.completed != true)

    // The attention never exceeds the block: 180 of 240 min taken → a 75 min task is proposed 60; a full block takes none.
    let demo = fixture.taskID("t4"), budget = fixture.taskID("t2")
    planner.onDropTaskInBlock(demo, block)
    try check("A task joining a block is proposed at most the attention left in it", planner.durationPrompt?.minutes == 60)
    planner.confirmDuration(90)
    try check("Typed attention beyond what is left is capped", organizer.state.blockTasks[block]?.last == BlockTask(taskID: demo, minutes: 60))
    planner.onDropTaskInBlock(budget, block)
    try check("A full block asks nothing and adds nothing", planner.durationPrompt == nil && organizer.state.blockTasks[block]?.count == 3)
}
