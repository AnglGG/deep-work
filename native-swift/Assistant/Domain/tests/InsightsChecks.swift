import Foundation
import AssistantDomain

/// Deep minutes by hour as Ángel's own sessions gave them (17/10–13/11/2026).
let realByHour: [AssistantHourMinutes] = [(9, 130), (10, 153), (11, 356), (12, 202), (13, 323), (14, 70), (15, 430), (16, 337),
    (17, 203), (18, 212), (19, 267), (20, 128), (22, 96), (23, 97)].map { AssistantHourMinutes(hour: $0.0, minutes: $0.1) }

/// Five finished CutMax tasks planned at 60 min that took 96, and a Personal one alone.
func driftInput(_ input: AssistantInput, cutmax: Int = 5) -> AssistantInput {
    var input = input
    for index in 0..<cutmax {
        input.tasks.append(AssistantTask(id: "cm\(index)", title: "CutMax \(index)", project: "CutMax / API", source: "Notion", day: "2026-11-02", done: true))
        input.taskWork.append(AssistantTaskWork(taskID: "cm\(index)", plannedMinutes: 60, realMinutes: 96))
    }
    input.tasks.append(AssistantTask(id: "solo", title: "Solo", project: "Personal", source: "Todoist", day: "2026-11-02", estimateMinutes: 30, done: true))
    input.taskWork.append(AssistantTaskWork(taskID: "solo", plannedMinutes: 0, realMinutes: 60))
    return input
}

func insightsChecks(_ checks: Checks) throws {
    let focus = FocusHours.compute(realByHour, sessions: 65, days: 20)
    try checks.expect("The focus hours are the strongest one or two runs of hours, in order",
                      focus?.windows.map { [$0.start, $0.end] } == [[11, 12], [15, 17]] && focus?.text == "11–12 y 15–17")
    try checks.expect("Without 10 sessions on 5 days there are no focus hours",
                      FocusHours.compute(realByHour, sessions: 9, days: 20) == nil && FocusHours.compute(realByHour, sessions: 65, days: 4) == nil)

    let drift = EstimateDrift.compute(tasks: driftInput(fixtureInput()).tasks, work: driftInput(fixtureInput()).taskWork)
    try checks.expect("A project with 5 finished tasks gets its drift from the blocks planned for them; one with fewer gets none",
                      drift.map { "\($0.project) \($0.ratio) \($0.tasks)" } == ["CutMax 1.6 5"] && drift.first?.ratioText == "1,6×")
    let few = driftInput(fixtureInput(), cutmax: 4)
    try checks.expect("Four finished tasks are not enough", EstimateDrift.compute(tasks: few.tasks, work: few.taskWork).isEmpty)
    var own = driftInput(fixtureInput())
    own.tasks = own.tasks.map { var task = $0; if task.id.hasPrefix("cm") { task.estimateMinutes = 120 }; return task }
    try checks.expect("A task's own estimate wins over its blocks", EstimateDrift.compute(tasks: own.tasks, work: own.taskWork).first?.ratio == 0.8)

    var input = driftInput(fixtureInput())
    input.deepRealByHour = realByHour; input.deepSessions = 65; input.deepDays = 20
    for flow in AssistantFlow.allCases {
        let payload = object(AssistantContext(flow: flow, input: input))
        let wantsFocus = [.organizeTomorrow, .replan, .chat].contains(flow), wantsDrift = ![.inbox, .question].contains(flow)
        try checks.expect("\(flow) sends the focus hours only when it plans and the drift unless it is the inbox or a question",
                          (payload["focusHours"] != nil) == wantsFocus && (payload["estimateDrift"] != nil) == wantsDrift)
    }
    let sent = object(AssistantContext(flow: .replan, input: input))
    try checks.expect("The focus hours and the drift carry only their figures",
                      Set((sent["focusHours"] as? [String: Any] ?? [:]).keys) == ["windows", "sessions", "days"]
                        && keys(sent["estimateDrift"]) == ["project", "ratio", "tasks"])

    // «Planificar mi día»: Budgy runs 1.6× and Ángel concentrates 11–12 and 15–17.
    var day = dayPlanInput(now: "2026-11-09T09:00:00+01:00")
    day.events = []
    day.tasks = [AssistantTask(id: "a", title: "Informe", project: "Budgy", source: "Notion", day: "2026-11-09", estimateMinutes: 60)]
    day.deepRealByHour = realByHour; day.deepSessions = 65; day.deepDays = 20
    for index in 0..<5 {
        day.tasks.append(AssistantTask(id: "bg\(index)", title: "B\(index)", project: "Budgy", source: "Notion", day: "2026-11-02", done: true))
        day.taskWork.append(AssistantTaskWork(taskID: "bg\(index)", plannedMinutes: 60, realMinutes: 96))
    }
    let plan = DayPlan.reply(AssistantContext(flow: .replan, input: day))
    let block = plan?.proposal?.items.first
    try checks.expect("The day plan stretches a project that runs over and says so",
                      block.map { $0.end!.timeIntervalSince($0.start!) } == 95 * 60
                        && plan?.text.contains("- En Budgy sueles tardar 1,6× lo previsto: alargo sus bloques.") == true)
    try checks.expect("The day plan puts deep work inside the real focus hours and names them",
                      block?.start == at("2026-11-09T15:00:00+01:00") && plan?.text.contains("dentro de tu foco real (11–12 y 15–17)") == true)
    var shallow = day; shallow.tasks[0].estimateMinutes = 15
    try checks.expect("With nothing deep the plan still names the focus hours",
                      DayPlan.reply(AssistantContext(flow: .replan, input: shallow))?.text.contains("- Tu foco real: 11–12 y 15–17 (65 sesiones en 20 días).") == true)
}
