import Foundation
import AssistantDomain

/// Monday 09/11/2026 in Madrid: «Informe» 10:00–11:00 and «Correo» 11:00–12:00 are Deep Work's blocks, Comida 14–15.
func driftInput(now: String) -> AssistantInput {
    var input = AssistantInput(now: at(now), timeZone: madrid)
    input.tasks = [
        AssistantTask(id: "a", title: "Informe", project: "Budgy", source: "Notion", day: "2026-11-09", estimateMinutes: 60),
        AssistantTask(id: "b", title: "Correo", project: "Personal", source: "Todoist", day: "2026-11-09", estimateMinutes: 60),
    ]
    input.blocks = [
        AssistantBlock(id: "A", taskID: "a", title: "Informe", start: at("2026-11-09T10:00:00+01:00"), end: at("2026-11-09T11:00:00+01:00"), deep: true, own: true),
        AssistantBlock(id: "B", taskID: "b", title: "Correo", start: at("2026-11-09T11:00:00+01:00"), end: at("2026-11-09T12:00:00+01:00"), deep: false, own: true),
    ]
    input.events = [AssistantSlot(id: "comida", title: "Comida", start: at("2026-11-09T14:00:00+01:00"), end: at("2026-11-09T15:00:00+01:00"))]
    return input
}

func dayDriftChecks(_ checks: Checks) throws {
    let format = ISO8601DateFormatter(); format.timeZone = madrid
    func slots(_ reply: AssistantReply?) -> [String] {
        (reply?.proposal?.items ?? []).filter { $0.start != nil }.map {
            "\($0.blockID ?? $0.taskID ?? "")@\(format.string(from: $0.start!).dropFirst(11).prefix(5))-\(format.string(from: $0.end!).dropFirst(11).prefix(5))"
        }
    }

    // Late: 45 min after «Informe» should have started, with no session.
    let late = AssistantContext(flow: .replan, input: driftInput(now: "2026-11-09T10:45:00+01:00"))
    try checks.expect("A block not started 40 min after its time is a drift, keyed by the block and its time",
                      DayPlan.drift(late).map(\.cause) == [.late(minutes: 45)] && DayPlan.drift(late).first?.key == "late:A@2026-11-09T10:00:00+01:00")
    let lateReply = DayPlan.reply(late)
    try checks.expect("The plan moves the late block to now and pushes the next one, in order and with their length",
                      slots(lateReply) == ["A@10:45-11:45", "B@11:45-12:45"])
    try checks.expect("The late block depends on the move that frees its new slot, and the plan passes the AI's checks",
                      lateReply?.proposal?.rejected.isEmpty == true
                        && lateReply?.proposal?.items.first { $0.blockID == "A" }?.dependsOn.isEmpty == false)
    try checks.expect("The plan says what moved and why",
                      lateReply?.text.hasPrefix("**Reajusto el resto del día: muevo 2 bloques.**\n- «Informe» debía empezar hace 45 min.") == true
                        && lateReply?.text.contains("- «Correo» pasa a las 11:45.") == true)
    try checks.expect("«Empezar una hora más tarde» also moves the late blocks an hour later",
                      slots(DayPlan.reply(late, adjustments: [.later])).first == "A@11:45-12:45")

    let early = AssistantContext(flow: .replan, input: driftInput(now: "2026-11-09T10:30:00+01:00"))
    try checks.expect("Under 40 min late nothing is offered and the plan leaves the blocks alone",
                      DayPlan.drift(early).isEmpty && DayPlan.reply(early)?.proposal == nil)

    var started = driftInput(now: "2026-11-09T10:45:00+01:00")
    started.blocks[0].session = DateInterval(start: at("2026-11-09T10:05:00+01:00"), end: at("2026-11-09T10:45:00+01:00"))
    try checks.expect("A block with a session is not late", DayPlan.drift(AssistantContext(flow: .replan, input: started)).isEmpty)
    var done = driftInput(now: "2026-11-09T10:45:00+01:00")
    done.tasks[0] = AssistantTask(id: "a", title: "Informe", project: "Budgy", source: "Notion", day: "2026-11-09", done: true)
    try checks.expect("A block whose task is done stays where it is", DayPlan.drift(AssistantContext(flow: .replan, input: done)).isEmpty)
    var foreign = driftInput(now: "2026-11-09T10:45:00+01:00")
    foreign.blocks[0].own = false
    try checks.expect("A block Deep Work did not create is never moved", DayPlan.drift(AssistantContext(flow: .replan, input: foreign)).isEmpty)

    // A meeting lands on «Correo».
    var meeting = driftInput(now: "2026-11-09T09:30:00+01:00")
    meeting.events.append(AssistantSlot(id: "reunion", title: "Reunión", start: at("2026-11-09T11:30:00+01:00"), end: at("2026-11-09T13:30:00+01:00")))
    let meetingContext = AssistantContext(flow: .replan, input: meeting)
    try checks.expect("A meeting on a block still ahead is a drift, keyed by the meeting and its time",
                      DayPlan.drift(meetingContext).map(\.cause) == [.meeting(title: "Reunión")]
                        && DayPlan.drift(meetingContext).first?.key == "event:reunion@2026-11-09T11:30:00+01:00")
    try checks.expect("The block under the meeting moves forward to the first free slot after it, past lunch",
                      slots(DayPlan.reply(meetingContext)) == ["B@15:00-16:00"])

    // A meeting on both; only the second fits the short gap before a routine, yet it stays after the first.
    var order = driftInput(now: "2026-11-09T09:30:00+01:00")
    order.blocks[1] = AssistantBlock(id: "B", taskID: "b", title: "Correo", start: at("2026-11-09T10:30:00+01:00"), end: at("2026-11-09T11:00:00+01:00"), deep: false, own: true)
    order.events.append(AssistantSlot(id: "reunion", title: "Reunión", start: at("2026-11-09T10:00:00+01:00"), end: at("2026-11-09T11:00:00+01:00")))
    order.routines = [AssistantSlot(id: "pausa", title: "Pausa", start: at("2026-11-09T11:45:00+01:00"), end: at("2026-11-09T12:00:00+01:00"))]
    try checks.expect("Moved blocks keep their order even when a later, shorter one would fit an earlier gap",
                      slots(DayPlan.reply(AssistantContext(flow: .replan, input: order))) == ["A@12:00-13:00", "B@13:00-13:30"])

    // «Informe» runs 20 min past its end and «Correo» was next.
    var overrun = driftInput(now: "2026-11-09T11:20:00+01:00")
    overrun.blocks[0].session = DateInterval(start: at("2026-11-09T10:00:00+01:00"), end: at("2026-11-09T11:20:00+01:00"))
    let overrunContext = AssistantContext(flow: .replan, input: overrun)
    try checks.expect("A session 15 min or more past its block is a drift for the block it pushes",
                      DayPlan.drift(overrunContext).map(\.cause) == [.overrun(minutes: 20)])
    try checks.expect("The pushed block starts when the session is at", slots(DayPlan.reply(overrunContext)) == ["B@11:20-12:20"])
    overrun.blocks[0].session = DateInterval(start: at("2026-11-09T10:00:00+01:00"), end: at("2026-11-09T11:10:00+01:00"))
    overrun.now = at("2026-11-09T11:10:00+01:00")
    try checks.expect("Ten minutes over is not a drift yet", DayPlan.drift(AssistantContext(flow: .replan, input: overrun)).isEmpty)

    // At 19:00 «Informe» (17:00–18:30) no longer fits before 20:00.
    var evening = driftInput(now: "2026-11-09T19:00:00+01:00")
    evening.blocks = [AssistantBlock(id: "A", taskID: "a", title: "Informe", start: at("2026-11-09T17:00:00+01:00"), end: at("2026-11-09T18:30:00+01:00"), deep: true, own: true)]
    let eveningReply = DayPlan.reply(AssistantContext(flow: .replan, input: evening))
    let tomorrow = eveningReply?.proposal?.items.first { $0.kind == .setDue }
    try checks.expect("What no longer fits is offered for tomorrow, unticked, and its task is not placed again",
                      tomorrow?.taskID == "a" && tomorrow?.due == "2026-11-10" && eveningReply?.proposal?.unchecked == [tomorrow?.id ?? ""]
                        && eveningReply?.proposal?.items.contains { $0.kind == .createBlock && $0.taskID == "a" } == false
                        && eveningReply?.text.contains("- «Informe» ya no cabe hoy; márcala si la pasas a mañana.") == true)

    let night = AssistantContext(flow: .replan, input: driftInput(now: "2026-11-09T21:00:00+01:00"))
    try checks.expect("Outside 8:00–20:00 nothing is offered on its own", DayPlan.drift(night).isEmpty)
}
