import AppKit
import DesktopComposition

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
var checks: [[String: Any]] = [], errorText = "", becameActive = app.isActive
let observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
    object: app, queue: nil) { _ in becameActive = true }
do {
    try MainActor.assumeIsolated {
        let check: (String, Bool) throws -> Void = { name, passed in
        advanced(); checks.append(["name": name, "passed": passed])
        // CHECKS_KEEP_GOING lists every failure of a run instead of stopping at the first one.
        if !passed, ProcessInfo.processInfo.environment["CHECKS_KEEP_GOING"] == nil { throw NSError(domain: name, code: 1) }
        if !passed { errorText += (errorText.isEmpty ? "" : "\n") + "✗ " + name }
        }
        if CommandLine.arguments.contains("--drag-only") { try organizerDragChecks(root.appendingPathComponent("drag"), check); return }
        if CommandLine.arguments.contains("--switching-only") { try organizerSwitchingChecks(root.appendingPathComponent("organizer/switching"), check); return }
        if CommandLine.arguments.contains("--cielo-only") { try organizerCieloChecks(root.appendingPathComponent("cielo"), check); return }
        if CommandLine.arguments.contains("--energy-only") { try organizerEnergyChecks(root.appendingPathComponent("energy"), check); return }
        if CommandLine.arguments.contains("--offline-undo-only") { try offlineUndoChecks(root.appendingPathComponent("offline-undo"), check); return }
        if CommandLine.arguments.contains("--stories-only") { try organizerStoryChecks(root.appendingPathComponent("stories"), check); return }
        if CommandLine.arguments.contains("--assistant-serve") { try organizerAssistantServe(root); return }
        if CommandLine.arguments.contains("--orders-only") {
            // Every failure of the group in one pass, not only the first.
            var failed: [String] = []
            let note: (String, Bool) throws -> Void = { name, passed in
                advanced(); checks.append(["name": name, "passed": passed]); if !passed { failed.append(name) }
            }
            // The iPhone and Claude share the executor: both or none.
            do { try organizerSyncChecks(root.appendingPathComponent("sync"), note) } catch { failed.append(String(describing: error)) }
            do { try offlineUndoChecks(root.appendingPathComponent("offline-undo"), note) } catch { failed.append(String(describing: error)) }
            try organizerAssistantChecks(root.appendingPathComponent("assistant"), note)
            if !failed.isEmpty { throw NSError(domain: failed.joined(separator: "\n"), code: failed.count) }
            return
        }
        try organizerChecks(root.appendingPathComponent("organizer"), check)
        try organizerSyncChecks(root.appendingPathComponent("sync"), check)
        try offlineUndoChecks(root.appendingPathComponent("offline-undo"), check)
        if CommandLine.arguments.contains("--organizer-only") { return }
        try mailboxWakeupChecks(root.appendingPathComponent("mailbox-wakeups"), check)
        try test_shouldReportReplayFailure_whenForegroundReturns(root.appendingPathComponent("foreground-failure"), check)
        try test_shouldDiagnoseReadFailure_whenMailboxDirectoryIsMissing(root.appendingPathComponent("mailbox-list-failure"), check)
        try test_shouldRejectUnknownOperation_whenMailboxRequestIsAuthenticated(root.appendingPathComponent("mailbox-operation"), check)
        try test_shouldPreserveCommittedEdit_whenMailboxResponseIsLost(root.appendingPathComponent("mailbox-response-failure"), check)
        try focusControlChecks(root.appendingPathComponent("focus-control"), check)
        try organizerAssistantChecks(root.appendingPathComponent("assistant"), check)
        try historyMailboxChecks(root.appendingPathComponent("history-mailbox"), check)
        try notchFeedChecks(check)
        try organizerSwitchingChecks(root.appendingPathComponent("organizer/switching"), check)
        try organizerStoryChecks(root.appendingPathComponent("stories"), check)
        try oldDataChecks(root.appendingPathComponent("old-data"), check)
        try calendarSettingsChecks(root.appendingPathComponent("calendar-settings"), check)
    }
} catch { errorText += (errorText.isEmpty ? "" : "\n") + String(describing: error) }
NotificationCenter.default.removeObserver(observer)
let report: [String: Any] = ["passed": errorText.isEmpty, "error": errorText, "checks": checks,
    "verification": ["becameActive": becameActive || app.isActive], "windowCountVisible": app.windows.filter(\.isVisible).count,
    "services": "external fakes only; real composed domain modules and views"]
try JSONSerialization.data(withJSONObject: report).write(to: root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty { fputs(errorText + "\n", stderr); exit(1) }
