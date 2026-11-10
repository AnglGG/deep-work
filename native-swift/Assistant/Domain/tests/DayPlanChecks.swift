import Foundation
import AssistantDomain

/// Monday 09/11/2026 in Madrid: Gimnasio 8–9, Comida 14–15, Ángel concentrates best at 16:00.
func dayPlanInput(now: String = "2026-11-09T10:00:00+01:00") -> AssistantInput {
    var input = AssistantInput(now: at(now), timeZone: madrid)
    input.tasks = [
        AssistantTask(id: "a", title: "Informe", project: "Budgy", source: "Notion", day: "2026-11-09", estimateMinutes: 120),
        AssistantTask(id: "b", title: "Correo", project: "Personal", source: "Todoist", day: "2026-11-09", estimateMinutes: 30),
        AssistantTask(id: "c", title: "Factura", project: "Personal", source: "Todoist", day: "2026-11-06", estimateMinutes: 45),
        AssistantTask(id: "d", title: "Tesis", project: "Universidad", source: "Notion", day: "2026-11-09", estimateMinutes: 300),
        AssistantTask(id: "e", title: "Mañana", project: "Personal", source: "Todoist", day: "2026-11-10"),
    ]
    input.events = [AssistantSlot(id: "comida", title: "Comida", start: at("2026-11-09T14:00:00+01:00"), end: at("2026-11-09T15:00:00+01:00"))]
    input.routines = [AssistantSlot(id: "gym", title: "Gimnasio", start: at("2026-11-09T08:00:00+01:00"), end: at("2026-11-09T09:00:00+01:00"))]
    input.deepRealByHour = [AssistantHourMinutes(hour: 16, minutes: 240)]
    return input
}

func dayPlanChecks(_ checks: Checks) throws {
    let context = AssistantContext(flow: .replan, input: dayPlanInput())
    let reply = DayPlan.reply(context)
    let items = reply?.proposal?.items ?? []
    let format = ISO8601DateFormatter(); format.timeZone = madrid
    let slots = items.map { "\($0.taskID ?? "")@\(format.string(from: $0.start!).dropFirst(11).prefix(5))-\(format.string(from: $0.end!).dropFirst(11).prefix(5))" }
    try checks.expect("The local day plan puts the overdue task first, the short ones together and the long one in the best hours",
                      slots == ["c@10:00-10:45", "b@10:45-11:15", "a@15:00-17:00"])
    try checks.expect("The local day plan says how many fit and names what is left out",
                      reply?.text.hasPrefix("**Te caben 3 de 4 tareas; queda fuera «Tesis».**") == true)
    try checks.expect("The local day plan explains the best hours and the break after a long block",
                      reply?.text.contains("Lo largo va a las 15:00") == true && reply?.text.contains("Tras «Informe» dejo 10 min") == true)
    try checks.expect("The local day plan passes the same checks as an AI reply", reply?.proposal?.rejected.isEmpty == true && items.count == 3)
    try checks.expect("A long task left out is named with its length and an offer to split it",
                      reply?.text.contains("- «Tesis» (5 h) no cabe entera hoy; dime si la parto.") == true)
    var crowded = dayPlanInput(now: "2026-11-09T16:00:00+01:00")
    crowded.tasks = [AssistantTask(id: "x", title: "Memoria", project: "U", source: "Notion", day: "2026-11-09", estimateMinutes: 180)]
        + ["y", "z", "w"].map { AssistantTask(id: $0, title: $0, project: "P", source: "Todoist", day: "2026-11-09", estimateMinutes: 30) }
    let crowdedPlan = DayPlan.reply(AssistantContext(flow: .replan, input: crowded))
    try checks.expect("When the long task in the best hours would leave more tasks out, the short ones go first",
                      crowdedPlan?.proposal?.items.compactMap(\.taskID) == ["y", "z", "w"]
                        && crowdedPlan?.text.hasPrefix("**Te caben 3 de 4 tareas; queda fuera «Memoria».**") == true)
    var open = dayPlanInput(); open.events = []
    open.tasks = [AssistantTask(id: "h", title: "Hora", project: "P", source: "Todoist", day: "2026-11-09", estimateMinutes: 60)]
    let inside = DayPlan.reply(AssistantContext(flow: .replan, input: open))?.proposal?.items.first?.start
    try checks.expect("Deep work goes to the best hour inside a long free gap, not to the gap's start",
                      inside == at("2026-11-09T16:00:00+01:00"))
    var twoLong = dayPlanInput(); twoLong.events = []
    twoLong.deepRealByHour = [AssistantHourMinutes(hour: 15, minutes: 60), AssistantHourMinutes(hour: 16, minutes: 240), AssistantHourMinutes(hour: 17, minutes: 120)]
    twoLong.tasks = ["l1", "l2"].map { AssistantTask(id: $0, title: $0, project: "P", source: "Notion", day: "2026-11-09", estimateMinutes: 120) }
    let longs = (DayPlan.reply(AssistantContext(flow: .replan, input: twoLong))?.proposal?.items ?? []).sorted { $0.start! < $1.start! }
    try checks.expect("Two long blocks keep the break between them", longs.count == 2
        && longs[0].end!.addingTimeInterval(600) <= longs[1].start! && longs.contains { $0.start == at("2026-11-09T16:00:00+01:00") })
    try checks.expect("Only the replan flow is planned locally", DayPlan.reply(AssistantContext(flow: .chat, input: dayPlanInput())) == nil)

    var timed = dayPlanInput()
    timed.tasks.insert(AssistantTask(id: "g", title: "Gestoría", project: "Personal", source: "Todoist", day: "2026-11-09", estimateMinutes: 30, time: "17:30"), at: 0)
    let timedPlan = DayPlan.reply(AssistantContext(flow: .replan, input: timed))
    let timedItems = timedPlan?.proposal?.items ?? []
    try checks.expect("A task with a time of day goes at that time and the rest is laid out around it",
                      timedItems.first { $0.taskID == "g" }?.start == at("2026-11-09T17:30:00+01:00")
                        && timedItems.first { $0.taskID == "a" }?.start == at("2026-11-09T15:00:00+01:00")
                        && timedItems.filter { $0.taskID != "g" }.allSatisfy { $0.end! <= at("2026-11-09T17:30:00+01:00") || $0.start! >= at("2026-11-09T18:00:00+01:00") })
    timed.tasks[0].time = "14:30"
    let clash = DayPlan.reply(AssistantContext(flow: .replan, input: timed))
    try checks.expect("A task whose time is taken stays out and the plan says why",
                      clash?.proposal?.items.contains { $0.taskID == "g" } == false && clash?.text.contains("- «Gestoría» es a las 14:30 y ese rato está ocupado.") == true)
    timed.tasks[0].time = "09:00"
    try checks.expect("A time of day already gone no longer binds the task",
                      DayPlan.reply(AssistantContext(flow: .replan, input: timed))?.proposal?.items.first { $0.taskID == "g" }?.start == at("2026-11-09T10:45:00+01:00"))

    // The adjustment chips: answered here, and they add up.
    func starts(_ reply: AssistantReply?) -> [String] {
        (reply?.proposal?.items ?? []).map { "\($0.taskID ?? "")@\(format.string(from: $0.start!).dropFirst(11).prefix(5))" }
    }
    let delayed = DayPlan.reply(context, adjustments: [.later])
    try checks.expect("«Empezar una hora más tarde» moves the start an hour and says so",
                      starts(delayed) == ["c@11:00", "b@11:45", "a@15:00"] && delayed?.text.contains("- Empiezo a partir de las 11:00.") == true)
    try checks.expect("Asked twice it starts two hours later", starts(DayPlan.reply(context, adjustments: [.later, .later])).first == "c@12:00")
    let pressing = DayPlan.reply(context, adjustments: [.urgent])
    try checks.expect("«Solo lo urgente» keeps what is overdue, due today or has a time",
                      starts(pressing) == ["c@10:00"] && pressing?.text.hasPrefix("**Te cabe la tarea que queda.**") == true
                        && pressing?.text.contains("- Solo lo atrasado, lo que vence hoy y lo que tiene hora.") == true)
    var calm = dayPlanInput(); calm.tasks[2].estimateMinutes = 45
    let calmer = DayPlan.reply(AssistantContext(flow: .replan, input: calm), adjustments: [.rests])
    try checks.expect("«Más descansos» leaves a break after a 45-minute block too",
                      starts(calmer).prefix(2) == ["c@10:00", "b@10:55"] && calmer?.text.contains("- Dejo 10 min de descanso tras cada bloque de 45 min o más.") == true)
    var fixedHour = dayPlanInput()
    fixedHour.tasks = [AssistantTask(id: "f", title: "Clase", project: "U", source: "Todoist", day: "2026-11-09", estimateMinutes: 60, time: "10:00"),
                       AssistantTask(id: "s", title: "Correo", project: "P", source: "Todoist", day: "2026-11-09", estimateMinutes: 30)]
    try checks.expect("«Más descansos» also leaves the break after a task with a time",
                      starts(DayPlan.reply(AssistantContext(flow: .replan, input: fixedHour), adjustments: [.rests])) == ["f@10:00", "s@11:10"]
                        && starts(DayPlan.reply(AssistantContext(flow: .replan, input: fixedHour))) == ["f@10:00", "s@11:00"])
    fixedHour.tasks[1].time = "11:00"
    let tight = DayPlan.reply(AssistantContext(flow: .replan, input: fixedHour), adjustments: [.rests])
    try checks.expect("Two tasks with times back to back keep their times and the plan says there is no break",
                      starts(tight) == ["f@10:00", "s@11:00"] && tight?.text.contains("- Tras «Clase» no queda descanso: lo siguiente tiene hora justo después.") == true
                        && tight?.text.contains("Dejo 10 min") == false)
    fixedHour.tasks.append(AssistantTask(id: "m", title: "Memoria", project: "U", source: "Notion", day: "2026-11-09", estimateMinutes: 60))
    let mixed = DayPlan.reply(AssistantContext(flow: .replan, input: fixedHour), adjustments: [.rests])
    try checks.expect("With one break kept and one impossible in the same plan, the text promises the break only for the others",
                      starts(mixed).prefix(2) == ["f@10:00", "s@11:00"] && starts(mixed).count == 3
                        && mixed?.text.contains("- Tras «Clase» no queda descanso: lo siguiente tiene hora justo después.") == true
                        && mixed?.text.contains("- Dejo 10 min de descanso tras los demás bloques de 45 min o más.") == true
                        && mixed?.text.contains("tras cada bloque") == false)
    let opener = AssistantMessage(role: .user, text: "Planificar mi día"), answer = AssistantMessage(role: .assistant, text: "…")
    try checks.expect("Only a conversation made of adjustment chips is answered here",
                      DayPlan.adjustments([opener]) == [] && DayPlan.adjustments([opener, answer, AssistantMessage(role: .user, text: "Solo lo urgente")]) == [.urgent]
                        && DayPlan.adjustments([opener, answer, AssistantMessage(role: .user, text: "Quita el informe")]) == nil)

    var planned = dayPlanInput()
    planned.blocks = [AssistantBlock(id: "blk", taskID: "a", title: "Informe", start: at("2026-11-09T11:00:00+01:00"), end: at("2026-11-09T13:00:00+01:00"), deep: true, own: true)]
    let around = DayPlan.reply(AssistantContext(flow: .replan, input: planned))?.proposal?.items ?? []
    try checks.expect("A task with a block still to come is not placed again, and nothing lands on its block",
                      !around.contains { $0.taskID == "a" } && !around.contains { $0.start! < at("2026-11-09T13:00:00+01:00") && $0.end! > at("2026-11-09T11:00:00+01:00") })

    let late = DayPlan.reply(AssistantContext(flow: .replan, input: dayPlanInput(now: "2026-11-09T19:50:00+01:00")))
    try checks.expect("With no free gap left the local plan says so and proposes nothing",
                      late?.proposal == nil && late?.text == "**No queda hueco libre hoy para tus 4 tareas.**")
    var empty = dayPlanInput(); empty.tasks = []
    try checks.expect("With nothing to place the local plan says so",
                      DayPlan.reply(AssistantContext(flow: .replan, input: empty))?.text == "**No te quedan tareas por colocar hoy.**")

    guard let proposal = reply?.proposal, let first = items.first else { throw NSError(domain: "no plan", code: 1) }
    let moved = proposal.moving(first.id, start: at("2026-11-09T12:00:00+01:00"), end: at("2026-11-09T12:45:00+01:00"), context: context)
    if case .success(let value) = moved {
        try checks.expect("A proposed block dragged to a free time keeps its length and its place in the list",
                          value.items[0].start == at("2026-11-09T12:00:00+01:00") && value.items.map(\.id) == proposal.items.map(\.id))
    } else { try checks.expect("A proposed block dragged to a free time keeps its length and its place in the list", false) }
    func reason(_ start: String, _ end: String) -> String? {
        if case .failure(let rejection) = proposal.moving(first.id, start: at(start), end: at(end), context: context) { return rejection.reason }
        return nil
    }
    try checks.expect("A proposed block dragged onto an event is refused",
                      reason("2026-11-09T14:30:00+01:00", "2026-11-09T15:15:00+01:00") == "cae encima de un evento o una rutina")
    try checks.expect("A proposed block dragged onto another proposal is refused",
                      reason("2026-11-09T15:30:00+01:00", "2026-11-09T16:15:00+01:00") == "se solapa con otro bloque o propuesta")
    try checks.expect("A proposed block dragged before now is refused",
                      reason("2026-11-09T09:00:00+01:00", "2026-11-09T09:45:00+01:00") == "empieza antes de ahora")
}
