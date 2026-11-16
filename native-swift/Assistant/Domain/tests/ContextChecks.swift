import Foundation
import AssistantDomain

/// docs/ORGANIZER-VERIFICATION.md «Qué recibe la IA», row by row, as payload sections and their item fields.
/// The chat itself («Siempre: lo escrito en el chat») travels apart, in the messages.
let allowedPayload: [AssistantFlow: (row: String, sections: [String: Set<String>])] = {
    let planTask: Set<String> = ["id", "title", "project", "source", "day", "due", "estimateMinutes", "overdue"]
    let slot: Set<String> = ["id", "title", "start", "end"]
    let done: Set<String> = ["id", "title", "project", "source", "completedAt"]
    let thread: Set<String> = ["title", "project", "start", "end", "messages", "result"]
    let plan: [String: Set<String>] = [
        "day": [], "tasks": planTask, "blocks": ["id", "taskID", "title", "start", "end", "kind", "own"],
        "events": slot, "routines": slot, "deepRealByHour": ["hour", "minutes"]]
    let period: Set<String> = ["label", "start", "end", "deepPlannedMinutes", "deepRealMinutes", "shallowRealMinutes",
                               "tasksDone", "iphoneMinutes", "projectMinutes", "iphoneByHour"]
    return [
        .organizeTomorrow: ("Tareas (también las atrasadas), bloques, eventos y rutinas del día; profundo real por franja horaria de las últimas 4 semanas, sin el iPhone (totales, sin apps); horas de foco reales (con 10 sesiones en 5 días) y desvío de estimación por proyecto (con 5 tareas cerradas)", plan),
        .replan: ("Tareas (también las atrasadas), bloques, eventos y rutinas del día; profundo real por franja horaria de las últimas 4 semanas, sin el iPhone (totales, sin apps); horas de foco reales (con 10 sesiones en 5 días) y desvío de estimación por proyecto (con 5 tareas cerradas)", plan),
        .closeDay: ("Tareas pendientes de hoy y atrasadas; tareas cerradas hoy con su hora; bloques y lo real de hoy; intervalos de uso de apps del Mac y del iPhone de hoy (app, inicio, fin); hilos de T3 Code de ayer y hoy (título, proyecto, cuándo escribió y sus últimos mensajes); desvío de estimación por proyecto (con 5 tareas cerradas). «Hoy» dura hasta las 5:00",
                    ["day": [], "tasks": planTask, "done": done, "blocks": ["id", "taskID", "title", "start", "end", "kind", "own", "realMinutes", "iphoneMinutes", "doneTaskIDs", "work"],
                     "appIntervals": ["device", "app", "start", "end"], "threads": thread]),
        .inbox: ("Tareas de la bandeja (título, proyecto, origen, veces aplazada) y huecos libres de la semana",
                 ["inbox": ["id", "title", "project", "source", "postponedCount"], "freeSlots": ["start", "end"]]),
        .review: ("Totales de la semana o el mes y de las 3 anteriores; minutos de iPhone por franja horaria; desvío de estimación por proyecto", ["periods": period]),
        .question: ("Lo anterior, solo del periodo preguntado", ["periods": period]),
        .chat: ("Tareas de hoy a una semana, la bandeja y hasta 30 tareas hechas (título, proyecto, origen, hora de cierre; las últimas primero); bloques con lo real, eventos y rutinas de esos días; uso de apps del Mac y del iPhone de hoy; huecos libres; profundo real por franja, horas de foco, desvío de estimación por proyecto y totales de las últimas semanas; memorias de organización (instrucciones del Organizador y ACTIVE.md de cada ámbito), hilos de T3 Code de ayer y hoy y resúmenes de reuniones de las últimas 2 semanas",
                ["day": [], "tasks": planTask, "inbox": ["id", "title", "project", "source", "postponedCount"],
                 "done": done, "blocks": ["id", "taskID", "title", "start", "end", "kind", "own", "realMinutes", "iphoneMinutes", "doneTaskIDs", "work"],
                 "events": slot, "routines": slot, "deepRealByHour": ["hour", "minutes"],
                 "appIntervals": ["device", "app", "start", "end"], "freeSlots": ["start", "end"], "periods": period,
                 "notes": ["scope", "text"], "meetings": ["title", "day", "text"], "threads": thread]),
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
    for flow in AssistantFlow.allCases where flow != .chat && flow != .closeDay {
        try checks.expect("\(flow) never receives T3 Code threads", !AssistantContext(flow: flow, input: input).json().contains("franja de actividad"))
    }

    // Ángel's day runs until 5:00.
    var night = input
    night.now = at("2026-11-09T00:27:00+01:00")
    night.appIntervals.append(AssistantAppInterval(device: .mac, app: "T3 Code", start: at("2026-11-09T00:24:00+01:00"), end: at("2026-11-09T00:27:00+01:00")))
    let lateChat = AssistantContext(flow: .chat, input: night), lateClose = object(AssistantContext(flow: .closeDay, input: night))
    try checks.expect("Before 5:00 the chat's «hoy» is still the day being closed, with all its app use",
                      lateChat.day == "2026-11-08" && lateChat.appIntervals?.map(\.app) == ["Xcode", "Instagram", "T3 Code"])
    try checks.expect("Before 5:00 closing the day closes the day before", lateClose["day"] as? String == "2026-11-08"
                      && (lateClose["blocks"] as! [[String: Any]]).map { $0["id"] as! String } == ["b-practica"])
    night.now = at("2026-11-09T05:00:00+01:00")
    try checks.expect("From 5:00 «hoy» is the calendar day", AssistantContext(flow: .chat, input: night).day == "2026-11-09")
    // The night the clocks go forward (2:00 → 3:00) the day still ends at local 5:00, not five elapsed hours later.
    var spring = night
    spring.timeZone = TimeZone(identifier: "Europe/Madrid")!
    spring.now = at("2026-03-29T05:30:00+02:00")
    var fall = spring
    fall.now = at("2026-10-25T04:30:00+01:00")
    try checks.expect("A clock change at night does not move the 5:00 boundary",
                      AssistantContext(flow: .chat, input: spring).day == "2026-03-29" && AssistantContext(flow: .chat, input: fall).day == "2026-10-24")

    // Done tasks carry when they were closed; closing the day keeps only today's.
    try checks.expect("Chat sends done tasks latest closed first, with their time",
                      chat.done?.map(\.id) == ["t-hecha", "t-hecha-antes"] && chat.done?.first?.completedAt == "2026-11-08T11:00:00+01:00")
    try checks.expect("Close day sends only the tasks closed today", (object(AssistantContext(flow: .closeDay, input: input))["done"] as! [[String: Any]]).map { $0["id"] as! String } == ["t-hecha"])

    // T3 Code: yesterday's and today's threads, latest first, capped.
    try checks.expect("Chat sends yesterday's and today's T3 threads, latest first",
                      chat.threads?.map(\.title) == ["Deep Work · franja de actividad", "Blockchain"])
    try checks.expect("Close day sends only today's T3 threads", (object(AssistantContext(flow: .closeDay, input: input))["threads"] as! [[String: Any]]).map { $0["title"] as! String } == ["Deep Work · franja de actividad"])
    var busy = input
    busy.threads = (0..<40).map { AssistantThread(title: "H\($0)", project: "P", first: at("2026-11-08T09:00:00+01:00"),
        last: at("2026-11-08T09:00:00+01:00").addingTimeInterval(Double($0) * 60),
        messages: (0..<10).map { "m\($0) " + String(repeating: "x", count: 400) }) }
    let many = AssistantContext(flow: .chat, input: busy)
    try checks.expect("At most 25 threads, the last 6 messages of each, each cut", many.threads?.count == AssistantContext.threadCount
                      && many.threads?.first?.title == "H39" && many.threads!.allSatisfy { $0.messages.count == AssistantContext.threadMessages }
                      && many.threads!.first!.messages.first!.hasPrefix("m4 ") && many.threads!.first!.messages.allSatisfy { $0.hasSuffix("…[recortado]") })
    var answered = input
    answered.threads[1].result = String(repeating: "r", count: AssistantContext.threadResultLimit + 20)
    let answer = AssistantContext(flow: .chat, input: answered).threads?.first?.result
    try checks.expect("A thread's last answer travels cut", answer?.hasPrefix(String(repeating: "r", count: AssistantContext.threadResultLimit)) == true
                      && answer?.hasSuffix("…[recortado]") == true && AssistantContext(flow: .chat, input: input).threads?.first?.result == nil)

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
