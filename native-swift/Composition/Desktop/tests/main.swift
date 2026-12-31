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
        advanced(name); checks.append(["name": name, "passed": passed, "part": currentPart])
        // CHECKS_KEEP_GOING lists every failure of a run instead of stopping at the first one.
        if !passed, ProcessInfo.processInfo.environment["CHECKS_KEEP_GOING"] == nil { throw NSError(domain: name, code: 1) }
        if !passed { errorText += (errorText.isEmpty ? "" : "\n") + "✗ " + name }
        }
        if CommandLine.arguments.contains("--drag-only") { try organizerDragChecks(root.appendingPathComponent("drag"), check); return }
        if CommandLine.arguments.contains("--switching-only") { try organizerSwitchingChecks(root.appendingPathComponent("organizer/switching"), check); return }
        if CommandLine.arguments.contains("--cielo-only") { try organizerCieloChecks(root.appendingPathComponent("cielo"), check); return }
        if CommandLine.arguments.contains("--notices-only") { try organizerNoticeChecks(root.appendingPathComponent("notices"), check); return }
        if CommandLine.arguments.contains("--energy-only") { try organizerEnergyChecks(root.appendingPathComponent("energy"), check); return }
        if CommandLine.arguments.contains("--refusals-only") { try organizerRefusalChecks(root.appendingPathComponent("refusals"), check); return }
        if CommandLine.arguments.contains("--offline-undo-only") { try offlineUndoChecks(root.appendingPathComponent("offline-undo"), check); return }
        if CommandLine.arguments.contains("--stories-only") { try organizerStoryChecks(root.appendingPathComponent("stories"), check); return }
        if CommandLine.arguments.contains("--assistant-serve") { try organizerAssistantServe(root); return }
        if CommandLine.arguments.contains("--orders-only") {
            // Every failure of the group in one pass, not only the first.
            var failed: [String] = []
            let note: (String, Bool) throws -> Void = { name, passed in
                advanced(name); checks.append(["name": name, "passed": passed]); if !passed { failed.append(name) }
            }
            // The iPhone and Claude share the executor: both or none.
            do { try organizerSyncChecks(root.appendingPathComponent("sync"), note) } catch { failed.append(String(describing: error)) }
            do { try offlineUndoChecks(root.appendingPathComponent("offline-undo"), note) } catch { failed.append(String(describing: error)) }
            try organizerAssistantChecks(root.appendingPathComponent("assistant"), note)
            if !failed.isEmpty { throw NSError(domain: failed.joined(separator: "\n"), code: failed.count) }
            return
        }
        func on(_ folder: String, _ section: @escaping @MainActor (URL, (String, Bool) throws -> Void) throws -> Void) -> Part {
            (folder, { try MainActor.assumeIsolated { try section(root.appendingPathComponent(folder), check) } })
        }
        let organizer = organizerSections(root.appendingPathComponent("organizer"), check), sync = on("sync", organizerSyncChecks), offline = on("offline-undo", offlineUndoChecks)
        if CommandLine.arguments.contains("--organizer-only") { try inTurns(organizer + [sync, offline]) { checks.count }; return }
        // The longest first: nobody is left alone with one at the end.
        let long: [Part] = [on("stories/solo") { try organizerStoryChecks($0, $1, [(true, false)]) }, on("stories/con-todo") { try organizerStoryChecks($0, $1, [(false, false)]) },
            on("stories/deshaciendo") { try organizerStoryChecks($0, $1, [(true, true)]) }, sync, offline, on("refusals", organizerRefusalChecks), on("slow-lists", organizerSlowListChecks), on("kept", organizerKeptChecks), on("late", organizerLateChecks), on("drafts", organizerDraftChecks)]
        let assistant = organizerAssistantSections.map { on("assistant/" + $0.0, $0.1) }
        let others: [Part] = [
            on("mailbox-wakeups", mailboxWakeupChecks),
            on("foreground-failure", test_shouldReportReplayFailure_whenForegroundReturns),
            on("mailbox-list-failure", test_shouldDiagnoseReadFailure_whenMailboxDirectoryIsMissing),
            on("mailbox-operation", test_shouldRejectUnknownOperation_whenMailboxRequestIsAuthenticated),
            on("mailbox-response-failure", test_shouldPreserveCommittedEdit_whenMailboxResponseIsLost),
            on("focus-control", focusControlChecks), on("history-mailbox", historyMailboxChecks), on("notch-feed") { try notchFeedChecks($1) },
            on("organizer/switching", organizerSwitchingChecks), on("organizer/film", organizerFilmChecks), on("old-data", oldDataChecks), on("calendar-settings", calendarSettingsChecks), on("notices", organizerNoticeChecks)]
        try inTurns(long + assistant + organizer + others) { checks.count }
    }
} catch { errorText += (errorText.isEmpty ? "" : "\n") + String(describing: error) }
NotificationCenter.default.removeObserver(observer)
let report: [String: Any] = ["passed": errorText.isEmpty, "error": errorText, "checks": checks,
    "verification": ["becameActive": becameActive || app.isActive], "windowCountVisible": app.windows.filter(\.isVisible).count,
    "services": "external fakes only; real composed domain modules and views"]
try JSONSerialization.data(withJSONObject: report).write(to: root.appendingPathComponent(reportName))
if !errorText.isEmpty { fputs(errorText + "\n", stderr); exit(1) }
