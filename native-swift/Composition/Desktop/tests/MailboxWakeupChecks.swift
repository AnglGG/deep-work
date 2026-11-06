import Foundation
@testable import DesktopComposition
import NativeApp

/// Exercises delivery through the filesystem, without manually calling process().
@MainActor func mailboxWakeupChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let clock = Clock()
    let runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: CalendarServiceFake())
    try runtime.commands.start(objective: "Mailbox fixture")
    clock.now += 60000
    try runtime.commands.finish()
    let recordID = runtime.sessions.records()[0].id
    let directory = root.appendingPathComponent("control")
    let mailbox = LocalHistoryMailbox(directory: directory, runtime: runtime)
    try mailbox.start()
    defer { mailbox.stop() }
    func wait(_ duration: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(duration))
    }
    func response(_ id: String) -> URL { directory.appendingPathComponent(id + ".response") }
    func send() throws -> String {
        let id = UUID().uuidString
        let body = ["token": mailbox.token, "operation": "read", "id": recordID]
        try JSONSerialization.data(withJSONObject: body).write(
            to: directory.appendingPathComponent(id + ".request"), options: .atomic)
        return id
    }
    func awaitResponses(_ ids: [String]) -> Bool {
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline && ids.contains(where: { !FileManager.default.fileExists(atPath: response($0).path) }) {
            wait(0.01)
        }
        return ids.allSatisfy { FileManager.default.fileExists(atPath: response($0).path) }
    }
    wait(0.15)
    let idleStart = mailbox.requestScanCount
    wait(2)
    let idleScans = mailbox.requestScanCount - idleStart
    let requests = try (0..<72).map { _ in try send() }
    try check("Mailbox drains a burst beyond one batch without manual polling", awaitResponses(requests))
    for id in requests {
        let data = try Data(contentsOf: response(id))
        let body = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        try check("Asynchronous mailbox response is authenticated and successful", body["ok"] as? Bool == true)
    }
    wait(0.15)
    let settled = mailbox.requestScanCount
    wait(1)
    let settledScans = mailbox.requestScanCount - settled
    mailbox.stop()
    let stopped = mailbox.requestScanCount
    let pending = try send()
    wait(0.6)
    try check("Stopped mailbox cannot process queued filesystem notifications",
              mailbox.requestScanCount == stopped && !FileManager.default.fileExists(atPath: response(pending).path))
    try mailbox.start()
    try check("Restart delivers a request that arrived while stopped", awaitResponses([pending]))
    let report: [String: Any] = ["idleSeconds": 2, "idleDirectoryScans": idleScans,
                               "settledSeconds": 1, "settledDirectoryScans": settledScans, "burstResponses": requests.count]
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        .write(to: root.appendingPathComponent("mailbox-work.json"))
    try check("Mailbox performs no periodic directory scans while idle", idleScans == 0 && settledScans == 0)
    var diagnostics: [String] = []
    mailbox.onDiagnostic = { operation, _ in diagnostics.append(operation) }
    let moved = root.appendingPathComponent("moved-control")
    try FileManager.default.moveItem(at: directory, to: moved)
    let deadline = Date().addingTimeInterval(3)
    while diagnostics.isEmpty && Date() < deadline { wait(0.01) }
    try check("Moving the watched directory stops the channel with a safe diagnostic", diagnostics == ["watch_directory"])
    let replacement = LocalHistoryMailbox(directory: moved, runtime: runtime)
    try replacement.start()
    replacement.stop()
    try check("Invalidated watcher releases ownership of its original directory", true)
}
