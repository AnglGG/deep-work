import Foundation
import NativeApp
import Sessions

func activeEditingChecks(_ root: URL) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let clock = Clock(), service = Service(root), app = try configured(root, clock, service)
    var errors: [Error] = []; app.onError = { errors.append($0) }
    try app.commands.start(objective: "Estudiar")
    let id = app.sessions.snapshot().active!.id
    let eventID = service.events.first?.eventID
    clock.now += 60000
    try app.commands.editActive(recordID: id, objective: "Organización y gestión", kind: "shallow", note: "Nota")
    try expect("Active edit updates existing Calendar event", service.events.count == 1 && service.events.first?.eventID == eventID && service.events.first?.title == "Trabajo superficial · Organización y gestión" && errors.isEmpty)
    let restored = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
    try expect("Active edit persists through reload", restored.sessions.snapshot().active?.id == id && restored.sessions.snapshot().active?.kind == "shallow" && restored.sessions.snapshot().active?.reviewDraft == "Nota")
    do {
        try app.commands.editActive(recordID: "stale", objective: "Otro", kind: "deep", note: "")
        try expect("Stale identity must fail", false)
    } catch { try expect("Stale identity leaves active record intact", app.sessions.snapshot().active?.objective == "Organización y gestión") }
}
