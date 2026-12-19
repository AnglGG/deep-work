import AppKit
@testable import DesktopComposition
import TasksDomain

/// Bandeja móvil: files an iPhone Shortcut leaves in `<planFolder>/bandeja/` become tasks in the default origin once,
/// with the capture's id as the write's operation id; refused files stay and are named; nothing is duplicated.
@MainActor func organizerInboxChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root.appendingPathComponent("state"))
    let organizer = fixture.organizer, plan = root.appendingPathComponent("plan")
    organizer.services.planFolder = plan
    let inbox = OrganizerInbox.folder(plan)
    try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
    let jsonID = "0B7E7F8C-3D2A-4C55-9A0E-7A2F0E4C1B11"
    try Data("Comprar tóner\nsegunda línea ignorada\n".utf8).write(to: inbox.appendingPathComponent("captura-1.txt"))
    try Data(#"{"schema":"deep-work.capture/1","id":"\#(jsonID)","title":"Llamar a la gestoría","day":"2026-10-26"}"#.utf8)
        .write(to: inbox.appendingPathComponent("captura-2.json"))
    try Data(#"{"schema":"otra/1","id":"x","title":"No"}"#.utf8).write(to: inbox.appendingPathComponent("mala.json"))
    try Data("   \n".utf8).write(to: inbox.appendingPathComponent("vacia.txt"))
    let outside = root.appendingPathComponent("fuera.txt"); try Data("Fuera".utf8).write(to: outside)
    try FileManager.default.createSymbolicLink(at: inbox.appendingPathComponent("enlace.txt"), withDestinationURL: outside)

    let parsed = OrganizerInbox.pending(root: plan)
    try check("Bandeja móvil: two valid captures, three refused (wrong schema, empty, symbolic link)",
        parsed.captures.map(\.title).sorted() == ["Comprar tóner", "Llamar a la gestoría"] && parsed.refused == 3)
    let again = OrganizerInbox.pending(root: plan)
    try check("A text capture keeps the same id on every read (idempotent)", again.captures.map(\.id) == parsed.captures.map(\.id)
        && parsed.captures.first { $0.title == "Llamar a la gestoría" }?.id == jsonID && parsed.captures.first { $0.title == "Llamar a la gestoría" }?.day == "2026-10-26")

    try check("Bandeja móvil: the organizer starts and imports on its refresh", try fixture.start())
    var created = fixture.source.items.values.filter { ["Comprar tóner", "Llamar a la gestoría"].contains($0.title) }
    try check("Each capture is created once in the default origin, the JSON one with its day",
        created.count == 2 && created.contains { $0.title == "Llamar a la gestoría" && $0.due?.date == "2026-10-26" })
    let ops = fixture.source.writes.filter { if case .create = $0.change { return true }; return false }.map(\.operationID)
    try check("The capture's id is the write's operation id (a retry is the same write)", ops.contains(jsonID))
    try check("Imported files move to bandeja/importadas; refused ones stay",
        !FileManager.default.fileExists(atPath: inbox.appendingPathComponent("captura-2.json").path)
        && FileManager.default.fileExists(atPath: inbox.appendingPathComponent("importadas/captura-2.json").path)
        && FileManager.default.fileExists(atPath: inbox.appendingPathComponent("mala.json").path)
        && organizer.state.importedCaptures.contains(jsonID))
    try check("The refused files are named in the sync detail, never as an alert", organizer.screen.detail.contains("3 archivo(s) no válidos"))

    // The same capture back in the folder (a move that failed, an iCloud copy): never a second task.
    try FileManager.default.moveItem(at: inbox.appendingPathComponent("importadas/captura-2.json"), to: inbox.appendingPathComponent("captura-2.json"))
    var done = false; Task { await organizer.refresh(); done = true }; spin { done }
    created = fixture.source.items.values.filter { $0.title == "Llamar a la gestoría" }
    try check("A capture already imported is only archived again, not created twice", created.count == 1
        && FileManager.default.fileExists(atPath: inbox.appendingPathComponent("importadas/captura-2.json").path))

    // No origin to create in: the captures wait and the detail says why.
    organizer.services.createIn = nil
    try Data("Sin destino".utf8).write(to: inbox.appendingPathComponent("captura-3.txt"))
    done = false; Task { await organizer.refresh(); done = true }; spin { done }
    try check("Without an origin the capture waits in the folder and the detail says so",
        FileManager.default.fileExists(atPath: inbox.appendingPathComponent("captura-3.txt").path)
        && organizer.inboxNote?.contains("1 sin importar") == true)
    organizer.stop()
}
