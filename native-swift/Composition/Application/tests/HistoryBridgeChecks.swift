import Foundation
import NativeApp
import Sessions

func historyBridgeChecks(_ root: URL) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let clock = Clock(), service = Service(root), app = try configured(root, clock, service)
    try app.commands.start(objective: "Estudiar")
    clock.now += 65000; try app.commands.pause(); try app.commands.finish()
    let before = app.sessions.records()[0], bridge = HistoryBridge(runtime: app)
    let initial = try bridge.read(id: before.id)
    let updated = try bridge.edit(id: before.id, version: initial.version, objective: "Organización y gestión", kind: "shallow", note: "Nota de prueba")
    let after = app.sessions.records()[0]
    try expect("Bridge edits real history owner while preserving identity and time", after.id == before.id && after.elapsedMs == before.elapsedMs && after.startedAt == before.startedAt && after.endedAt == before.endedAt && after.kind == "shallow" && after.result == "Nota de prueba")
    try expect("Bridge edit reconciles existing Calendar marker", service.events.count == 1 && service.events[0].title.contains("Organización y gestión"))
    do { _ = try bridge.edit(id: before.id, version: initial.version, objective: "Obsoleto", kind: "deep", note: "")
        throw NSError(domain: "stale version accepted", code: 1)
    } catch HistoryBridge.Failure.conflict { try expect("Bridge rejects stale version", app.sessions.records()[0].objective == updated.objective) }
    do { _ = try bridge.edit(id: before.id, version: updated.version, objective: "X", kind: "invalid", note: "")
        throw NSError(domain: "invalid kind accepted", code: 1)
    } catch HistoryBridge.Failure.invalidFields { try expect("Bridge rejects invalid type", app.sessions.records()[0].kind == "shallow") }
    do { _ = try bridge.edit(id: before.id, version: updated.version, objective: "  ", kind: "shallow", note: "")
        throw NSError(domain: "blank objective accepted", code: 1)
    } catch HistoryBridge.Failure.invalidFields { try expect("Bridge refuses to blank a session's objective", app.sessions.records()[0].objective == updated.objective) }
    let plainRoot = root.appendingPathComponent("plain")
    try FileManager.default.createDirectory(at: plainRoot, withIntermediateDirectories: true)
    let plainClock = Clock(), plain = try configured(plainRoot, plainClock, Service(plainRoot))
    try plain.commands.start(objective: "")
    plainClock.now += 65000; try plain.commands.pause(); try plain.commands.finish()
    let untitled = HistoryBridge(runtime: plain), first = plain.sessions.records()[0]
    let noted = try untitled.edit(id: first.id, version: try untitled.read(id: first.id).version, objective: first.objective, kind: first.kind, note: "Resumen")
    try expect("A session without objective takes a note and keeps its objective", first.objective.isEmpty && noted.note == "Resumen" && plain.sessions.records()[0].objective == first.objective)
    let reloaded = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
    try expect("Bridge mutation survives restart", reloaded.sessions.records()[0].result == "Nota de prueba")
    var external = service.events; external[0].title = "Cambio externo protegido"; service.events = external
    let next = try bridge.read(id: before.id)
    let conflict = try bridge.edit(id: before.id, version: next.version, objective: "Otra edición local", kind: "shallow", note: "Nota")
    try expect("Bridge protects an externally changed Calendar event", service.events[0].title == "Cambio externo protegido")
    try expect("Bridge reports Calendar conflict without claiming remote success", conflict.calendarConflicts > 0)
    let preserved = try bridge.keepCalendar(id: before.id, version: conflict.version)
    try expect("Bridge resolves one conflict by preserving external Calendar event", preserved.calendarConflicts == 0 && service.events[0].title == "Cambio externo protegido")
}
