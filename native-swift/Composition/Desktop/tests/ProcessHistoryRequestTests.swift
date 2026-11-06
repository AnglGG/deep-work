import Foundation
@testable import DesktopComposition
import NativeApp

@MainActor func test_shouldPreserveCommittedEdit_whenMailboxResponseIsLost(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock()
    let runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: CalendarServiceFake())
    try runtime.commands.start(objective: "Before")
    clock.now += 60000
    try runtime.commands.finish()
    let recordID = runtime.sessions.records()[0].id
    let directory = root.appendingPathComponent("control")
    let mailbox = LocalHistoryMailbox(directory: directory, runtime: runtime)
    try mailbox.start()
    defer { mailbox.stop() }
    var diagnostics: [String] = []
    mailbox.onDiagnostic = { operation, _ in diagnostics.append(operation) }
    let before = try mailbox.bridge.read(id: recordID)
    let requestID = UUID().uuidString
    let responseURL = directory.appendingPathComponent(requestID + ".response")
    var obstructionError: Error?
    runtime.onChange = {
        do { try FileManager.default.createDirectory(at: responseURL, withIntermediateDirectories: false) }
        catch { obstructionError = error }
    }
    let body = ["token": mailbox.token, "operation": "edit", "id": recordID, "version": before.version,
                "objective": "Committed", "kind": "deep", "note": "Private fixture"]
    try JSONSerialization.data(withJSONObject: body).write(to: directory.appendingPathComponent(requestID + ".request"))
    mailbox.process()
    try check("Response failure is diagnosed after commit", obstructionError == nil && diagnostics == ["write_response"])
    try check("Lost response never rolls back or retries the edit", runtime.sessions.records()[0].objective == "Committed")
    try check("Claimed request is removed after response failure", !FileManager.default.fileExists(atPath: directory.appendingPathComponent(requestID + ".processing").path))
    runtime.onChange = {}
    let reread = try mailbox.bridge.read(id: recordID)
    try check("Client can reread a fresh version", reread.objective == "Committed" && reread.version != before.version)
    diagnostics = []
    let malformedID = UUID().uuidString
    try Data("invalid private payload".utf8).write(to: directory.appendingPathComponent(malformedID + ".request"))
    mailbox.process()
    try check("Malformed request logs context without payload", diagnostics == ["read_request"])
}
