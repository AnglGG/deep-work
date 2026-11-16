import AppKit
@testable import DesktopComposition
import CalendarDomain
import TasksDomain
import AssistantDomain
@testable import AssistantUI
import DeepWorkMCP
@testable import AppShell

/// Gestor's day plan from the Syncthing folder: checked whole, offered once per revision in ProposalList (never over
/// another proposal), applied only on «Guardar», with its receipt; a new revision never re-applies an operation.
@MainActor func organizerGestorPlanChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root.appendingPathComponent("fixture"))
    try check("Gestor plan fixture starts", try fixture.start())
    let organizer = fixture.organizer, source = fixture.source, shell = fixture.app.shell!
    let folder = root.appendingPathComponent("omb", isDirectory: true)
    let proposals = folder.appendingPathComponent("propuestas", isDirectory: true), receipts = folder.appendingPathComponent("recibos")
    try FileManager.default.createDirectory(at: proposals, withIntermediateDirectories: true)
    organizer.services.planFolder = folder
    fixture.clock.now = fixture.at(8).timeIntervalSince1970 * 1000
    let today = OrganizerFixture.day(fixture.today), tomorrow = OrganizerFixture.day(fixture.today, 1), later = OrganizerFixture.day(fixture.today, 2)
    let iso = ISO8601DateFormatter(); iso.timeZone = .current
    func at(_ hour: Int, _ minute: Int = 0) -> String { iso.string(from: fixture.at(hour, minute)) }
    func block(_ id: String, _ start: (Int, Int), _ end: (Int, Int), _ title: String, task: [String: Any]? = nil) -> [String: Any] {
        var operation: [String: Any] = ["operationId": id, "action": "block", "start": at(start.0, start.1), "end": at(end.0, end.1), "title": title]
        operation["task"] = task
        return operation
    }
    func plan(_ revision: Int, _ operations: [[String: Any]], extra: [String: Any] = [:]) -> [String: Any] {
        ["schema": "deep-work.plan/1", "planId": "omb-plan-\(today)", "revision": revision, "generatedAt": at(8), "timeZone": TimeZone.current.identifier,
         "planDate": today, "expiresAt": iso.string(from: fixture.today.addingTimeInterval(86_400)), "summary": "Redes primero",
         "operations": operations].merging(extra) { $1 }
    }
    func publish(_ object: [String: Any]) throws {
        try JSONSerialization.data(withJSONObject: object).write(to: proposals.appendingPathComponent("plan-\(today).json"))
    }
    func runCheck() { var done = false; Task { await organizer.checkGestorPlan(); done = true }; spin { done } }
    func receipt() -> [String: Any] {
        (try? Data(contentsOf: receipts.appendingPathComponent("recibo-\(today).json")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }
    /// Receipts are written on a background queue: wait for the expected one.
    func receipt(_ expected: ([String: Any]) -> Bool) -> Bool { spin { expected(receipt()) } }
    func counts(_ expected: [String: Int]) -> Bool { receipt { $0["counts"] as? [String: Int] == expected } }
    let proposals_ = { organizer.composer.proposals }

    // The whole file is checked; anything outside the contract refuses it (no partial plan).
    func refused(_ object: [String: Any]) -> Bool {
        (try? GestorPlan.decode(JSONSerialization.data(withJSONObject: object))) == nil
    }
    try check("A plan with another schema, an unknown field, a delete/complete action or a block of another day is refused whole",
        refused(plan(1, [], extra: ["schema": "deep-work.plan/2"])) && refused(plan(1, [], extra: ["owner": "x"]))
        && refused(plan(1, [["operationId": "x", "action": "complete", "task": ["origin": "todoist", "originID": "t1"]]]))
        && refused(plan(1, [["operationId": "x", "action": "block", "start": iso.string(from: fixture.at(10).addingTimeInterval(86_400)),
                             "end": iso.string(from: fixture.at(11).addingTimeInterval(86_400)), "title": "Mañana"]]))
        && refused(plan(1, [["operationId": "x", "action": "move", "task": ["origin": "notion", "originID": "abc"], "date": tomorrow]]))
        && !refused(plan(1, [])))

    let t1 = ["origin": "todoist", "originID": "t1", "due": today], t4 = ["origin": "todoist", "originID": "t4", "due": tomorrow]
    let first: [[String: Any]] = [
        block("b1", (10, 0), (11, 0), "Redes", task: t1),
        block("b2", (11, 30), (12, 0), "Correo"),
        ["operationId": "m1", "action": "move", "task": t4, "date": later],
        block("b3", (15, 0), (16, 0), "Fantasma", task: ["origin": "todoist", "originID": "no-existe"]),
        block("b4", (13, 0), (13, 30), "Encima de Caminar"),
    ]
    // Another proposal is being edited: the plan waits and says so; it never replaces it.
    var sent = false
    Task { try await organizer.mcpHandlers.propose(MCPProposal(id: UUID(), receivedAt: Date(), summary: nil,
        content: .tasks([.create(title: "Otra", due: nil, estimateMinutes: nil, project: nil)]))); sent = true }
    spin { sent }
    try publish(plan(1, first))
    runCheck()
    try check("While another proposal is open the plan waits and says so", proposals_().proposal?.items.map(\.id) == ["m1"]
        && shell.view.notice.stringValue.contains("Plan de Gestor esperando"))
    proposals_().onDiscard()
    let writes = source.writes.count, events = fixture.service.events.count
    runCheck()
    let shown = proposals_().proposal
    try check("Then it arrives as one proposal: blocks and the explicit move, with what cannot be offered set apart",
        shown?.items.map(\.id) == ["g:b1", "g:b2", "g:m1"] && Set(shown?.rejected.compactMap(\.id) ?? []) == ["g:b3", "g:b4"]
        && shown?.items.first?.taskID == fixture.taskID("t1") && organizer.screen.aiOpen
        && shell.view.notice.stringValue.contains("Plan de Gestor recibido: Redes primero"))
    try check("Nothing is written before «Guardar»", source.writes.count == writes && fixture.service.events.count == events)
    try check("The receipt says proposed and pending, and why the unknown task waits", counts(["proposed": 5, "applied": 0, "discarded": 0, "pending": 5, "failed": 0])
        && receipt { ($0["operations"] as? [[String: Any]])?.first { $0["operationId"] as? String == "b3" }?["detail"] as? String
            == "la tarea no está en Deep Work (aún sin sincronizar o ya hecha)" })
    runCheck()
    try check("The same revision is not offered twice", proposals_().proposal?.items.map(\.id) == ["g:b1", "g:b2", "g:m1"] && proposals_().saving == .editing)

    try publish(plan(2, first + [block("b5", (17, 0), (17, 30), "Repaso")]))
    runCheck()
    try check("A new revision never replaces the plan being edited", proposals_().proposal?.items.map(\.id) == ["g:b1", "g:b2", "g:m1"])
    proposals_().setChecked("g:b2", false)
    proposals_().save()
    try check("«Guardar» writes the ticked operations: the task's block in Google and the new day through the engine",
        spin { if case .saved = proposals_().saving { true } else { false } }
        && spin { fixture.service.events.contains { OrganizerPlan.taskID(url: $0.url) == fixture.taskID("t1") } }
        && spin { source.items["t4"]?.due?.date == later } && !fixture.service.events.contains { $0.title == "Correo" })
    try check("Its receipt: applied, discarded (left unticked) and pending",
        counts(["proposed": 5, "applied": 2, "discarded": 1, "pending": 2, "failed": 0]))

    // A new revision: what was saved or discarded is not offered again.
    organizer.setAIOpen(false)
    try publish(plan(2, first + [block("b5", (17, 0), (17, 30), "Repaso")]))
    runCheck()
    try check("A new revision only offers the new and still pending operations", proposals_().proposal?.items.map(\.id) == ["g:b5"]
        && Set(proposals_().proposal?.rejected.compactMap(\.id) ?? []) == ["g:b3", "g:b4"])
    proposals_().onDiscard()
    try check("«Descartar» counts as discarded in the receipt", counts(["proposed": 6, "applied": 2, "discarded": 2, "pending": 2, "failed": 0]))

    // A save that never reported back: an operation already in Google counts as applied, not offered again.
    organizer.state.gestorPlans["omb-plan-\(today)"]?.operations["b1"] = .init(status: .applying)
    try publish(plan(3, first + [block("b5", (17, 0), (17, 30), "Repaso")]))
    runCheck()
    try check("An uncertain operation is checked before offering it again", organizer.state.gestorPlans["omb-plan-\(today)"]?.operations["b1"]?.status == .applied
        && proposals_().proposal == nil)

    // Refusals: an invalid file and a symbolic link are never offered, and the receipt says why.
    try Data("{\"schema\":\"otro\"}".utf8).write(to: proposals.appendingPathComponent("plan-\(today).json"))
    runCheck()
    try check("An invalid file leaves a «rechazado» receipt and a notice", receipt { $0["status"] as? String == "rechazado" }
        && shell.view.notice.stringValue.contains("Plan de Gestor no válido"))
    try FileManager.default.removeItem(at: proposals.appendingPathComponent("plan-\(today).json"))
    let elsewhere = root.appendingPathComponent("fuera.json")
    try JSONSerialization.data(withJSONObject: plan(4, [block("b9", (18, 0), (18, 30), "Desde fuera")])).write(to: elsewhere)
    try FileManager.default.createSymbolicLink(at: proposals.appendingPathComponent("plan-\(today).json"), withDestinationURL: elsewhere)
    runCheck()
    try check("A symbolic link is not followed", receipt { ($0["error"] as? String)?.contains("no es un archivo normal") == true }
        && !(proposals_().proposal?.items.contains { $0.id == "g:b9" } ?? false))
    organizer.setAIOpen(false)
}
