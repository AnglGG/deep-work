import Foundation
import DesktopComposition
import NativeApp
import AppShell

private final class MailboxNotchPreferences: ShellNotchPreferences { var notchEnabled = true }

@MainActor func historyMailboxChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let clock = Clock(), service = CalendarServiceFake()
    let runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
    try runtime.calendar.configure(enabled: true, destination: "work", visibleIDs: ["work"])
    try runtime.commands.start(objective: "Antes")
    clock.now += 60000; try runtime.commands.pause(); try runtime.commands.finish()
    let before = runtime.sessions.records()[0]
    let desktop = try DesktopApplication(runtime: runtime, clock: clock, engine: Engine(),
        factories: ShellAdapterFactories(pulse: { Pulse() }))
    desktop.refresh()
    try check("Warm composed header includes the finished deep minute", desktop.shell.presentation.today == "Hoy 1 min profundo · 1 min total")
    let path = root.appendingPathComponent("control")
    let mailbox = LocalHistoryMailbox(directory: path, runtime: runtime)
    let notch = SystemNotchSurface(preferences: MailboxNotchPreferences(), present: { _ in }, action: { _ in })
    notch.update(ShellPresentation(phase: "running", clock: "10:00", objective: "", worked: "", mode: "timer", today: ""))
    mailbox.notchDiagnostics = { notch.diagnostics }
    try mailbox.start(); defer { mailbox.stop() }
    let endpoint = try JSONSerialization.jsonObject(with: Data(contentsOf: path.appendingPathComponent("endpoint.json"))) as! [String: Any]
    let token = endpoint["token"] as! String
    func send(_ body: [String: Any]) throws -> [String: Any] {
        let name = UUID().uuidString
        try JSONSerialization.data(withJSONObject: body).write(to: path.appendingPathComponent(name + ".request"))
        mailbox.process()
        return try JSONSerialization.jsonObject(with: Data(contentsOf: path.appendingPathComponent(name + ".response"))) as! [String: Any]
    }
    let denied = try send(["token": "incorrect", "operation": "read", "id": before.id])
    try check("History mailbox rejects incorrect credential", denied["error"] as? String == "unauthorized")
    let diagnostic = try send(["token": token, "operation": "notch"])
    let notchStatus = diagnostic["notch"] as? [String: Any]
    try check("Notch diagnostic reports real hidden panel without activating app", notchStatus?["shouldShow"] as? Bool == true && notchStatus?["visible"] as? Bool == false && notchStatus?["presentAttempts"] as? Int == 1)
    let read = try send(["token": token, "operation": "read", "id": before.id])
    let record = read["record"] as! [String: Any], version = record["version"] as! String
    let request: [String: Any] = ["token": token, "operation": "edit", "id": before.id, "version": version,
                                  "objective": "Organización", "kind": "shallow", "note": "Nota"]
    let edit = try send(request)
    let stale = try send(request)
    let updated = runtime.sessions.records()[0]
    try check("Mailbox edits owner and rejects replay", edit["ok"] as? Bool == true && stale["error"] as? String == "conflict" && updated.objective == "Organización" && updated.elapsedMs == before.elapsedMs)
    try check("External mailbox edit invalidates the warm composed header", desktop.shell.presentation.today == "Hoy 0 min profundo · 1 min total")
    desktop.shell.onForeground()
    try check("Foreground replay preserves refreshed totals", desktop.shell.presentation.today == "Hoy 0 min profundo · 1 min total")
    let deleted = try runtime.history.delete(id: before.id)
    try check("Delete invalidates the warm composed header", desktop.shell.presentation.today == "Hoy 0 min profundo · 0 min total")
    _ = try runtime.history.undo(deleted)
    try check("Undo restores the warm composed header", desktop.shell.presentation.today == "Hoy 0 min profundo · 1 min total")
    let attrs = try FileManager.default.attributesOfItem(atPath: path.path)
    try check("Mailbox directory is private", (attrs[.posixPermissions] as? NSNumber)?.intValue == 0o700)
    let other = LocalHistoryMailbox(directory: path, runtime: runtime)
    var rejected = false
    do { try other.start() } catch { rejected = true }
    try check("A second process owner cannot replace the endpoint", rejected && (try? Data(contentsOf: path.appendingPathComponent("endpoint.json"))) != nil)
    let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    func invoke(_ args: [String]) throws -> [String: Any] {
        let client = Process(), output = Pipe()
        client.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        client.arguments = [project.appendingPathComponent("scripts/deep-work-history.py").path, "--directory", path.path] + args
        client.standardOutput = output; client.standardError = output
        try client.run()
        let deadline = Date().addingTimeInterval(12)
        while client.isRunning && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        guard !client.isRunning else { client.terminate(); throw NSError(domain: "client timeout", code: 1) }
        let response = try JSONSerialization.jsonObject(with: output.fileHandleForReading.readDataToEndOfFile()) as! [String: Any]
        try check("CLI request succeeds", client.terminationStatus == 0 && response["ok"] as? Bool == true)
        return response
    }
    let cliRead = try invoke(["read", before.id])
    let cliVersion = (cliRead["record"] as! [String: Any])["version"] as! String
    _ = try invoke(["edit", before.id, "--version", cliVersion, "--kind", "deep", "--objective", "Revisado", "--note", "Nota ñ"])
    try check("CLI edit reaches durable history owner", runtime.sessions.records()[0].objective == "Revisado" && runtime.sessions.records()[0].result == "Nota ñ")
    try check("CLI edit refreshes header without reopening the desktop", desktop.shell.presentation.today == "Hoy 1 min profundo · 1 min total")
    service.events[0].title = "Edición externa"
    let latest = try invoke(["read", before.id])
    let latestVersion = (latest["record"] as! [String: Any])["version"] as! String
    let conflicting = try invoke(["edit", before.id, "--version", latestVersion, "--kind", "shallow", "--objective", "Local", "--note", "Nota"])
    let conflictRecord = conflicting["record"] as! [String: Any]
    let conflictVersion = conflictRecord["version"] as! String
    try check("CLI detects external Calendar conflict", conflictRecord["calendarConflicts"] as? Int == 1)
    let kept = try invoke(["keep_calendar", before.id, "--version", conflictVersion])
    try check("CLI preserves the external event and resolves the conflict", service.events[0].title == "Edición externa" && (kept["record"] as? [String: Any])?["calendarConflicts"] as? Int == 0)
    let reloaded = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: clock, service: service)
    let reopened = try DesktopApplication(runtime: reloaded, clock: clock, engine: Engine(),
        factories: ShellAdapterFactories(pulse: { Pulse() }))
    try reloaded.replay()
    try check("Reopened composition restores edited totals without stale cache", reopened.shell.presentation.today == "Hoy 0 min profundo · 1 min total")
}
