import AppKit
@testable import DesktopComposition
import NativeApp
import CalendarDomain
import TasksDomain
@testable import PlannerUI
@testable import AppShell

/// Real time per task: dropping starts, one active task at a time, pauses left out, done or «En revisión» stops it,
/// and the day log for Gestor. Fixture clock: Saturday 14:00; temporary folders only.
@MainActor func organizerFocusChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try stateChecks(check)
    try dropChecks(root.appendingPathComponent("drop"), check)
    try timeAndLogChecks(root.appendingPathComponent("time"), check)
}

@MainActor private func stateChecks(_ check: (String, Bool) throws -> Void) throws {
    let old = try JSONDecoder().decode(OrganizerState.self, from: Data(#"{"sessionTasks":{"s1":"t1"},"blockTasks":{},"closeDay":{"x":1}}"#.utf8))
    let odd = try JSONDecoder().decode(OrganizerState.self, from: Data(#"{"sessionTasks":{"s1":"t1"},"focusSwitches":"x","tasksDone":3}"#.utf8))
    try check("An older state without focusSwitches loads with its links, and a damaged one does not lose them",
        old.sessionTasks == ["s1": "t1"] && old.focusSwitches.isEmpty && odd.sessionTasks == ["s1": "t1"] && odd.focusSwitches.isEmpty && odd.tasksDone.isEmpty)
    var state = OrganizerState(); state.focusSwitches["s"] = [FocusSwitch(taskID: "t", at: Date(timeIntervalSince1970: 1_800_000_000)), FocusSwitch(taskID: nil, at: Date(timeIntervalSince1970: 1_800_000_600))]
    try check("Focus switches survive a save", try JSONDecoder().decode(OrganizerState.self, from: JSONEncoder().encode(state)) == state)
}

@MainActor private func dropChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    _ = try fixture.start()
    let organizer = fixture.organizer, planner = organizer.screen.planner
    let practice = fixture.taskID("t1"), demo = fixture.taskID("t4")

    // The current hour without a block: opens composition starting now; confirming starts it at once.
    planner.onDropTask(practice, fixture.at(14)); organizer.commitComposing()
    let created = fixture.service.events.first { OrganizerPlan.taskID(url: $0.url) == practice }
    try check("Dropping on the hour now makes a one-hour block from this minute without asking",
        created.map { CalendarDates.parse($0.start) == fixture.at(14) && CalendarDates.parse($0.end) == fixture.at(15) } == true)
    try check("…and starts its session with the task active", organizer.openSession.map { organizer.sessionBlock($0) == created?.eventID } == true
        && organizer.activeTask == practice && organizer.screen.column.context.activeID == practice
        && organizer.state.blockTasks[created?.eventID ?? ""] == [BlockTask(taskID: practice, minutes: 0)])
    let detail = organizer.blockDetail(created?.eventID ?? "")
    try check("The block card marks the active task «ahora»", detail?.blockTasks.first.map { $0.active && $0.trailing == "ahora" } == true)

    // Its session paused: a task dropped on the block resumes it, and its time counts.
    let budget = fixture.taskID("t2")
    try runtime(fixture).pause()
    fixture.clock.now = fixture.at(14, 10).timeIntervalSince1970 * 1000
    planner.onDropTaskInBlock(budget, created?.eventID ?? "")
    fixture.clock.now = fixture.at(14, 20).timeIntervalSince1970 * 1000
    try check("Dropping on the block of a paused session resumes it and the dropped task accumulates time",
        organizer.openSession?.phase == "running" && organizer.activeTask == budget
            && organizer.taskTimes(in: DateInterval(start: fixture.today, duration: 86400)).tasks[budget]?.seconds == 600)

    // Later hours and blocks: planning only.
    planner.onDropTask(demo, fixture.at(18)); organizer.commitComposing()
    try check("A later hour plans a block without asking and leaves the running task alone", fixture.service.events.contains { OrganizerPlan.taskID(url: $0.url) == demo } && organizer.activeTask == budget)
    organizer.createBlock(title: "Tarde", start: fixture.at(19), end: fixture.at(20), taskID: nil)
    let later = fixture.service.events.first { $0.title == "Tarde" }!.eventID
    organizer.render()
    planner.onDropTaskInBlock(demo, later)
    try check("A later block takes the task without asking and leaves the running task alone", organizer.state.blockTasks[later]?.map(\.taskID) == [demo] && organizer.activeTask == budget)
    try runtime(fixture).finish()
    organizer.stop()
}

@MainActor private func runtime(_ fixture: OrganizerFixture) -> RuntimeCommands { fixture.runtime.commands }

@MainActor private func timeAndLogChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root)
    let organizer = fixture.organizer, planner = organizer.screen.planner
    let plan = root.appendingPathComponent("omb"), day = OrganizerFixture.day(fixture.today)
    try FileManager.default.createDirectory(at: plan, withIntermediateDirectories: true)
    try writeGestorDay(plan, day, gestorDayJSON(day, items: [gestorItem("t3", "Llamar al gestor"), gestorItem("t2", "Revisar presupuesto", minutes: 25),
                                                          gestorItem("t5", "Ideas para el blog"), gestorItem("t4", "Preparar demo")]))
    organizer.services.planFolder = plan
    organizer.logDelay = 0.05
    _ = try fixture.start()
    func set(_ hour: Int, _ minute: Int) { fixture.clock.now = fixture.at(hour, minute).timeIntervalSince1970 * 1000 }
    let practice = fixture.taskID("t1"), budget = fixture.taskID("t2"), call = fixture.taskID("t3"), demo = fixture.taskID("t4")
    // A morning block where «Preparar demo» was closed «No hecho» (an outcome saved before the one-check card).
    organizer.createBlock(title: "Mañana", start: fixture.at(10), end: fixture.at(11), taskID: demo)
    let morning = fixture.service.events.first { $0.title == "Mañana" }!.eventID
    organizer.render()
    organizer.state.blockTasks[morning] = [BlockTask(taskID: demo, minutes: 60, outcome: "missed")]
    organizer.noteBlockDay(morning); organizer.saveState()
    organizer.createBlock(title: "Trabajo con IA", start: fixture.at(13), end: fixture.at(17), taskID: practice)
    let block = fixture.service.events.first { $0.title == "Trabajo con IA" }!.eventID
    organizer.render()

    planner.onDropTaskInBlock(call, block)
    let session = organizer.openSession?.id ?? ""
    try check("Dropping on the block in progress asks nothing, starts its session and makes the task active",
        organizer.openSession.map { organizer.sessionBlock($0) == block } == true && organizer.activeTask == call
            && organizer.state.blockTasks[block]?.map(\.taskID) == [practice, call])
    set(14, 20)
    planner.onDropTaskInBlock(budget, block)
    try check("A second task dropped becomes the active one; the first is paused (one at a time)",
        organizer.activeTask == budget && organizer.openSession?.id == session && organizer.state.focusSwitches[session]?.map(\.taskID) == [call, budget]
            && organizer.screen.column.context.activeID == budget)
    set(14, 30); try runtime(fixture).pause()
    set(14, 40); try runtime(fixture).resume()
    set(14, 50)
    planner.onDropTaskInBlock(call, block)
    try check("Dropping a task already in the block makes it active again", organizer.activeTask == call)
    set(15, 0)
    let range = DateInterval(start: fixture.today, duration: 86400)
    let split = organizer.taskTimes(in: range)
    try check("Real time splits between the two tasks without the pause: 30 and 20 min",
        split.tasks[call]?.seconds == 1800 && split.tasks[budget]?.seconds == 1200 && split.focus == 3000
            && split.tasks[call]?.first == fixture.at(14) && split.tasks[call]?.sessions.count == 1)
    organizer.render()
    try check("The block card marks only the active task, with no minutes per task",
        organizer.blockDetail(block)?.blockTasks.map(\.trailing) == ["", "ahora", ""])

    // Done stops it; the session keeps running.
    organizer.complete(call)
    try check("Marking the active task done stops it and closes it «Completado» in the block; the session goes on",
        organizer.activeTask == nil && organizer.openSession?.id == session
            && organizer.state.blockTasks[block]?.first { $0.taskID == call }?.outcome == "complete" && organizer.state.tasksDone[call] == fixture.at(15))
    spin { fixture.source.items["t3"]?.completed == true }
    planner.onDropTaskInBlock(practice, block)
    set(15, 10)
    planner.onDropTaskInBlock(budget, block)
    set(15, 20)
    fixture.source.items["t2"]?.status = "En Revisión"
    Task { await organizer.refresh() }
    spin { organizer.refreshing }; spin { !organizer.refreshing }
    try check("A task «En revisión» in its origin stops on refresh and closes «Completado»",
        organizer.activeTask == nil && organizer.state.blockTasks[block]?.first { $0.taskID == budget }?.outcome == "complete"
            && organizer.openSession?.id == session)

    // The log: hecha / parcial / sin tocar / no hecha, a task outside the list, written only under registro/.
    let file = plan.appendingPathComponent("registro/registro-\(day).json")
    spin { !organizer.logPending }
    DesktopOrganizer.flushLogs()
    let log = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let entries = Dictionary(((log?["tasks"] as? [[String: Any]]) ?? []).map { (($0["task"] as? [String: Any])?["originID"] as? String ?? "", $0) }, uniquingKeysWith: { a, _ in a })
    func field(_ id: String, _ key: String) -> Any? { entries[id]?[key] }
    try check("The log names its schema, day, the list's revision and the focus minutes (pauses out)",
        log?["schema"] as? String == "deep-work.log/1" && log?["day"] as? String == day && log?["todayRevision"] as? Int == 3
            && log?["focusMinutes"] as? Int == 70 && (log?["generatedAt"] as? String).flatMap(OriginTime.instant) != nil)
    try check("Done tasks are «hecha» with their real time; «En revisión» counts as done",
        field("t3", "outcome") as? String == "hecha" && field("t3", "realMinutes") as? Int == 30 && field("t3", "sessions") as? Int == 1
            && field("t3", "doneAt") as? String != nil && field("t2", "outcome") as? String == "hecha" && field("t2", "realMinutes") as? Int == 30
            && field("t2", "estimateMinutes") as? Int == 25 && field("t3", "inToday") as? Bool == true)
    try check("A list task without time is «sin tocar»; one closed «No hecho» is «no hecha»",
        field("t5", "outcome") as? String == "sin tocar" && field("t5", "realMinutes") as? Int == 0 && field("t5", "firstStartedAt") is NSNull
            && field("t4", "outcome") as? String == "no hecha")
    try check("A task worked outside the list is logged too, «parcial»",
        field("t1", "outcome") as? String == "parcial" && field("t1", "inToday") as? Bool == false && field("t1", "realMinutes") as? Int == 10
            && field("t1", "project") as? String == "Universidad")
    try check("Only registro/ is written under the plan folder",
        Set((try? FileManager.default.contentsOfDirectory(atPath: plan.path)) ?? []) == ["propuestas", "registro"]
            && (try? FileManager.default.contentsOfDirectory(atPath: plan.appendingPathComponent("registro").path)) == ["registro-\(day).json"])

    // The log was lost for days when its folder, outside the app's data, was deleted.
    let home = plan.appendingPathComponent("home"), data = home.appendingPathComponent("Library/Application Support/Deep Work")
    try check("In production the log is kept with the app's data, where the weekly report reads it",
        OrganizerProduction(directory: data, home: home).services.planFolder?.path == data.appendingPathComponent("Organizer").path)

    // Coalesced: many events, one write.
    let writes = organizer.logWrites
    organizer.lastLog = [:]
    for _ in 0..<5 { organizer.scheduleLog() }
    spin { organizer.logWrites > writes }
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    try check("Events close together give a single write", organizer.logWrites == writes + 1)
    organizer.lastLog = [:]
    organizer.scheduleLog()
    spin { organizer.logWrites > writes + 1 }
    organizer.scheduleLog()
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    try check("Nothing new: no rewrite", organizer.logWrites == writes + 2)

    // A block's outcome counts on its day even when the calendar no longer shows that block (another week shown,
    // or the event gone from what Google answers).
    func logged() -> [String: [String: Any]] {
        DesktopOrganizer.flushLogs()
        let log = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return Dictionary(((log?["tasks"] as? [[String: Any]]) ?? []).map { (($0["task"] as? [String: Any])?["originID"] as? String ?? "", $0) }, uniquingKeysWith: { a, _ in a })
    }
    let kept = fixture.service.events
    fixture.service.events.removeAll { $0.eventID == morning }
    organizer.anchor = fixture.today.addingTimeInterval(14 * 86400); organizer.render()
    organizer.anchor = fixture.today; organizer.render()
    spin { !organizer.reading.events.contains { $0.eventID == morning } }
    organizer.lastLog = [:]
    organizer.writeLog(fixture.today, list: organizer.gestorToday)
    try check("«No hecho» in a block stays in the log while the calendar does not show the block",
        !organizer.reading.events.contains { $0.eventID == morning } && logged()["t4"]?["outcome"] as? String == "no hecha")
    fixture.service.events = kept

    // An event just before midnight whose write runs after it still rewrites that day's log.
    try FileManager.default.removeItem(at: file)
    organizer.lastLog = [:]
    fixture.clock.now = (fixture.at(23, 59).timeIntervalSince1970 + 30) * 1000
    organizer.scheduleLog()
    fixture.clock.now = (fixture.at(23, 59).timeIntervalSince1970 + 90) * 1000
    spin { !organizer.logPending }
    spin { DesktopOrganizer.flushLogs(); return FileManager.default.fileExists(atPath: file.path) }
    try check("A write delayed past midnight goes to the day of its event", FileManager.default.fileExists(atPath: file.path))
    try runtime(fixture).finish()
    organizer.stop()

    // Without the plan folder nothing is written.
    let bare = try OrganizerFixture(root.appendingPathComponent("bare"))
    _ = try bare.start()
    bare.organizer.logDelay = 0.01
    bare.organizer.screen.planner.onDropTask(bare.taskID("t3"), bare.at(14)); bare.organizer.commitComposing()
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    let anyLog = FileManager.default.enumerator(atPath: root.appendingPathComponent("bare").path)?.contains { ($0 as? String)?.contains("registro") == true } ?? false
    try check("Without the plan folder no log is written", bare.organizer.activeTask != nil && bare.organizer.logWrites == 0 && !anyLog)
    try bare.runtime.commands.finish()
    bare.organizer.stop()
}
