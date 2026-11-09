import Foundation
import AssistantDomain

/// docs/ORGANIZER-VERIFICATION.md «Qué recibe la IA», row by row, as payload sections and their item fields.
/// The chat itself («Siempre: lo escrito en el chat») travels apart, in the messages.
let allowedPayload: [AssistantFlow: (row: String, sections: [String: Set<String>])] = {
    let planTask: Set<String> = ["id", "title", "project", "source", "day", "due", "estimateMinutes", "overdue"]
    let slot: Set<String> = ["id", "title", "start", "end"]
    let plan: [String: Set<String>] = [
        "day": [], "tasks": planTask, "blocks": ["id", "taskID", "title", "start", "end", "kind", "own"],
        "events": slot, "routines": slot, "deepRealByHour": ["hour", "minutes"]]
    let period: Set<String> = ["label", "start", "end", "deepPlannedMinutes", "deepRealMinutes", "shallowRealMinutes",
                               "tasksDone", "iphoneMinutes", "projectMinutes", "iphoneByHour"]
    return [
        .organizeTomorrow: ("Tareas (también las atrasadas), bloques, eventos y rutinas del día; profundo real por franja horaria de las últimas 3 semanas (totales, sin apps)", plan),
        .replan: ("Tareas (también las atrasadas), bloques, eventos y rutinas del día; profundo real por franja horaria de las últimas 3 semanas (totales, sin apps)", plan),
        .closeDay: ("Tareas pendientes de hoy y atrasadas; bloques y lo real de hoy; intervalos de uso de apps del Mac y del iPhone de hoy (app, inicio, fin)",
                    ["day": [], "tasks": planTask, "blocks": ["id", "taskID", "title", "start", "end", "kind", "own", "realMinutes", "iphoneMinutes"],
                     "appIntervals": ["device", "app", "start", "end"]]),
        .inbox: ("Tareas de la bandeja (título, proyecto, origen, veces aplazada) y huecos libres de la semana",
                 ["inbox": ["id", "title", "project", "source", "postponedCount"], "freeSlots": ["start", "end"]]),
        .review: ("Totales de la semana o el mes y de las 3 anteriores; minutos de iPhone por franja horaria", ["periods": period]),
        .question: ("Lo anterior, solo del periodo preguntado", ["periods": period]),
        .chat: ("Tareas de hoy a una semana, la bandeja y hasta 30 tareas hechas (título, proyecto, origen); bloques con lo real, eventos y rutinas de esos días; uso de apps del Mac y del iPhone de hoy; huecos libres; profundo real por franja y totales de las últimas semanas; memorias de organización (instrucciones del Organizador y ACTIVE.md de cada ámbito) y resúmenes de reuniones de las últimas 2 semanas",
                ["day": [], "tasks": planTask, "inbox": ["id", "title", "project", "source", "postponedCount"],
                 "done": ["id", "title", "project", "source"], "blocks": ["id", "taskID", "title", "start", "end", "kind", "own", "realMinutes", "iphoneMinutes"],
                 "events": slot, "routines": slot, "deepRealByHour": ["hour", "minutes"],
                 "appIntervals": ["device", "app", "start", "end"], "freeSlots": ["start", "end"], "periods": period,
                 "notes": ["scope", "text"], "meetings": ["title", "day", "text"]]),
    ]
}()

func contextChecks(_ checks: Checks) throws {
    let input = fixtureInput()
    let asked = DateInterval(start: at("2026-10-26T00:00:00+01:00"), end: at("2026-11-02T00:00:00+01:00"))
    for flow in AssistantFlow.allCases {
        let context = AssistantContext(flow: flow, input: input, period: asked)
        let payload = object(context), allowed = allowedPayload[flow]!
        try checks.expect("\(flow) sends exactly the sections of its row «\(allowed.row)»",
                          Set(payload.keys) == Set(allowed.sections.keys).union(["flow"]))
        for (section, fields) in allowed.sections where !fields.isEmpty {
            try checks.expect("\(flow) \(section) items carry only the allowed fields", keys(payload[section]).isSubset(of: fields))
        }
        let json = context.json()
        try checks.expect("\(flow) never sends task notes or window titles", !json.contains("NOTA-SECRETA") && !json.contains("VENTANA-SECRETA"))
    }

    let chat = AssistantContext(flow: .chat, input: input)
    try checks.expect("Chat notes skip empty files", chat.notes?.map(\.scope) == ["Organizador"])
    try checks.expect("Chat meetings are the last two weeks up to today, newest first",
                      chat.meetings?.map(\.title) == ["Daily 08-11-2026", "Daily 30-10-2026"])
    var long = input
    long.notes = [AssistantNote(scope: "Budgy", text: String(repeating: "a", count: AssistantContext.noteLimit + 50))]
    long.meetings = (0..<15).map { AssistantMeeting(title: "M\($0)", day: "2026-11-08", text: String(repeating: "b", count: AssistantContext.meetingLimit + 1)) }
    let capped = AssistantContext(flow: .chat, input: long)
    try checks.expect("A long note keeps its start and says it was cut",
                      capped.notes?.first?.text.hasPrefix(String(repeating: "a", count: AssistantContext.noteLimit)) == true
                      && capped.notes?.first?.text.hasSuffix("…[recortado]") == true
                      && capped.notes!.first!.text.count == AssistantContext.noteLimit + "\n…[recortado]".count)
    try checks.expect("At most ten meetings, each cut", capped.meetings?.count == AssistantContext.meetingCount
                      && capped.meetings!.allSatisfy { $0.text.hasSuffix("…[recortado]") })
    for flow in AssistantFlow.allCases where flow != .chat {
        let json = AssistantContext(flow: flow, input: input).json()
        try checks.expect("\(flow) never receives notes or meetings", !json.contains("Plan realista") && !json.contains("granja"))
    }

    let tomorrow = object(AssistantContext(flow: .organizeTomorrow, input: input))
    let tomorrowTasks = (tomorrow["tasks"] as! [[String: Any]]).map { $0["id"] as! String }
    try checks.expect("Organize tomorrow receives tomorrow's, today's pending and overdue tasks, not done, inbox or later ones",
                      Set(tomorrowTasks) == ["t-practica", "t-diseno", "t-atrasada"])
    try checks.expect("Organize tomorrow marks the task of 3 days ago as overdue",
                      (tomorrow["tasks"] as! [[String: Any]]).first { $0["id"] as? String == "t-atrasada" }?["overdue"] as? Bool == true)
    try checks.expect("Organize tomorrow sends only tomorrow's blocks, events and routines",
                      (tomorrow["day"] as? String) == "2026-11-09"
                      && Set((tomorrow["blocks"] as! [[String: Any]]).map { $0["id"] as! String }) == ["b-diseno", "b-ajeno"]
                      && (tomorrow["events"] as! [[String: Any]]).map { $0["id"] as! String } == ["e-comida"]
                      && (tomorrow["routines"] as! [[String: Any]]).count == 1)
    try checks.expect("Organize tomorrow sends deep real per hour totals",
                      (tomorrow["deepRealByHour"] as! [[String: Any]]).count == 2)

    let close = object(AssistantContext(flow: .closeDay, input: input))
    let closeTasks = (close["tasks"] as! [[String: Any]]).map { $0["id"] as! String }
    try checks.expect("Close day lists today's pending and the overdue task (unit test of the plan)", Set(closeTasks) == ["t-practica", "t-atrasada"])
    try checks.expect("Close day sends today's real per block",
                      (close["blocks"] as! [[String: Any]]).map { "\($0["id"]!)/\($0["realMinutes"]!)/\($0["iphoneMinutes"]!)" } == ["b-practica/100/15"])
    try checks.expect("Close day sends today's Mac and iPhone intervals as app, start and end",
                      (close["appIntervals"] as! [[String: Any]]).map { "\($0["device"]!):\($0["app"]!)" } == ["mac:Xcode", "iphone:Instagram"])

    let inbox = object(AssistantContext(flow: .inbox, input: input))
    try checks.expect("Inbox sends only undated tasks with their postponed count",
                      (inbox["inbox"] as! [[String: Any]]).map { "\($0["id"]!)/\($0["postponedCount"]!)" } == ["t-bandeja/4"])
    try checks.expect("Inbox sends only this week's free slots", (inbox["freeSlots"] as! [[String: Any]]).count == 1)

    let review = object(AssistantContext(flow: .review, input: input))
    try checks.expect("Review sends the current period and the 3 previous ones",
                      (review["periods"] as! [[String: Any]]).map { $0["label"] as! String } == ["Semana 45", "Semana 44", "Semana 43", "Semana 42"])
    let question = object(AssistantContext(flow: .question, input: input, period: asked))
    try checks.expect("A history question sends only the period asked about",
                      (question["periods"] as! [[String: Any]]).map { $0["label"] as! String } == ["Semana 44"])
    try checks.expect("A history question without a period sends no periods",
                      (object(AssistantContext(flow: .question, input: input))["periods"] as! [Any]).isEmpty)
}
